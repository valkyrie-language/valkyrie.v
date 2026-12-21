namespace nyar.language.valkyrie.mir;

using nyar.language.valkyrie.mir;

using std.collection::{ArrayList};
using std.types::{Result};
using std.data.text.valkyrie;
using std.data.binary.x64::{X64Encoder, EncodedModule, x64_encoder, X64Instruction};
using std.data.binary.x64::{Label, SubRsp, AddRsp, MovRegImm32, MovRegImm64, MovRegReg, XorReg, LeaRipRelative};
using std.data.binary.x64::{X64Label, x64_set_label};
using std.data.binary.x64::{MovRegRspOffset, MovRspOffsetReg32, MovRspOffsetImm32, AddRegReg, SubRegReg, ImulRegReg, IdivReg};
using std.data.binary.x64::{MovMemRegReg, MovRegMemReg, LeaRegMem};
using std.data.binary.x64::{AndRegReg, OrRegReg, XorReg64, NotReg};
using std.data.binary.x64::{ShiftLeftCl, ShiftRightArithmeticCl, ShiftRightLogicalCl, DivReg};
using std.data.binary.x64::{CmpRegReg, SetccRax, CmpRegImm32, NegReg, Je, Jne, Jmp, CallLabel, CallReg, Ret};
using std.data.binary.x64::{SignExtend8, SignExtend16, SignExtend32, ZeroExtend8, ZeroExtend16, ZeroExtend32};
using std.data.binary.x64::{Reg64, Rax, Rcx, Rdx, R8, R9, R10, R11, Rdi, Rsi};
using std.data.binary.x64::{ConditionCode, Equal, NotEqual, Less, LessEqual, Greater, GreaterEqual};
using std.data.binary.x64::{Below, BelowEqual, Above, AboveEqual};
using std.data.binary.x64::{CallImport, X64TextPtrFixup};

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

# 被指类型的访存宽度（字节）：1/2/4/8。
micro x64_lower_pointee_width(ty: utf8) -> i32 {
    if ty == "u8" || ty == "i8" || ty == "bool" {
        return 1
    }
    if ty == "u16" || ty == "i16" {
        return 2
    }
    if ty == "u32" || ty == "i32" || ty == "char" || ty == "f32" {
        return 4
    }
    return 8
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
    x64_lower_push_normalize(out, x64_lower_normalize_code(result_ty))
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
    value_count: u32
) -> [X64Instruction] {
    let raw: [u8] = value.bytes()
    let count: u32 = raw.length() as u32
    let total_bytes: u32 = 16 as u32 + count * 8 as u32
    let temp_heap: i32 = x64_lower_value_offset(value_count, local_count, base)
    let temp_array: i32 = x64_lower_value_offset(value_count + 1, local_count, base)
    let heap_slot: usize = x64_lower_ensure_import(state, "@win32:GetProcessHeap", "kernel32.dll", "GetProcessHeap")
    let alloc_slot: usize = x64_lower_ensure_import(state, "@win32:HeapAlloc", "kernel32.dll", "HeapAlloc")
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    out.push(CallImport { slot: heap_slot })
    out.push(MovRspOffsetReg32 { offset: temp_heap, src: Rax })
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_heap })
    out.push(MovRegImm32 { reg: Rdx, imm: 8 as u32 })
    out.push(MovRegImm32 { reg: R8, imm: total_bytes })
    out.push(CallImport { slot: alloc_slot })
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
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_heap })
    out.push(MovRegImm32 { reg: Rdx, imm: 8 as u32 })
    out.push(MovRegImm32 { reg: R8, imm: 8 as u32 })
    out.push(CallImport { slot: alloc_slot })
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
    value_count: u32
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
    let heap_slot: usize = x64_lower_ensure_import(state, "@win32:GetProcessHeap", "kernel32.dll", "GetProcessHeap")
    let alloc_slot: usize = x64_lower_ensure_import(state, "@win32:HeapAlloc", "kernel32.dll", "HeapAlloc")
    let left_loop: utf8 = x64_lower_next_label(state, "concat:left")
    let left_done: utf8 = left_loop ++ ":done"
    let right_loop: utf8 = x64_lower_next_label(state, "concat:right")
    let right_done: utf8 = right_loop ++ ":done"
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
    out.push(CallImport { slot: heap_slot })
    out.push(MovRspOffsetReg32 { offset: temp_heap, src: Rax })
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_heap })
    out.push(MovRegImm32 { reg: Rdx, imm: 8 as u32 })
    out.push(MovRegRspOffset { dst: R8, offset: temp_size })
    out.push(CallImport { slot: alloc_slot })
    out.push(MovRspOffsetReg32 { offset: temp_out_array, src: Rax })
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_total })
    out.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_size })
    out.push(MovMemRegReg { base: Rax, offset: 8, src: Rcx })
    # 分配 Utf8Text 对象并挂接输出数组。
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_heap })
    out.push(MovRegImm32 { reg: Rdx, imm: 8 as u32 })
    out.push(MovRegImm32 { reg: R8, imm: 8 as u32 })
    out.push(CallImport { slot: alloc_slot })
    out.push(MovRspOffsetReg32 { offset: temp_out, src: Rax })
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_out_array })
    out.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
    # 复制左数组各槽。
    out.push(XorReg { dst: Rax, src: Rax })
    out.push(MovRspOffsetReg32 { offset: temp_index, src: Rax })
    out.push(Label { name: left_loop })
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
    out.push(Label { name: left_done })
    # 复制右数组各槽到 left_len 之后。
    out.push(XorReg { dst: Rax, src: Rax })
    out.push(MovRspOffsetReg32 { offset: temp_index, src: Rax })
    out.push(Label { name: right_loop })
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
    out.push(Label { name: right_done })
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
    x64_lower_push_normalize(out, x64_lower_normalize_code(result_ty))
    out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
    return Fine(out.to_array())
}

micro x64_lower_call(
    state: X64LowerState,
    locals: [utf8],
    symbol: utf8,
    arguments: [u32],
    result: u32,
    local_count: usize,
    base: u32,
    abi: ValkyrieX64Abi,
    return_type: utf8,
    value_count: u32
) -> Result<[X64Instruction], utf8> {
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    let result_offset: i32 = x64_lower_value_offset(result, local_count, base)
    if symbol == "__builtin.raise" {
        let raise_slot: usize = x64_lower_ensure_import(state, "@win32:RaiseException", "kernel32.dll", "RaiseException")
        out.push(MovRegImm32 { reg: Rcx, imm: 0xC0000409 as u32 })
        out.push(XorReg { dst: Rdx, src: Rdx })
        out.push(XorReg { dst: R8, src: R8 })
        out.push(XorReg { dst: R9, src: R9 })
        out.push(CallImport { slot: raise_slot })
        out.push(MovRspOffsetImm32 { offset: result_offset, value: 0 as u32 })
        return Fine(out.to_array())
    }
    if symbol == "__x64_op.array.new" || symbol == "__x64_op.array.length"
        || symbol == "__x64_op.array.get" || symbol == "__x64_op.array.set"
        || symbol == "__builtin.length" || symbol == "__builtin.is_empty"
        || symbol == "__builtin.array_push" {
        if arguments.length() == 0 {
            return Fail("数组内建调用缺少实参：" ++ symbol)
        }
        let array_offset: i32 = x64_lower_value_offset(arguments⁅0⁆, local_count, base)
        if symbol == "__builtin.array_push" {
            if arguments.length() < 2 {
                return Fail("数组追加内建缺少元素")
            }
            let value_offset: i32 = x64_lower_value_offset(arguments⁅1⁆, local_count, base)
            let temp_len: i32 = x64_lower_value_offset(value_count, local_count, base)
            let temp_size: i32 = x64_lower_value_offset(value_count + 1, local_count, base)
            let temp_heap: i32 = x64_lower_value_offset(value_count + 2, local_count, base)
            let temp_new: i32 = x64_lower_value_offset(value_count + 3, local_count, base)
            let temp_index: i32 = x64_lower_value_offset(value_count + 4, local_count, base)
            let heap_slot: usize = x64_lower_ensure_import(state, "@win32:GetProcessHeap", "kernel32.dll", "GetProcessHeap")
            let alloc_slot: usize = x64_lower_ensure_import(state, "@win32:HeapAlloc", "kernel32.dll", "HeapAlloc")
            let loop_label: utf8 = x64_lower_next_label(state, "array_push_loop")
            let done_label: utf8 = x64_lower_next_label(state, "array_push_done")
            out.push(MovRegRspOffset { dst: Rax, offset: array_offset })
            out.push(MovRegMemReg { dst: Rax, base: Rax, offset: 0 })
            out.push(MovRspOffsetReg32 { offset: temp_len, src: Rax })
            out.push(MovRegImm32 { reg: Rcx, imm: 1 as u32 })
            out.push(AddRegReg { dst: Rax, src: Rcx })
            out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
            out.push(ShiftLeftCl { dst: Rax })
            out.push(MovRegImm32 { reg: Rcx, imm: 16 as u32 })
            out.push(AddRegReg { dst: Rax, src: Rcx })
            out.push(MovRspOffsetReg32 { offset: temp_size, src: Rax })
            out.push(CallImport { slot: heap_slot })
            out.push(MovRspOffsetReg32 { offset: temp_heap, src: Rax })
            out.push(MovRegRspOffset { dst: Rcx, offset: temp_heap })
            out.push(MovRegImm32 { reg: Rdx, imm: 8 as u32 })
            out.push(MovRegRspOffset { dst: R8, offset: temp_size })
            out.push(CallImport { slot: alloc_slot })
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
            out.push(Label { name: loop_label })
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
            out.push(Label { name: done_label })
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
        if symbol == "__x64_op.array.length" || symbol == "__builtin.length" {
            out.push(MovRegRspOffset { dst: Rax, offset: array_offset })
            out.push(MovRegMemReg { dst: Rax, base: Rax, offset: 0 })
            out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(out.to_array())
        }
        if symbol == "__builtin.is_empty" {
            out.push(MovRegRspOffset { dst: Rax, offset: array_offset })
            out.push(MovRegMemReg { dst: Rax, base: Rax, offset: 0 })
            out.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
            out.push(SetccRax { cc: Equal })
            out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(out.to_array())
        }
        if symbol == "__x64_op.array.new" {
            let temp_size: i32 = x64_lower_value_offset(value_count, local_count, base)
            let temp_heap: i32 = x64_lower_value_offset(value_count + 1, local_count, base)
            let temp_object: i32 = x64_lower_value_offset(value_count + 2, local_count, base)
            let heap_slot: usize = x64_lower_ensure_import(state, "@win32:GetProcessHeap", "kernel32.dll", "GetProcessHeap")
            let alloc_slot: usize = x64_lower_ensure_import(state, "@win32:HeapAlloc", "kernel32.dll", "HeapAlloc")
            out.push(MovRegRspOffset { dst: Rax, offset: array_offset })
            out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
            out.push(ShiftLeftCl { dst: Rax })
            out.push(MovRegImm32 { reg: Rcx, imm: 16 as u32 })
            out.push(AddRegReg { dst: Rax, src: Rcx })
            out.push(MovRspOffsetReg32 { offset: temp_size, src: Rax })
            out.push(CallImport { slot: heap_slot })
            out.push(MovRspOffsetReg32 { offset: temp_heap, src: Rax })
            out.push(MovRegRspOffset { dst: Rcx, offset: temp_heap })
            out.push(MovRegImm32 { reg: Rdx, imm: 8 as u32 })
            out.push(MovRegRspOffset { dst: R8, offset: temp_size })
            out.push(CallImport { slot: alloc_slot })
            out.push(MovRspOffsetReg32 { offset: temp_object, src: Rax })
            out.push(MovRegRspOffset { dst: Rcx, offset: array_offset })
            out.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
            out.push(MovRegRspOffset { dst: Rcx, offset: temp_size })
            out.push(MovMemRegReg { base: Rax, offset: 8, src: Rcx })
            out.push(MovRegRspOffset { dst: Rax, offset: temp_object })
            out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(out.to_array())
        }
        if symbol == "__x64_op.array.get" {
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
        if symbol == "__x64_op.array.set" {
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
        let stack_index: i32 = x64_lower_arg_stack_index(abi, index)
        if stack_index < 0 {
            out.push(MovRegRspOffset {
                dst: x64_lower_arg_register(abi, index),
                offset: argument_offset
            })
        } else {
            out.push(MovRegRspOffset { dst: Rax, offset: argument_offset })
            out.push(MovRspOffsetReg32 {
                offset: x64_lower_stack_arg_base(abi) + stack_index * 8,
                src: Rax
            })
        }
        index = index + 1
    }
    if symbol.starts_with("__closure.") {
        let closure_name: utf8 = symbol.slice(10, symbol.length() - 10)
        let closure_offset: i32 = x64_lower_local_offset(closure_name, locals, base)
        if closure_offset < 0 {
            return Fail("闭包局部变量未分配槽位：" ++ closure_name)
        }
        out.push(MovRegRspOffset { dst: R11, offset: closure_offset })
        out.push(CallReg { reg: R11 })
        x64_lower_push_normalize(out, x64_lower_normalize_code(return_type))
        out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
        return Fine(out.to_array())
    }
    let import_slot: i32 = x64_lower_import_slot(state, symbol)
    if import_slot >= 0 {
        out.push(CallImport { slot: import_slot as usize })
    }
    else {
        out.push(CallLabel { label: x64_lower_function_label(symbol) })
    }
    x64_lower_push_normalize(out, x64_lower_normalize_code(return_type))
    out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
    return Fine(out.to_array())
}

micro x64_lower_function_label(symbol: utf8) -> utf8 {
    return "fn:{symbol}"
}

micro x64_lower_block_label(symbol: utf8, block_id: u32) -> utf8 {
    return "fn:{symbol}#b{block_id}"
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

# 在当前模块的类型声明中定位结构布局；兼容限定名、泛型实例与裸名。
micro x64_lower_type_decl(state: X64LowerState, type_name: utf8) -> i32 {
    let base_name: utf8 = x64_lower_type_base_name(type_name)
    let mut index: usize = 0
    while index < state.types.length() {
        let decl: MirTypeDecl = state.types⁅index⁆
        if decl.name == type_name {
            return index as i32
        }
        if decl.name == base_name {
            return index as i32
        }
        if type_name.ends_with("." ++ decl.name) {
            return index as i32
        }
        index = index + 1
    }
    # 内建文本别名：`type utf8 = Utf8Text;` / `type utf16 = Utf16Text;`。
    let mut alias_name: utf8 = ""
    if base_name == "utf8" || base_name == "string" {
        alias_name = "Utf8Text"
    }
    else if base_name == "utf16" {
        alias_name = "Utf16Text"
    }
    if alias_name.length() > 0 {
        let mut alias_index: usize = 0
        while alias_index < state.types.length() {
            if state.types⁅alias_index⁆.name == alias_name {
                return alias_index as i32
            }
            alias_index = alias_index + 1
        }
    }
    return -1
}

# 原生堆分配统一入口：语言对象/数组/文本对象都经这里申请内存。
# 回收合同（运行时根帧 + 标记清扫）接入时只需替换本函数与 x64_lower_heap_free。
micro x64_lower_heap_allocate(
    state: X64LowerState,
    size_offset: i32,
    heap_offset: i32,
    mut out: ArrayList<X64Instruction>
) -> unit {
    let heap_slot: usize = x64_lower_ensure_import(state, "@win32:GetProcessHeap", "kernel32.dll", "GetProcessHeap")
    let alloc_slot: usize = x64_lower_ensure_import(state, "@win32:HeapAlloc", "kernel32.dll", "HeapAlloc")
    out.push(CallImport { slot: heap_slot })
    out.push(MovRspOffsetReg32 { offset: heap_offset, src: Rax })
    # HeapAlloc(hHeap, HEAP_ZERO_MEMORY, dwBytes)
    out.push(MovRegRspOffset { dst: Rcx, offset: heap_offset })
    out.push(MovRegImm32 { reg: Rdx, imm: 8 as u32 })
    out.push(MovRegRspOffset { dst: R8, offset: size_offset })
    out.push(CallImport { slot: alloc_slot })
}

# 原生堆释放统一入口：`pointer_offset` 必须持有由 x64_lower_heap_allocate 返回的地址。
micro x64_lower_heap_free(
    state: X64LowerState,
    pointer_offset: i32,
    heap_offset: i32,
    mut out: ArrayList<X64Instruction>
) -> unit {
    let heap_slot: usize = x64_lower_ensure_import(state, "@win32:GetProcessHeap", "kernel32.dll", "GetProcessHeap")
    let free_slot: usize = x64_lower_ensure_import(state, "@win32:HeapFree", "kernel32.dll", "HeapFree")
    out.push(CallImport { slot: heap_slot })
    out.push(MovRspOffsetReg32 { offset: heap_offset, src: Rax })
    # HeapFree(hHeap, 0, lpMem)
    out.push(MovRegRspOffset { dst: Rcx, offset: heap_offset })
    out.push(MovRegImm32 { reg: Rdx, imm: 0 as u32 })
    out.push(MovRegRspOffset { dst: R8, offset: pointer_offset })
    out.push(CallImport { slot: free_slot })
}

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
    return -1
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
    let type_index: i32 = x64_lower_type_decl(state, type_name)
    if type_index < 0 {
        return Fail("MIR 结构类型未声明：" ++ type_name)
    }
    let decl: MirTypeDecl = state.types⁅type_index as usize⁆
    let object_bytes: u32 = (decl.fields.length() * 8) as u32
    let temp_size: i32 = x64_lower_value_offset(value_count, local_count, base)
    let temp_heap: i32 = x64_lower_value_offset(value_count + 1, local_count, base)
    let temp_object: i32 = x64_lower_value_offset(value_count + 2, local_count, base)
    let result_offset: i32 = x64_lower_value_offset(instruction.result, local_count, base)
    let heap_slot: usize = x64_lower_ensure_import(state, "@win32:GetProcessHeap", "kernel32.dll", "GetProcessHeap")
    let alloc_slot: usize = x64_lower_ensure_import(state, "@win32:HeapAlloc", "kernel32.dll", "HeapAlloc")
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    out.push(MovRegImm32 { reg: Rax, imm: object_bytes })
    out.push(MovRspOffsetReg32 { offset: temp_size, src: Rax })
    out.push(CallImport { slot: heap_slot })
    out.push(MovRspOffsetReg32 { offset: temp_heap, src: Rax })
    # HeapAlloc(hHeap, HEAP_ZERO_MEMORY, dwBytes)
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_heap })
    out.push(MovRegImm32 { reg: Rdx, imm: 8 as u32 })
    out.push(MovRegRspOffset { dst: R8, offset: temp_size })
    out.push(CallImport { slot: alloc_slot })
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
    let temp_size: i32 = x64_lower_value_offset(value_count, local_count, base)
    let temp_heap: i32 = x64_lower_value_offset(value_count + 1, local_count, base)
    let temp_object: i32 = x64_lower_value_offset(value_count + 2, local_count, base)
    let result_offset: i32 = x64_lower_value_offset(instruction.result, local_count, base)
    let heap_slot: usize = x64_lower_ensure_import(state, "@win32:GetProcessHeap", "kernel32.dll", "GetProcessHeap")
    let alloc_slot: usize = x64_lower_ensure_import(state, "@win32:HeapAlloc", "kernel32.dll", "HeapAlloc")
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    out.push(MovRegImm32 { reg: Rax, imm: total_bytes })
    out.push(MovRspOffsetReg32 { offset: temp_size, src: Rax })
    out.push(CallImport { slot: heap_slot })
    out.push(MovRspOffsetReg32 { offset: temp_heap, src: Rax })
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_heap })
    out.push(MovRegImm32 { reg: Rdx, imm: 8 as u32 })
    out.push(MovRegRspOffset { dst: R8, offset: temp_size })
    out.push(CallImport { slot: alloc_slot })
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
    let temp_size: i32 = x64_lower_value_offset(value_count, local_count, base)
    let temp_heap: i32 = x64_lower_value_offset(value_count + 1, local_count, base)
    let temp_carrier: i32 = x64_lower_value_offset(value_count + 2, local_count, base)
    let temp_payload: i32 = x64_lower_value_offset(value_count + 3, local_count, base)
    let result_offset: i32 = x64_lower_value_offset(instruction.result, local_count, base)
    let heap_slot: usize = x64_lower_ensure_import(state, "@win32:GetProcessHeap", "kernel32.dll", "GetProcessHeap")
    let alloc_slot: usize = x64_lower_ensure_import(state, "@win32:HeapAlloc", "kernel32.dll", "HeapAlloc")
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    let has_payload: bool = field_names.length() > 0
    if has_payload {
        let payload_bytes: u32 = (field_names.length() * 8) as u32
        out.push(MovRegImm32 { reg: Rax, imm: payload_bytes })
        out.push(MovRspOffsetReg32 { offset: temp_size, src: Rax })
        out.push(CallImport { slot: heap_slot })
        out.push(MovRspOffsetReg32 { offset: temp_heap, src: Rax })
        out.push(MovRegRspOffset { dst: Rcx, offset: temp_heap })
        out.push(MovRegImm32 { reg: Rdx, imm: 8 as u32 })
        out.push(MovRegRspOffset { dst: R8, offset: temp_size })
        out.push(CallImport { slot: alloc_slot })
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
    out.push(MovRegImm32 { reg: Rax, imm: 16 as u32 })
    out.push(MovRspOffsetReg32 { offset: temp_size, src: Rax })
    out.push(CallImport { slot: heap_slot })
    out.push(MovRspOffsetReg32 { offset: temp_heap, src: Rax })
    out.push(MovRegRspOffset { dst: Rcx, offset: temp_heap })
    out.push(MovRegImm32 { reg: Rdx, imm: 8 as u32 })
    out.push(MovRegRspOffset { dst: R8, offset: temp_size })
    out.push(CallImport { slot: alloc_slot })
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

