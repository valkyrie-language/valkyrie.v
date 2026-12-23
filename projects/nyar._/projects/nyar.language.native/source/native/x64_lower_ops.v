namespace nyar.language.native.mir;

using nyar.language.native.mir;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.hir;

using std.collection.{ArrayList};
using std.types.{Result};
using std.data.text.valkyrie;
using std.data.binary.x64.{X64Encoder, EncodedModule, x64_encoder, X64Instruction};
using std.data.binary.x64.{Label, SubRsp, AddRsp, MovRegImm32, MovRegImm64, MovRegReg, XorReg, LeaRipRelative};
using std.data.binary.x64.{X64Label, x64_set_label, LabelId};
using std.data.binary.x64.{MovRegRspOffset, MovRspOffsetReg32, MovRspOffsetImm32, AddRegReg, SubRegReg, ImulRegReg, IdivReg};
using std.data.binary.x64.{MovMemRegReg, MovRegMemReg, LeaRegMem};
using std.data.binary.x64.{AndRegReg, OrRegReg, XorReg64, NotReg};
using std.data.binary.x64.{ShiftLeftCl, ShiftRightArithmeticCl, ShiftRightLogicalCl, DivReg};
using std.data.binary.x64.{CmpRegReg, SetccRax, CmpRegImm32, NegReg, Je, Jne, Jmp, CallLabel, CallReg, Ret};
using std.data.binary.x64.{SignExtend8, SignExtend16, SignExtend32, ZeroExtend8, ZeroExtend16, ZeroExtend32};
using std.data.binary.x64.{Reg64, Rax, Rcx, Rdx, R8, R9, R10, R11, Rdi, Rsi};
using std.data.binary.x64.{ConditionCode, Equal, NotEqual, Less, LessEqual, Greater, GreaterEqual};
using std.data.binary.x64.{Below, BelowEqual, Above, AboveEqual};
using std.data.binary.x64.{CallImport, X64TextPtrFixup};
using nyar.emitter.native.abi.{NativeAbi, native_abi_arg_register, native_abi_arg_stack_index, native_abi_stack_arg_base};

# V 侧 MIR → x86-64 降低的首个可运行子集：
# 整数/布尔常量、局部变量槽、整数算术与比较、一元运算、内部调用、分支与返回。
# 所有 SSA 值与具名局部变量各占 8 字节栈槽；调用遵循目标 ABI 的寄存器参数约定。
# 未覆盖的 MIR 形状以明确错误闭合，不生成占位指令或伪造成功。


# 指针类型 `◇T`/`◆T` 的被指类型文本；非指针返回空串。
micro x64_lower_pointer_pointee(ty: utf8) -> utf8 {
    let trimmed: utf8 = ty.trim()
    if trimmed.length() < 2 {
        return ""
    }
    let prefix: utf8 = trimmed.slice(0, 1)
    if prefix != "◇" && prefix != "◆" {
        return ""
    }
    return trimmed.slice(1, trimmed.length() - 1).trim()
}

# 被指类型的访存宽度：封闭枚举，8 字节类型显式列出，未知类型归 `Unknown`
# 由调用方报错，不再静默默认为 8。
enums PointeeWidth {
    Bytes1
    Bytes2
    Bytes4
    Bytes8
    Unknown
}

micro pointee_width_is_1(width: PointeeWidth) -> bool {
    match width {
        case Bytes1:
            return true
        case _:
            return false
    }
}

micro pointee_width_is_2(width: PointeeWidth) -> bool {
    match width {
        case Bytes2:
            return true
        case _:
            return false
    }
}

micro pointee_width_is_4(width: PointeeWidth) -> bool {
    match width {
        case Bytes4:
            return true
        case _:
            return false
    }
}

micro pointee_width_is_unknown(width: PointeeWidth) -> bool {
    match width {
        case Unknown:
            return true
        case _:
            return false
    }
}

micro x64_lower_pointee_width(ty: utf8) -> PointeeWidth {
    if ty == "u8" || ty == "i8" || ty == "bool" {
        return Bytes1
    }
    if ty == "u16" || ty == "i16" {
        return Bytes2
    }
    if ty == "u32" || ty == "i32" || ty == "char" || ty == "f32" {
        return Bytes4
    }
    if ty == "u64" || ty == "i64" || ty == "f64" || ty == "usize" || ty == "isize" {
        return Bytes8
    }
    return Unknown
}

micro x64_lower_pointee_signed(ty: utf8) -> bool {
    if ty == "i8" || ty == "i16" || ty == "i32" || ty == "i64" || ty == "isize" {
        return true
    }
    return false
}

micro x64_lower_unary(
    op: ValkyrieUnaryOperator,
    operand: u32,
    result: u32,
    local_count: usize,
    base: u32,
    result_ty: utf8
) -> Result<[X64Instruction], utf8> {
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    let operand_offset: i32 = x64_lower_value_offset(operand, local_count, base)
    let result_offset: i32 = x64_lower_value_offset(result, local_count, base)
    out.push(MovRegRspOffset { dst: Rax, offset: operand_offset })
    match op {
        case Negate:
            out.push(NegReg { dst: Rax })
        case LogicalNot:
            out.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
            out.push(SetccRax { cc: Equal })
        else:
            return Fail("MIR 降低暂不支持该一元运算")
    }
    x64_lower_push_normalize(out, x64_lower_normalize_of(result_ty))
    out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
    return Fine(out.to_array())
}

micro x64_lower_type_is_unsigned(ty: utf8) -> bool {
    if ty == "u8" || ty == "u16" || ty == "u32" || ty == "u64" || ty == "usize" || ty == "char" {
        return true
    }
    return false
}

micro x64_lower_is_concat(op: ValkyrieBinaryOperator) -> bool {
    match op {
        case Concat:
            return true
        else:
            return false
    }
}

# utf8 运行时布局对齐 std `Utf8Text`：值是对象指针，`[object+0]` 指向 `[u8]` 数组，
# 数组为 `{i64 count, i64 bytes}` 头加 `count` 个 8 字节槽。拼接分配新对象与数组，
# 逐槽复制左右元素的字节值。
micro x64_lower_string_literal(
    state: X64LowerState,
    value: utf8,
    result_offset: i32,
    local_count: usize,
    base: u32,
    value_count: u32,
    result_root_slot: i32
) -> [X64Instruction] {
    let raw: [u8] = value.bytes()
    let count: u32 = raw.length() as u32
    let total_bytes: u32 = 16 as u32 + count * 8 as u32
    let temp_heap: i32 = x64_lower_value_offset(value_count, local_count, base)
    let temp_array: i32 = x64_lower_value_offset(value_count + 1, local_count, base)
    let desc_offset: i32 = x64_lower_value_offset(value_count + 10, local_count, base)
    let object_refs_label: X64OptionalLabel = x64_lower_reference_table(state, [0 as u32])
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    # 字节数组对象：16 字节头加每字节一个标量槽，无引用。
    x64_lower_gc_allocate_fixed(state, 8 as u32, total_bytes, x64_lower_no_label(), 0 as u32, desc_offset, temp_heap, out)
    out.push(MovRspOffsetReg32 { offset: temp_array, src: Rax })
    out.push(MovMemRegImm32 { base: Rax, offset: 0, value: count })
    out.push(MovMemRegImm32 { base: Rax, offset: 8, value: total_bytes })
    let mut index: usize = 0
    while index < raw.length() {
        out.push(MovMemRegImm32 {
            base: Rax,
            offset: 16 + (index * 8) as i32,
            value: raw⁅index⁆ as u32
        })
        index = index + 1
    }
    # 字节数组先发布到结果根槽：分配 Utf8Text 对象若触发回收仍保持存活。
    if result_root_slot >= 0 {
        x64_lower_gc_publish_root(state, result_root_slot as usize, temp_array, out)
    }
    # Utf8Text 对象：offset 0 引用字节数组。
    x64_lower_gc_allocate_fixed(state, 8 as u32, 8 as u32, object_refs_label, 1 as u32, desc_offset, temp_heap, out)
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_array })
    out.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
    out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
    return out.to_array()
}

micro x64_lower_concat(
    state: X64LowerState,
    left: u32,
    right: u32,
    result: u32,
    local_count: usize,
    base: u32,
    value_count: u32,
    result_root_slot: i32
) -> Result<[X64Instruction], utf8> {
    let left_offset: i32 = x64_lower_value_offset(left, local_count, base)
    let right_offset: i32 = x64_lower_value_offset(right, local_count, base)
    let result_offset: i32 = x64_lower_value_offset(result, local_count, base)
    let temp_left: i32 = x64_lower_value_offset(value_count, local_count, base)
    let temp_right: i32 = x64_lower_value_offset(value_count + 1, local_count, base)
    let temp_left_len: i32 = x64_lower_value_offset(value_count + 2, local_count, base)
    let temp_right_len: i32 = x64_lower_value_offset(value_count + 3, local_count, base)
    let temp_total: i32 = x64_lower_value_offset(value_count + 4, local_count, base)
    let temp_size: i32 = x64_lower_value_offset(value_count + 5, local_count, base)
    let temp_heap: i32 = x64_lower_value_offset(value_count + 6, local_count, base)
    let temp_out: i32 = x64_lower_value_offset(value_count + 7, local_count, base)
    let temp_out_array: i32 = x64_lower_value_offset(value_count + 8, local_count, base)
    let temp_index: i32 = x64_lower_value_offset(value_count + 9, local_count, base)
    let left_loop: LabelId = x64_lower_next_block(state)
    let left_done: LabelId = x64_lower_next_block(state)
    let right_loop: LabelId = x64_lower_next_block(state)
    let right_done: LabelId = x64_lower_next_block(state)
    let desc_offset: i32 = x64_lower_value_offset(value_count + 10, local_count, base)
    let object_refs_label: X64OptionalLabel = x64_lower_reference_table(state, [0 as u32])
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    # 解析左右数组指针与长度（对象首字段为数组指针，数组首字段为元素个数）。
    out.push(MovRegRspOffset { dst: Rax, offset: left_offset })
    out.push(MovRegMemReg { dst: Rax, base: Rax, offset: 0 })
    out.push(MovRspOffsetReg32 { offset: temp_left, src: Rax })
    out.push(MovRegMemReg { dst: Rcx, base: Rax, offset: 0 })
    out.push(MovRspOffsetReg32 { offset: temp_left_len, src: Rcx })
    out.push(MovRegRspOffset { dst: Rax, offset: right_offset })
    out.push(MovRegMemReg { dst: Rax, base: Rax, offset: 0 })
    out.push(MovRspOffsetReg32 { offset: temp_right, src: Rax })
    out.push(MovRegMemReg { dst: Rcx, base: Rax, offset: 0 })
    out.push(MovRspOffsetReg32 { offset: temp_right_len, src: Rcx })
    # total = left_len + right_len; size = 16 + 8 * total
    out.push(MovRegRspOffset { dst: Rax, offset: temp_left_len })
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_right_len })
    out.push(AddRegReg { dst: Rax, src: Rcx })
    out.push(MovRspOffsetReg32 { offset: temp_total, src: Rax })
    out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    out.push(ShiftLeftCl { dst: Rax })
    out.push(MovRegImm32 { reg: Rcx, imm: 16 as u32 })
    out.push(AddRegReg { dst: Rax, src: Rcx })
    out.push(MovRspOffsetReg32 { offset: temp_size, src: Rax })
    # 结果字节数组：16 字节头加标量字节槽，无引用。
    x64_lower_gc_allocate_dynamic(state, 8 as u32, temp_size, x64_lower_no_label(), 0 as u32, desc_offset, temp_heap, out)
    out.push(MovRspOffsetReg32 { offset: temp_out_array, src: Rax })
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_total })
    out.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_size })
    out.push(MovMemRegReg { base: Rax, offset: 8, src: Rcx })
    # 输出数组先发布到结果根槽：分配 Utf8Text 对象若触发回收仍保持存活。
    if result_root_slot >= 0 {
        x64_lower_gc_publish_root(state, result_root_slot as usize, temp_out_array, out)
    }
    # 分配 Utf8Text 对象并挂接输出数组：offset 0 为引用字段。
    x64_lower_gc_allocate_fixed(state, 8 as u32, 8 as u32, object_refs_label, 1 as u32, desc_offset, temp_heap, out)
    out.push(MovRspOffsetReg32 { offset: temp_out, src: Rax })
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_out_array })
    out.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
    # 复制左数组各槽。
    out.push(XorReg { dst: Rax, src: Rax })
    out.push(MovRspOffsetReg32 { offset: temp_index, src: Rax })
    out.push(Label { id: left_loop })
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_index })
    out.push(MovRegRspOffset { dst: Rdx, offset: temp_left_len })
    out.push(CmpRegReg { dst: Rcx, src: Rdx })
    out.push(Je { label: left_done })
    out.push(MovRegRspOffset { dst: Rdx, offset: temp_index })
    out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    out.push(ShiftLeftCl { dst: Rdx })
    out.push(MovRegRspOffset { dst: Rax, offset: temp_left })
    out.push(AddRegReg { dst: Rax, src: Rdx })
    out.push(MovRegMemReg { dst: Rax, base: Rax, offset: 16 })
    out.push(MovRegRspOffset { dst: R8, offset: temp_out_array })
    out.push(AddRegReg { dst: R8, src: Rdx })
    out.push(MovMemRegReg { base: R8, offset: 16, src: Rax })
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_index })
    out.push(MovRegImm32 { reg: Rdx, imm: 1 as u32 })
    out.push(AddRegReg { dst: Rcx, src: Rdx })
    out.push(MovRspOffsetReg32 { offset: temp_index, src: Rcx })
    out.push(Jmp { label: left_loop })
    out.push(Label { id: left_done })
    # 复制右数组各槽到 left_len 之后。
    out.push(XorReg { dst: Rax, src: Rax })
    out.push(MovRspOffsetReg32 { offset: temp_index, src: Rax })
    out.push(Label { id: right_loop })
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_index })
    out.push(MovRegRspOffset { dst: Rdx, offset: temp_right_len })
    out.push(CmpRegReg { dst: Rcx, src: Rdx })
    out.push(Je { label: right_done })
    out.push(MovRegRspOffset { dst: Rdx, offset: temp_index })
    out.push(MovRegRspOffset { dst: R8, offset: temp_left_len })
    out.push(AddRegReg { dst: Rdx, src: R8 })
    out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    out.push(ShiftLeftCl { dst: Rdx })
    out.push(MovRegRspOffset { dst: R9, offset: temp_out_array })
    out.push(AddRegReg { dst: R9, src: Rdx })
    out.push(MovRegRspOffset { dst: Rdx, offset: temp_index })
    out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    out.push(ShiftLeftCl { dst: Rdx })
    out.push(MovRegRspOffset { dst: Rax, offset: temp_right })
    out.push(AddRegReg { dst: Rax, src: Rdx })
    out.push(MovRegMemReg { dst: Rax, base: Rax, offset: 16 })
    out.push(MovMemRegReg { base: R9, offset: 16, src: Rax })
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_index })
    out.push(MovRegImm32 { reg: Rdx, imm: 1 as u32 })
    out.push(AddRegReg { dst: Rcx, src: Rdx })
    out.push(MovRspOffsetReg32 { offset: temp_index, src: Rcx })
    out.push(Jmp { label: right_loop })
    out.push(Label { id: right_done })
    out.push(MovRegRspOffset { dst: Rax, offset: temp_out })
    out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
    return Fine(out.to_array())
}

micro x64_lower_binary(
    op: ValkyrieBinaryOperator,
    left: u32,
    right: u32,
    result: u32,
    local_count: usize,
    base: u32,
    unsigned: bool,
    result_ty: utf8
) -> Result<[X64Instruction], utf8> {
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    let left_offset: i32 = x64_lower_value_offset(left, local_count, base)
    let right_offset: i32 = x64_lower_value_offset(right, local_count, base)
    let result_offset: i32 = x64_lower_value_offset(result, local_count, base)
    out.push(MovRegRspOffset { dst: Rax, offset: left_offset })
    out.push(MovRegRspOffset { dst: Rcx, offset: right_offset })
    match op {
        case Add:
            out.push(AddRegReg { dst: Rax, src: Rcx })
        case Subtract:
            out.push(SubRegReg { dst: Rax, src: Rcx })
        case Multiply:
            out.push(ImulRegReg { dst: Rax, src: Rcx })
        case Divide:
            if unsigned {
                out.push(DivReg { divisor: Rcx })
            }
            else {
                out.push(IdivReg { divisor: Rcx })
            }
        case Remainder:
            if unsigned {
                out.push(DivReg { divisor: Rcx })
            }
            else {
                out.push(IdivReg { divisor: Rcx })
            }
            out.push(MovRegReg { dst: Rax, src: Rdx })
        case BitAnd:
            out.push(AndRegReg { dst: Rax, src: Rcx })
        case BitOr:
            out.push(OrRegReg { dst: Rax, src: Rcx })
        case BitXor:
            out.push(XorReg64 { dst: Rax, src: Rcx })
        case ShiftLeft:
            out.push(ShiftLeftCl { dst: Rax })
        case ShiftRight:
            if unsigned {
                out.push(ShiftRightLogicalCl { dst: Rax })
            }
            else {
                out.push(ShiftRightArithmeticCl { dst: Rax })
            }
        case LogicalAnd:
            out.push(AndRegReg { dst: Rax, src: Rcx })
        case LogicalOr:
            out.push(OrRegReg { dst: Rax, src: Rcx })
        case Equal:
            out.push(CmpRegReg { dst: Rax, src: Rcx })
            out.push(SetccRax { cc: Equal })
        case IdentityEqual:
            out.push(CmpRegReg { dst: Rax, src: Rcx })
            out.push(SetccRax { cc: Equal })
        case NotEqual:
            out.push(CmpRegReg { dst: Rax, src: Rcx })
            out.push(SetccRax { cc: NotEqual })
        case IdentityNotEqual:
            out.push(CmpRegReg { dst: Rax, src: Rcx })
            out.push(SetccRax { cc: NotEqual })
        case Less:
            out.push(CmpRegReg { dst: Rax, src: Rcx })
            if unsigned {
                out.push(SetccRax { cc: Below })
            }
            else {
                out.push(SetccRax { cc: Less })
            }
        case LessEqual:
            out.push(CmpRegReg { dst: Rax, src: Rcx })
            if unsigned {
                out.push(SetccRax { cc: BelowEqual })
            }
            else {
                out.push(SetccRax { cc: LessEqual })
            }
        case Greater:
            out.push(CmpRegReg { dst: Rax, src: Rcx })
            if unsigned {
                out.push(SetccRax { cc: Above })
            }
            else {
                out.push(SetccRax { cc: Greater })
            }
        case GreaterEqual:
            out.push(CmpRegReg { dst: Rax, src: Rcx })
            if unsigned {
                out.push(SetccRax { cc: AboveEqual })
            }
            else {
                out.push(SetccRax { cc: GreaterEqual })
            }
        else:
            return Fail("MIR 降低暂不支持该二元运算")
    }
    x64_lower_push_normalize(out, x64_lower_normalize_of(result_ty))
    out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
    return Fine(out.to_array())
}

micro x64_lower_provider_binary(
    op: ValkyrieBinaryOperator,
    unsigned: bool,
    arguments: [u32],
    result: u32,
    local_count: usize,
    base: u32,
    result_ty: utf8
) -> Result<[X64Instruction], utf8> {
    if arguments.length() < 2 {
        return Fail("整数机器算子缺少实参")
    }
    return x64_lower_binary(op, arguments⁅0⁆, arguments⁅1⁆, result, local_count, base, unsigned, result_ty)
}

micro x64_lower_call(
    mut state: X64LowerState,
    locals: [utf8],
    declaration: i32,
    provider: ProviderOperation,
    arguments: [u32],
    result: u32,
    local_count: usize,
    base: u32,
    abi: NativeAbi,
    return_type: utf8,
    value_count: u32,
    value_types: [utf8]
) -> Result<[X64Instruction], utf8> {
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    let result_offset: i32 = x64_lower_value_offset(result, local_count, base)
    # 目标函数由声明身份解析；符号文本只用于诊断与发射标签。
    let callee_index: i32 = x64_lower_function_index_by_declaration(state.functions, declaration)
    let callee_symbol: utf8 = if callee_index >= 0 && (callee_index as usize) < state.functions.length() {
        state.functions⁅callee_index as usize⁆.symbol
    }
    else {
        ""
    }
    # 机器算子与内建只按绑定阶段结算的结构化操作分派；普通调用不进入此表。
    let mut op_raise: bool = false
    let mut op_is_empty: bool = false
    let mut op_array_push: bool = false
    let mut op_array_new: bool = false
    let mut op_array_length: bool = false
    let mut op_array_get: bool = false
    let mut op_array_set: bool = false
    let mut op_closure: bool = false
    match provider {
        case ReferenceCompareEqual:
            return x64_lower_provider_binary(Equal, false, arguments, result, local_count, base, return_type)
        case IntegerNegate:
            if arguments.length() < 1 {
                return Fail("整数机器算子缺少实参")
            }
            return x64_lower_unary(Negate, arguments⁅0⁆, result, local_count, base, return_type)
        case IntegerAdd:
            return x64_lower_provider_binary(Add, false, arguments, result, local_count, base, return_type)
        case IntegerSubtract:
            return x64_lower_provider_binary(Subtract, false, arguments, result, local_count, base, return_type)
        case IntegerMultiply:
            return x64_lower_provider_binary(Multiply, false, arguments, result, local_count, base, return_type)
        case IntegerDivide:
            return x64_lower_provider_binary(Divide, false, arguments, result, local_count, base, return_type)
        case IntegerDivideUnsigned:
            return x64_lower_provider_binary(Divide, true, arguments, result, local_count, base, return_type)
        case IntegerRemainder:
            return x64_lower_provider_binary(Remainder, false, arguments, result, local_count, base, return_type)
        case IntegerRemainderUnsigned:
            return x64_lower_provider_binary(Remainder, true, arguments, result, local_count, base, return_type)
        case IntegerAnd:
            return x64_lower_provider_binary(BitAnd, false, arguments, result, local_count, base, return_type)
        case IntegerOr:
            return x64_lower_provider_binary(BitOr, false, arguments, result, local_count, base, return_type)
        case IntegerXor:
            return x64_lower_provider_binary(BitXor, false, arguments, result, local_count, base, return_type)
        case IntegerShiftLeft:
            return x64_lower_provider_binary(ShiftLeft, false, arguments, result, local_count, base, return_type)
        case IntegerShiftRight:
            return x64_lower_provider_binary(ShiftRight, false, arguments, result, local_count, base, return_type)
        case IntegerShiftRightUnsigned:
            return x64_lower_provider_binary(ShiftRight, true, arguments, result, local_count, base, return_type)
        case IntegerCompareEqual:
            return x64_lower_provider_binary(Equal, false, arguments, result, local_count, base, return_type)
        case IntegerCompareLessThan:
            return x64_lower_provider_binary(Less, false, arguments, result, local_count, base, return_type)
        case IntegerCompareLessThanUnsigned:
            return x64_lower_provider_binary(Less, true, arguments, result, local_count, base, return_type)
        case BuiltinRaise:
            op_raise = true
        case BuiltinIsEmpty:
            op_is_empty = true
        case BuiltinArrayPush:
            op_array_push = true
        case ArrayNew:
            op_array_new = true
        case ArrayLength:
            op_array_length = true
        case ArrayGet:
            op_array_get = true
        case ArraySet:
            op_array_set = true
        case ClosureLocalCall:
            op_closure = true
        else:
            ()
    }
    if op_raise {
        let raise_slot: usize = state.imports.ensure("@win32:RaiseException", "kernel32.dll", "RaiseException")
        out.push(MovRegImm32 { reg: Rcx, imm: 0xC0000409 as u32 })
        out.push(XorReg { dst: Rdx, src: Rdx })
        out.push(XorReg { dst: R8, src: R8 })
        out.push(XorReg { dst: R9, src: R9 })
        out.push(CallImport { slot: raise_slot })
        out.push(MovRspOffsetImm32 { offset: result_offset, value: 0 as u32 })
        return Fine(out.to_array())
    }
    if op_array_push || op_array_length || op_is_empty || op_array_new || op_array_get || op_array_set {
        if arguments.length() == 0 {
            return Fail("数组内建调用缺少实参：" ++ callee_symbol)
        }
        let array_offset: i32 = x64_lower_value_offset(arguments⁅0⁆, local_count, base)
        if op_array_push {
            if arguments.length() < 2 {
                return Fail("数组追加内建缺少元素")
            }
            let value_offset: i32 = x64_lower_value_offset(arguments⁅1⁆, local_count, base)
            let temp_len: i32 = x64_lower_value_offset(value_count, local_count, base)
            let temp_size: i32 = x64_lower_value_offset(value_count + 1, local_count, base)
            let temp_heap: i32 = x64_lower_value_offset(value_count + 2, local_count, base)
            let temp_new: i32 = x64_lower_value_offset(value_count + 3, local_count, base)
            let temp_index: i32 = x64_lower_value_offset(value_count + 4, local_count, base)
            let prefix_desc: i32 = x64_lower_value_offset(value_count + 10, local_count, base)
            let element_desc: i32 = x64_lower_value_offset(value_count + 13, local_count, base)
            let receiver_ty: utf8 = if (arguments⁅0⁆ as usize) < value_types.length() {
                value_types⁅arguments⁅0⁆ as usize⁆
            }
            else {
                ""
            }
            let element_is_ref: bool = x64_lower_array_element_is_reference(receiver_ty)
            let element_refs_label: X64OptionalLabel = if element_is_ref {
                x64_lower_reference_table(state, [0 as u32])
            }
            else {
                x64_lower_no_label()
            }
            let element_ref_count: u32 = if element_is_ref { 1 as u32 } else { 0 as u32 }
            let loop_label: LabelId = x64_lower_next_block(state)
            let done_label: LabelId = x64_lower_next_block(state)
            out.push(MovRegRspOffset { dst: Rax, offset: array_offset })
            out.push(MovRegMemReg { dst: Rax, base: Rax, offset: 0 })
            out.push(MovRspOffsetReg32 { offset: temp_len, src: Rax })
            # 新长度先存入 temp_new 作为重复元素计数，分配后覆盖为新数组指针。
            out.push(MovRegImm32 { reg: Rcx, imm: 1 as u32 })
            out.push(AddRegReg { dst: Rax, src: Rcx })
            out.push(MovRspOffsetReg32 { offset: temp_new, src: Rax })
            out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
            out.push(ShiftLeftCl { dst: Rax })
            out.push(MovRegImm32 { reg: Rcx, imm: 16 as u32 })
            out.push(AddRegReg { dst: Rax, src: Rcx })
            out.push(MovRspOffsetReg32 { offset: temp_size, src: Rax })
            x64_lower_gc_allocate_repeated(
                state,
                8 as u32,
                16 as u32,
                x64_lower_no_label(),
                0 as u32,
                element_refs_label,
                element_ref_count,
                temp_new,
                prefix_desc,
                element_desc,
                temp_heap,
                out)
            out.push(MovRspOffsetReg32 { offset: temp_new, src: Rax })
            # 新数组头：长度 + 1 与分配字节数。
            out.push(MovRegRspOffset { dst: Rcx, offset: temp_len })
            out.push(MovRegImm32 { reg: Rdx, imm: 1 as u32 })
            out.push(AddRegReg { dst: Rcx, src: Rdx })
            out.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
            out.push(MovRegRspOffset { dst: Rcx, offset: temp_size })
            out.push(MovMemRegReg { base: Rax, offset: 8, src: Rcx })
            # 复制旧数组元素槽。
            out.push(XorReg { dst: Rcx, src: Rcx })
            out.push(MovRspOffsetReg32 { offset: temp_index, src: Rcx })
            out.push(Label { id: loop_label })
            out.push(MovRegRspOffset { dst: Rcx, offset: temp_index })
            out.push(MovRegRspOffset { dst: Rdx, offset: temp_len })
            out.push(CmpRegReg { dst: Rcx, src: Rdx })
            out.push(Je { label: done_label })
            out.push(MovRegRspOffset { dst: R9, offset: temp_index })
            out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
            out.push(ShiftLeftCl { dst: R9 })
            out.push(MovRegImm32 { reg: Rcx, imm: 16 as u32 })
            out.push(AddRegReg { dst: R9, src: Rcx })
            out.push(MovRegRspOffset { dst: Rax, offset: array_offset })
            out.push(AddRegReg { dst: Rax, src: R9 })
            out.push(MovRegMemReg { dst: R8, base: Rax, offset: 0 })
            out.push(MovRegRspOffset { dst: Rax, offset: temp_new })
            out.push(AddRegReg { dst: Rax, src: R9 })
            out.push(MovMemRegReg { base: Rax, offset: 0, src: R8 })
            out.push(MovRegRspOffset { dst: Rcx, offset: temp_index })
            out.push(MovRegImm32 { reg: Rdx, imm: 1 as u32 })
            out.push(AddRegReg { dst: Rcx, src: Rdx })
            out.push(MovRspOffsetReg32 { offset: temp_index, src: Rcx })
            out.push(Jmp { label: loop_label })
            out.push(Label { id: done_label })
            # 追加元素到新数组末尾槽。
            out.push(MovRegRspOffset { dst: R9, offset: temp_len })
            out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
            out.push(ShiftLeftCl { dst: R9 })
            out.push(MovRegImm32 { reg: Rcx, imm: 16 as u32 })
            out.push(AddRegReg { dst: R9, src: Rcx })
            out.push(MovRegRspOffset { dst: Rax, offset: temp_new })
            out.push(AddRegReg { dst: Rax, src: R9 })
            out.push(MovRegRspOffset { dst: Rcx, offset: value_offset })
            out.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
            out.push(MovRegRspOffset { dst: Rax, offset: temp_new })
            out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(out.to_array())
        }
        if op_array_length {
            out.push(MovRegRspOffset { dst: Rax, offset: array_offset })
            out.push(MovRegMemReg { dst: Rax, base: Rax, offset: 0 })
            out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(out.to_array())
        }
        if op_is_empty {
            out.push(MovRegRspOffset { dst: Rax, offset: array_offset })
            out.push(MovRegMemReg { dst: Rax, base: Rax, offset: 0 })
            out.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
            out.push(SetccRax { cc: Equal })
            out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(out.to_array())
        }
        if op_array_new {
            let temp_size: i32 = x64_lower_value_offset(value_count, local_count, base)
            let temp_heap: i32 = x64_lower_value_offset(value_count + 1, local_count, base)
            let temp_object: i32 = x64_lower_value_offset(value_count + 2, local_count, base)
            let prefix_desc: i32 = x64_lower_value_offset(value_count + 10, local_count, base)
            let element_desc: i32 = x64_lower_value_offset(value_count + 13, local_count, base)
            let element_is_ref: bool = x64_lower_array_element_is_reference(return_type)
            let element_refs_label: X64OptionalLabel = if element_is_ref {
                x64_lower_reference_table(state, [0 as u32])
            }
            else {
                x64_lower_no_label()
            }
            let element_ref_count: u32 = if element_is_ref { 1 as u32 } else { 0 as u32 }
            out.push(MovRegRspOffset { dst: Rax, offset: array_offset })
            out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
            out.push(ShiftLeftCl { dst: Rax })
            out.push(MovRegImm32 { reg: Rcx, imm: 16 as u32 })
            out.push(AddRegReg { dst: Rax, src: Rcx })
            out.push(MovRspOffsetReg32 { offset: temp_size, src: Rax })
            x64_lower_gc_allocate_repeated(
                state,
                8 as u32,
                16 as u32,
                x64_lower_no_label(),
                0 as u32,
                element_refs_label,
                element_ref_count,
                array_offset,
                prefix_desc,
                element_desc,
                temp_heap,
                out)
            out.push(MovRspOffsetReg32 { offset: temp_object, src: Rax })
            out.push(MovRegRspOffset { dst: Rcx, offset: array_offset })
            out.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
            out.push(MovRegRspOffset { dst: Rcx, offset: temp_size })
            out.push(MovMemRegReg { base: Rax, offset: 8, src: Rcx })
            out.push(MovRegRspOffset { dst: Rax, offset: temp_object })
            out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(out.to_array())
        }
        if op_array_get {
            if arguments.length() < 2 {
                return Fail("数组读取内建缺少下标")
            }
            let index_offset: i32 = x64_lower_value_offset(arguments⁅1⁆, local_count, base)
            out.push(MovRegRspOffset { dst: Rax, offset: array_offset })
            out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
            out.push(MovRegRspOffset { dst: Rdx, offset: index_offset })
            out.push(ShiftLeftCl { dst: Rdx })
            out.push(AddRegReg { dst: Rax, src: Rdx })
            out.push(MovRegMemReg { dst: Rax, base: Rax, offset: 16 })
            out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(out.to_array())
        }
        if op_array_set {
            if arguments.length() < 3 {
                return Fail("数组写入内建缺少下标或值")
            }
            let index_offset: i32 = x64_lower_value_offset(arguments⁅1⁆, local_count, base)
            let value_offset: i32 = x64_lower_value_offset(arguments⁅2⁆, local_count, base)
            out.push(MovRegRspOffset { dst: Rax, offset: array_offset })
            out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
            out.push(MovRegRspOffset { dst: Rdx, offset: index_offset })
            out.push(ShiftLeftCl { dst: Rdx })
            out.push(AddRegReg { dst: Rax, src: Rdx })
            out.push(MovRegRspOffset { dst: Rcx, offset: value_offset })
            out.push(MovMemRegReg { base: Rax, offset: 16, src: Rcx })
            out.push(MovRspOffsetImm32 { offset: result_offset, value: 0 as u32 })
            return Fine(out.to_array())
        }
    }
    let mut index: usize = 0
    while index < arguments.length() {
        let argument_offset: i32 = x64_lower_value_offset(arguments⁅index⁆, local_count, base)
        let stack_index: i32 = native_abi_arg_stack_index(abi, index)
        if stack_index < 0 {
            out.push(MovRegRspOffset {
                dst: native_abi_arg_register(abi, index),
                offset: argument_offset
            })
        } else {
            out.push(MovRegRspOffset { dst: Rax, offset: argument_offset })
            out.push(MovRspOffsetReg32 {
                offset: native_abi_stack_arg_base(abi) + stack_index * 8,
                src: Rax
            })
        }
        index = index + 1
    }
    if op_closure {
        let closure_offset: i32 = x64_lower_local_offset(callee_symbol, locals, base)
        if closure_offset < 0 {
            return Fail("闭包局部变量未分配槽位：" ++ callee_symbol)
        }
        out.push(MovRegRspOffset { dst: R11, offset: closure_offset })
        out.push(CallReg { reg: R11 })
        x64_lower_push_normalize(out, x64_lower_normalize_of(return_type))
        out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
        return Fine(out.to_array())
    }
    let import_slot: i32 = state.imports.slot_declaration(declaration)
    if import_slot >= 0 {
        out.push(CallImport { slot: import_slot as usize })
    }
    else {
        let target: X64FunctionLookup = x64_lower_declared_function_id(state, declaration)
        if !target.found {
            return Fail("调用目标缺少函数身份：" ++ callee_symbol)
        }
        out.push(CallLabel { label: x64_lower_function_label(state, target.function) })
    }
    x64_lower_push_normalize(out, x64_lower_normalize_of(return_type))
    out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
    return Fine(out.to_array())
}


# 取类型名的基名：去掉命名空间前缀与泛型实参部分。
micro x64_lower_type_base_name(type_name: utf8) -> utf8 {
    let mut cut: usize = type_name.length()
    let mut index: usize = 0
    while index < type_name.length() {
        let ch: utf8 = type_name.slice(index, 1)
        if ch == "<" || ch == "⟨" {
            cut = index
            break
        }
        index = index + 1
    }
    let head: utf8 = type_name.slice(0, cut)
    let mut start: usize = 0
    let mut cursor: usize = 0
    while cursor < head.length() {
        let ch: utf8 = head.slice(cursor, 1)
        if ch == "." || ch == ":" {
            start = cursor + 1
        }
        cursor = cursor + 1
    }
    return head.slice(start, head.length() - start)
}

micro x64_lower_name_ends_with_dot(text: utf8, name: utf8) -> bool {
    let text_len: usize = text.byte_length()
    let name_len: usize = name.byte_length()
    if name_len == 0 || text_len <= name_len {
        return false
    }
    if text.byte_at(text_len - name_len - 1) != 46 as u8 {
        return false
    }
    let mut index: usize = 0
    while index < name_len {
        if text.byte_at(text_len - name_len + index) != name.byte_at(index) {
            return false
        }
        index = index + 1
    }
    return true
}

micro x64_lower_type_alias_target(decl: MirTypeDecl) -> utf8 {
    if decl.fields.length() == 1 && decl.fields⁅0⁆.name == "target" {
        return decl.fields⁅0⁆.ty
    }
    return ""
}

micro x64_lower_type_hash(text: utf8) -> usize {
    let length: usize = text.byte_length()
    let mut hash: usize = 2166136261
    let mut index: usize = 0
    while index < length {
        hash = hash ^ (text.byte_at(index) as usize)
        hash = hash * 16777619
        index = index + 1
    }
    return hash
}

micro x64_lower_type_slot(state: X64LowerState, name: utf8) -> i32 {
    if state.type_capacity == 0 || name.length() == 0 {
        return -1
    }
    let mut slot: usize = x64_lower_type_hash(name) % state.type_capacity
    let mut probes: usize = 0
    while probes < state.type_capacity {
        let current: utf8 = state.type_keys⁅slot⁆
        if current.length() == 0 {
            return -1
        }
        if current == name {
            return slot as i32
        }
        slot = (slot + 1) % state.type_capacity
        probes = probes + 1
    }
    return -1
}

# 建立类型名索引：同名保留首项与备选项，单字段 `target` 别名记录目标类型。
micro x64_lower_index_types(mut state: X64LowerState) -> unit {
    let mut capacity: usize = 16
    while capacity < state.types.length() * 2 + 8 {
        capacity = capacity * 2
    }
    let mut keys: ArrayList<utf8> = ArrayList::new(capacity)
    let mut first: ArrayList<i32> = ArrayList::new(capacity)
    let mut alt: ArrayList<i32> = ArrayList::new(capacity)
    let mut alias: ArrayList<utf8> = ArrayList::new(capacity)
    let mut fill: usize = 0
    while fill < capacity {
        keys.push("")
        first.push(-1)
        alt.push(-1)
        alias.push("")
        fill = fill + 1
    }
    let mut index: usize = 0
    while index < state.types.length() {
        let decl: MirTypeDecl = state.types⁅index⁆
        let name: utf8 = decl.name
        if name.length() > 0 {
            let mut slot: usize = x64_lower_type_hash(name) % capacity
            let mut probes: usize = 0
            while probes < capacity && keys⁅slot⁆.length() > 0 && keys⁅slot⁆ != name {
                slot = (slot + 1) % capacity
                probes = probes + 1
            }
            if keys⁅slot⁆.length() == 0 {
                keys⁅slot⁆ = name
            }
            let alias_target: utf8 = x64_lower_type_alias_target(decl)
            if alias_target.length() > 0 {
                if alias⁅slot⁆.length() == 0 {
                    alias⁅slot⁆ = alias_target
                }
            }
            else if first⁅slot⁆ < 0 {
                first⁅slot⁆ = index as i32
            }
            else if alt⁅slot⁆ < 0 {
                alt⁅slot⁆ = index as i32
            }
        }
        if decl.namespace_name.length() > 0 && name.length() > 0 {
            let qualified: utf8 = decl.namespace_name ++ "." ++ name
            let mut qualified_slot: usize = x64_lower_type_hash(qualified) % capacity
            let mut qualified_probes: usize = 0
            while qualified_probes < capacity && keys⁅qualified_slot⁆.length() > 0 && keys⁅qualified_slot⁆ != qualified {
                qualified_slot = (qualified_slot + 1) % capacity
                qualified_probes = qualified_probes + 1
            }
            if keys⁅qualified_slot⁆.length() == 0 {
                keys⁅qualified_slot⁆ = qualified
                first⁅qualified_slot⁆ = index as i32
            }
        }
        index = index + 1
    }
    state.type_keys = keys.to_array()
    state.type_first = first.to_array()
    state.type_alt = alt.to_array()
    state.type_alias = alias.to_array()
    state.type_capacity = capacity
}

# 在当前模块的类型声明中定位结构布局；兼容限定名、泛型实例与裸名。
micro x64_lower_type_decl(state: X64LowerState, type_name: utf8) -> i32 {
    let mut query: utf8 = type_name
    let mut alias_guard: i32 = 0
    while alias_guard < 8 {
        let exact_slot: i32 = x64_lower_type_slot(state, query)
        if exact_slot >= 0 {
            let slot: usize = exact_slot as usize
            if state.type_first⁅slot⁆ >= 0 {
                return state.type_first⁅slot⁆
            }
            let alias_target: utf8 = state.type_alias⁅slot⁆
            if alias_target.length() > 0 {
                query = alias_target
                alias_guard = alias_guard + 1
                continue
            }
        }
        let base_name: utf8 = x64_lower_type_base_name(query)
        if base_name != query {
            let base_slot: i32 = x64_lower_type_slot(state, base_name)
            if base_slot >= 0 {
                let slot: usize = base_slot as usize
                if state.type_first⁅slot⁆ >= 0 {
                    return state.type_first⁅slot⁆
                }
                let alias_target: utf8 = state.type_alias⁅slot⁆
                if alias_target.length() > 0 {
                    query = alias_target
                    alias_guard = alias_guard + 1
                    continue
                }
            }
        }
        break
    }
    let base_name: utf8 = x64_lower_type_base_name(query)
    # 内建文本别名：`type utf8 = Utf8Text;` / `type utf16 = Utf16Text;`。
    let mut alias_name: utf8 = ""
    if base_name == "utf8" || base_name == "string" {
        alias_name = "Utf8Text"
    }
    else if base_name == "utf16" {
        alias_name = "Utf16Text"
    }
    if alias_name.length() > 0 {
        let alias_slot: i32 = x64_lower_type_slot(state, alias_name)
        if alias_slot >= 0 {
            let slot: usize = alias_slot as usize
            if state.type_first⁅slot⁆ >= 0 {
                return state.type_first⁅slot⁆
            }
        }
    }
    return -1
}

micro x64_lower_type_alt_decl(state: X64LowerState, type_name: utf8) -> i32 {
    let base_name: utf8 = x64_lower_type_base_name(type_name)
    let slot_value: i32 = x64_lower_type_slot(state, base_name)
    if slot_value < 0 {
        return -1
    }
    let slot: usize = slot_value as usize
    if slot < state.type_alt.length() {
        return state.type_alt⁅slot⁆
    }
    return -1
}

# 原生堆分配统一由 x64_lower_gc_allocate* 进入共享托管堆（见 x64_lower_gc.v）。

# 结构字段主布局：字段按声明顺序各占一个 8 字节槽。
micro x64_lower_struct_field_offset(state: X64LowerState, type_name: utf8, field: utf8) -> i32 {
    let type_index: i32 = x64_lower_type_decl(state, type_name)
    if type_index < 0 {
        return -1
    }
    let decl: MirTypeDecl = state.types⁅type_index as usize⁆
    let mut index: usize = 0
    while index < decl.fields.length() {
        if decl.fields⁅index⁆.name == field {
            return (index * 8) as i32
        }
        index = index + 1
    }
    # 同短名跨命名空间的结构可能字段不同：首个声明缺字段时再查备选声明。
    let alt_value: i32 = x64_lower_type_alt_decl(state, type_name)
    if alt_value >= 0 {
        let alt_index: usize = alt_value as usize
        if alt_index < state.types.length() {
            let candidate: MirTypeDecl = state.types⁅alt_index⁆
            let mut field_index: usize = 0
            while field_index < candidate.fields.length() {
                if candidate.fields⁅field_index⁆.name == field {
                    return (field_index * 8) as i32
                }
                field_index = field_index + 1
            }
        }
    }
    return -1
}

# 结构字面量布局：同短名多声明时，优先选择包含全部给定字段的声明。
micro x64_lower_type_decl_for_fields(state: X64LowerState, type_name: utf8, field_names: [utf8]) -> i32 {
    let fallback: i32 = x64_lower_type_decl(state, type_name)
    if fallback >= 0 {
        let fallback_decl: MirTypeDecl = state.types⁅fallback as usize⁆
        let mut all_found: bool = true
        let mut field_index: usize = 0
        while field_index < field_names.length() {
            let mut found: bool = false
            let mut decl_index: usize = 0
            while decl_index < fallback_decl.fields.length() {
                if fallback_decl.fields⁅decl_index⁆.name == field_names⁅field_index⁆ {
                    found = true
                    break
                }
                decl_index = decl_index + 1
            }
            if !found {
                all_found = false
                break
            }
            field_index = field_index + 1
        }
        if all_found {
            return fallback
        }
    }
    let alt_value: i32 = x64_lower_type_alt_decl(state, type_name)
    if alt_value >= 0 {
        let alt_index: usize = alt_value as usize
        if alt_index < state.types.length() {
            let decl: MirTypeDecl = state.types⁅alt_index⁆
            let mut all_found: bool = true
            let mut field_index: usize = 0
            while field_index < field_names.length() {
                let mut found: bool = false
                let mut decl_index: usize = 0
                while decl_index < decl.fields.length() {
                    if decl.fields⁅decl_index⁆.name == field_names⁅field_index⁆ {
                        found = true
                        break
                    }
                    decl_index = decl_index + 1
                }
                if !found {
                    all_found = false
                    break
                }
                field_index = field_index + 1
            }
            if all_found {
                return alt_index as i32
            }
        }
    }
    return fallback
}

# 元组字段布局：与数组字面量共用 16 字节头，第 n 个字段位于 `16 + n * 8`。
micro x64_lower_tuple_field_offset(type_name: utf8, field: utf8) -> i32 {
    if field.length() == 0 || !type_name.starts_with("(") || !type_name.ends_with(")") {
        return -1
    }
    let mut index: i32 = 0
    let mut cursor: usize = 0
    while cursor < field.length() {
        let ch: utf8 = field.slice(cursor, 1)
        let mut digit: i32 = -1
        if ch == "0" { digit = 0 }
        if ch == "1" { digit = 1 }
        if ch == "2" { digit = 2 }
        if ch == "3" { digit = 3 }
        if ch == "4" { digit = 4 }
        if ch == "5" { digit = 5 }
        if ch == "6" { digit = 6 }
        if ch == "7" { digit = 7 }
        if ch == "8" { digit = 8 }
        if ch == "9" { digit = 9 }
        if digit < 0 {
            return -1
        }
        index = index * 10 + digit
        cursor = cursor + 1
    }
    return 16 + index * 8
}

micro x64_lower_struct_new(
    state: X64LowerState,
    instruction: MirInstruction,
    type_name: utf8,
    field_names: [utf8],
    field_values: [u32],
    local_count: usize,
    base: u32,
    value_count: u32
) -> Result<[X64Instruction], utf8> {
    let type_index: i32 = x64_lower_type_decl_for_fields(state, type_name, field_names)
    if type_index < 0 {
        return Fail("MIR 结构类型未声明：" ++ type_name)
    }
    let decl: MirTypeDecl = state.types⁅type_index as usize⁆
    let object_bytes: u32 = (decl.fields.length() * 8) as u32
    let temp_heap: i32 = x64_lower_value_offset(value_count + 1, local_count, base)
    let temp_object: i32 = x64_lower_value_offset(value_count + 2, local_count, base)
    let desc_offset: i32 = x64_lower_value_offset(value_count + 10, local_count, base)
    let result_offset: i32 = x64_lower_value_offset(instruction.result, local_count, base)
    let refs_label: X64OptionalLabel = x64_lower_reference_table(state, decl.reference_offsets)
    let ref_count: u32 = decl.reference_offsets.length() as u32
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    x64_lower_gc_allocate_fixed(state, 8 as u32, object_bytes, refs_label, ref_count, desc_offset, temp_heap, out)
    out.push(MovRspOffsetReg32 { offset: temp_object, src: Rax })
    let mut field_index: usize = 0
    while field_index < field_names.length() {
        let field_offset: i32 = x64_lower_struct_field_offset(state, type_name, field_names⁅field_index⁆)
        if field_offset < 0 {
            return Fail("MIR 结构缺少字段：" ++ type_name ++ "." ++ field_names⁅field_index⁆)
        }
        let value_offset: i32 = x64_lower_value_offset(field_values⁅field_index⁆, local_count, base)
        out.push(MovRegRspOffset { dst: Rcx, offset: value_offset })
        out.push(MovRegRspOffset { dst: Rax, offset: temp_object })
        out.push(MovMemRegReg { base: Rax, offset: field_offset, src: Rcx })
        field_index = field_index + 1
    }
    out.push(MovRegRspOffset { dst: Rax, offset: temp_object })
    out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
    return Fine(out.to_array())
}

# 数组主布局：16 字节头 `{i64 元素个数, i64 分配字节数}`，元素从偏移 16 起每槽 8 字节。
micro x64_lower_array_literal(
    state: X64LowerState,
    instruction: MirInstruction,
    elements: [u32],
    local_count: usize,
    base: u32,
    value_count: u32
) -> Result<[X64Instruction], utf8> {
    let count: u32 = elements.length() as u32
    let total_bytes: u32 = 16 as u32 + count * 8 as u32
    let temp_heap: i32 = x64_lower_value_offset(value_count + 1, local_count, base)
    let temp_object: i32 = x64_lower_value_offset(value_count + 2, local_count, base)
    let desc_offset: i32 = x64_lower_value_offset(value_count + 10, local_count, base)
    let result_offset: i32 = x64_lower_value_offset(instruction.result, local_count, base)
    let result_ty: utf8 = instruction.ty
    let mut ref_offsets: [u32] = []
    if result_ty.trim().starts_with("[") {
        if x64_lower_array_element_is_reference(result_ty) {
            let mut offsets: ArrayList<u32> = ArrayList::new(elements.length())
            let mut offset_index: usize = 0
            while offset_index < elements.length() {
                offsets.push((16 + offset_index * 8) as u32)
                offset_index = offset_index + 1
            }
            ref_offsets = offsets.to_array()
        }
    }
    else {
        ref_offsets = x64_lower_tuple_reference_offsets(result_ty)
    }
    let refs_label: X64OptionalLabel = x64_lower_reference_table(state, ref_offsets)
    let ref_count: u32 = ref_offsets.length() as u32
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    x64_lower_gc_allocate_fixed(state, 8 as u32, total_bytes, refs_label, ref_count, desc_offset, temp_heap, out)
    out.push(MovRspOffsetReg32 { offset: temp_object, src: Rax })
    out.push(MovRegRspOffset { dst: Rax, offset: temp_object })
    out.push(MovMemRegImm32 { base: Rax, offset: 0, value: count })
    out.push(MovMemRegImm32 { base: Rax, offset: 8, value: total_bytes })
    let mut element_index: usize = 0
    while element_index < elements.length() {
        let value_offset: i32 = x64_lower_value_offset(elements⁅element_index⁆, local_count, base)
        out.push(MovRegRspOffset { dst: Rcx, offset: value_offset })
        out.push(MovRegRspOffset { dst: Rax, offset: temp_object })
        out.push(MovMemRegReg {
            base: Rax,
            offset: 16 + (element_index * 8) as i32,
            src: Rcx
        })
        element_index = element_index + 1
    }
    out.push(MovRegRspOffset { dst: Rax, offset: temp_object })
    out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
    return Fine(out.to_array())
}

micro x64_lower_variant_tag(state: X64LowerState, type_name: utf8, variant: utf8) -> i32 {
    let type_index: i32 = x64_lower_type_decl(state, type_name)
    if type_index < 0 {
        return -1
    }
    let decl: MirTypeDecl = state.types⁅type_index as usize⁆
    let mut index: usize = 0
    while index < decl.variants.length() {
        if decl.variants⁅index⁆ == variant {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro x64_lower_variant_field_offset(state: X64LowerState, type_name: utf8, variant: utf8, field: utf8) -> i32 {
    let type_index: i32 = x64_lower_type_decl(state, type_name)
    if type_index < 0 {
        return -1
    }
    let decl: MirTypeDecl = state.types⁅type_index as usize⁆
    let mut variant_index: usize = 0
    while variant_index < decl.variant_decls.length() {
        let variant_decl: MirVariantDecl = decl.variant_decls⁅variant_index⁆
        if variant_decl.name == variant {
            let mut field_index: usize = 0
            while field_index < variant_decl.fields.length() {
                if variant_decl.fields⁅field_index⁆ == field {
                    return (field_index * 8) as i32
                }
                field_index = field_index + 1
            }
            return -1
        }
        variant_index = variant_index + 1
    }
    return -1
}

# 写入 `{u32 tag, 4 字节填充, i64 payload}` 载体；无载荷变体只写 tag。
micro x64_lower_variant_reference_offsets(state: X64LowerState, type_name: utf8, variant: utf8) -> [u32] {
    let type_index: i32 = x64_lower_type_decl(state, type_name)
    if type_index < 0 {
        return []
    }
    let decl: MirTypeDecl = state.types⁅type_index as usize⁆
    let mut index: usize = 0
    while index < decl.variant_decls.length() {
        if decl.variant_decls⁅index⁆.name == variant {
            return decl.variant_decls⁅index⁆.reference_offsets
        }
        index = index + 1
    }
    return []
}

micro x64_lower_variant_construct(
    state: X64LowerState,
    instruction: MirInstruction,
    type_name: utf8,
    variant: utf8,
    field_names: [utf8],
    field_values: [u32],
    local_count: usize,
    base: u32,
    value_count: u32
) -> Result<[X64Instruction], utf8> {
    let tag: i32 = x64_lower_variant_tag(state, type_name, variant)
    if tag < 0 {
        return Fail("MIR 变体声明缺失：" ++ type_name ++ "." ++ variant)
    }
    let temp_heap: i32 = x64_lower_value_offset(value_count + 1, local_count, base)
    let temp_carrier: i32 = x64_lower_value_offset(value_count + 2, local_count, base)
    let temp_payload: i32 = x64_lower_value_offset(value_count + 3, local_count, base)
    let desc_offset: i32 = x64_lower_value_offset(value_count + 10, local_count, base)
    let result_offset: i32 = x64_lower_value_offset(instruction.result, local_count, base)
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    let has_payload: bool = field_names.length() > 0
    if has_payload {
        let payload_bytes: u32 = (field_names.length() * 8) as u32
        let payload_refs: [u32] = x64_lower_variant_reference_offsets(state, type_name, variant)
        let payload_refs_label: X64OptionalLabel = x64_lower_reference_table(state, payload_refs)
        let payload_ref_count: u32 = payload_refs.length() as u32
        x64_lower_gc_allocate_fixed(
            state,
            8 as u32,
            payload_bytes,
            payload_refs_label,
            payload_ref_count,
            desc_offset,
            temp_heap,
            out)
        out.push(MovRspOffsetReg32 { offset: temp_payload, src: Rax })
        let mut field_index: usize = 0
        while field_index < field_names.length() {
            let field_offset: i32 = x64_lower_variant_field_offset(
                state,
                type_name,
                variant,
                field_names⁅field_index⁆)
            if field_offset < 0 {
                return Fail("MIR 变体缺少字段：" ++ type_name ++ "." ++ variant ++ "." ++ field_names⁅field_index⁆)
            }
            let value_offset: i32 = x64_lower_value_offset(field_values⁅field_index⁆, local_count, base)
            out.push(MovRegRspOffset { dst: Rcx, offset: value_offset })
            out.push(MovRegRspOffset { dst: Rax, offset: temp_payload })
            out.push(MovMemRegReg { base: Rax, offset: field_offset, src: Rcx })
            field_index = field_index + 1
        }
    }
    let carrier_refs_label: X64OptionalLabel = x64_lower_reference_table(state, [8 as u32])
    x64_lower_gc_allocate_fixed(
        state,
        8 as u32,
        16 as u32,
        carrier_refs_label,
        1 as u32,
        desc_offset,
        temp_heap,
        out)
    out.push(MovRspOffsetReg32 { offset: temp_carrier, src: Rax })
    out.push(MovMemRegImm32 { base: Rax, offset: 0, value: tag as u32 })
    if has_payload {
        out.push(MovRegRspOffset { dst: Rcx, offset: temp_payload })
        out.push(MovRegRspOffset { dst: Rax, offset: temp_carrier })
        out.push(MovMemRegReg { base: Rax, offset: 8, src: Rcx })
    }
    out.push(MovRegRspOffset { dst: Rax, offset: temp_carrier })
    out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
    return Fine(out.to_array())
}

