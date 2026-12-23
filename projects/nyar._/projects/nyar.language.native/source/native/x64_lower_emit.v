namespace nyar.language.native.mir;

using nyar.language.native.mir;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie;

using std.collection.{ArrayList};
using std.types.{Result};
using std.data.text.valkyrie;
using std.data.binary.x64.{X64Encoder, EncodedModule, x64_encoder, X64Instruction};
using std.data.binary.x64.{Label, SubRsp, AddRsp, MovRegImm32, MovRegImm64, MovRegReg, XorReg, LeaRipRelative, LeaTextRelative};
using std.data.binary.x64.{X64Label, x64_set_label, LabelId};
using std.data.binary.x64.{MovRegRspOffset, MovRspOffsetReg32, MovRspOffsetImm32, AddRegReg, SubRegReg, ImulRegReg, IdivReg};
using std.data.binary.x64.{MovMemRegReg, MovRegMemReg, LeaRegMem};
using std.data.binary.x64.{MovzxRegMem8, MovzxRegMem16, MovzxRegMem32, MovMem8Reg, MovMem16Reg, MovMem32Reg};
using std.data.binary.x64.{AndRegReg, OrRegReg, XorReg64, NotReg};
using std.data.binary.x64.{ShiftLeftCl, ShiftRightArithmeticCl, ShiftRightLogicalCl, DivReg};
using std.data.binary.x64.{CmpRegReg, SetccRax, CmpRegImm32, NegReg, Je, Jne, Jmp, CallLabel, Ret};
using std.data.binary.x64.{SignExtend8, SignExtend16, SignExtend32, ZeroExtend8, ZeroExtend16, ZeroExtend32};
using std.data.binary.x64.{Reg64, Rax, Rcx, Rdx, R8, R9, Rdi, Rsi};
using std.data.binary.x64.{ConditionCode, Equal, NotEqual, Less, LessEqual, Greater, GreaterEqual};
using std.data.binary.x64.{Below, BelowEqual, Above, AboveEqual};
using std.data.binary.x64.{CallImport, X64TextPtrFixup};
using nyar.emitter.native.abi.{NativeAbi, native_abi_arg_register, native_abi_arg_stack_index, native_abi_stack_arg_base, native_abi_frame_base_offset, native_abi_frame_size};

# V 侧 MIR → x86-64 降低的首个可运行子集：
# 整数/布尔常量、局部变量槽、整数算术与比较、一元运算、内部调用、分支与返回。
# 所有 SSA 值与具名局部变量各占 8 字节栈槽；调用遵循目标 ABI 的寄存器参数约定。
# 未覆盖的 MIR 形状以明确错误闭合，不生成占位指令或伪造成功。


micro x64_lower_instruction(
    state: X64LowerState,
    instruction: MirInstruction,
    locals: [utf8],
    value_types: [utf8],
    base: u32,
    abi: NativeAbi,
    value_count: u32,
    result_root_slot: i32
) -> Result<[X64Instruction], utf8> {
    let local_count: usize = locals.length()
    let result_offset: i32 = x64_lower_value_offset(instruction.result, local_count, base)
    match instruction.kind {
        case ConstInt { value }:
            let parsed: i64 = match valkyrie_parse_i64_literal(value) {
                case Fine(number):
                    number
                case Fail(error):
                    return Fail(error)
            }
            let mut const_out: ArrayList<X64Instruction> = ArrayList::new(0)
            const_out.push(MovRegImm64 { reg: Rax, imm: parsed as u64 })
            x64_lower_push_normalize(const_out, x64_lower_normalize_of(instruction.ty))
            const_out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(const_out.to_array())
        case ConstBool { value }:
            let immediate: u64 = if value { 1 as u64 } else { 0 as u64 }
            return Fine([
                MovRegImm64 { reg: Rax, imm: immediate },
                MovRspOffsetReg32 { offset: result_offset, src: Rax }
            ])
        case ConstString { value }:
            return Fine(x64_lower_string_literal(
                state,
                value,
                result_offset,
                local_count,
                base,
                value_count,
                result_root_slot))
        case ConstChar { value }:
            let codepoint: u64 = match valkyrie_parse_char_literal(value) {
                case Fine(number):
                    number
                case Fail(error):
                    return Fail(error)
            }
            return Fine([
                MovRegImm64 { reg: Rax, imm: codepoint },
                MovRspOffsetReg32 { offset: result_offset, src: Rax }
            ])
        case ConstNull:
            return Fine([
                MovRegImm32 { reg: Rax, imm: 0 as u32 },
                MovRspOffsetReg32 { offset: result_offset, src: Rax }
            ])
        case ConstUnit:
            return Fine([
                MovRegImm32 { reg: Rax, imm: 0 as u32 },
                MovRspOffsetReg32 { offset: result_offset, src: Rax }
            ])
        case Unary { op, operand }:
            return x64_lower_unary(op, operand, instruction.result, local_count, base, instruction.ty)
        case Binary { op, left, right }:
            if valkyrie_is_concat_operator(op) {
                return x64_lower_concat(
                    state,
                    left,
                    right,
                    instruction.result,
                    local_count,
                    base,
                    value_count,
                    result_root_slot)
            }
            let operand_ty: utf8 = if (left as usize) < value_types.length() {
                value_types⁅left as usize⁆
            }
            else {
                instruction.ty
            }
            return x64_lower_binary(
                op,
                left,
                right,
                instruction.result,
                local_count,
                base,
                valkyrie_type_is_unsigned(operand_ty),
                instruction.ty)
        case LoadLocal { name, ty }:
            let offset: i32 = x64_lower_local_offset(name, locals, base)
            if offset < 0 {
                return Fail("MIR 局部变量未分配槽位：" ++ name)
            }
            return Fine([
                MovRegRspOffset { dst: Rax, offset: offset },
                MovRspOffsetReg32 { offset: result_offset, src: Rax }
            ])
        case StoreLocal { name, value, ty }:
            let offset: i32 = x64_lower_local_offset(name, locals, base)
            if offset < 0 {
                return Fail("MIR 局部变量未分配槽位：" ++ name)
            }
            let value_offset: i32 = x64_lower_value_offset(value, local_count, base)
            let mut store_out: ArrayList<X64Instruction> = ArrayList::new(0)
            store_out.push(MovRegRspOffset { dst: Rax, offset: value_offset })
            x64_lower_push_normalize(store_out, x64_lower_normalize_of(ty))
            store_out.push(MovRspOffsetReg32 { offset: offset, src: Rax })
            return Fine(store_out.to_array())
        case Call { declaration, arguments, provider }:
            # 目标函数按已绑定声明身份解析，不再从语言 IR 读取符号文本与返回类型。
            # 普通调用（NoProvider）必须解析到模块函数；机器算子按 provider 分派，
            # 不依赖声明解析（其脱离 provider 的归属留待 provider 出语言 IR 单元）。
            let callee_index: i32 = x64_lower_function_index_by_declaration(state.functions, declaration)
            match provider {
                case NoProvider:
                    if callee_index < 0 {
                        return Fail("MIR 已绑定普通调用未解析到目标函数")
                    }
                else:
                    ()
            }
            let callee_return_type: utf8 = if callee_index >= 0 {
                state.functions⁅callee_index as usize⁆.return_type
            }
            else {
                instruction.ty
            }
            return x64_lower_call(
                state,
                locals,
                declaration,
                provider,
                arguments,
                instruction.result,
                local_count,
                base,
                abi,
                callee_return_type,
                value_count,
                value_types)
        case FieldGet { object, field }:
            let object_ty: utf8 = if (object as usize) < value_types.length() {
                value_types⁅object as usize⁆
            }
            else {
                ""
            }
            let mut field_offset: i32 = x64_lower_struct_field_offset(state, object_ty, field)
            if field_offset < 0 {
                field_offset = x64_lower_tuple_field_offset(object_ty, field)
            }
            if field_offset < 0 && field == "length" && object_ty.starts_with("[") && object_ty.ends_with("]") {
                field_offset = 0
            }
            if field_offset < 0 {
                return Fail("MIR 字段访问缺少结构布局：" ++ object_ty ++ "." ++ field)
            }
            let object_offset: i32 = x64_lower_value_offset(object, local_count, base)
            return Fine([
                MovRegRspOffset { dst: Rax, offset: object_offset },
                MovRegMemReg { dst: Rax, base: Rax, offset: field_offset },
                MovRspOffsetReg32 { offset: result_offset, src: Rax }
            ])
        case FieldSet { object, field, value }:
            let object_ty: utf8 = if (object as usize) < value_types.length() {
                value_types⁅object as usize⁆
            }
            else {
                ""
            }
            let mut field_offset: i32 = x64_lower_struct_field_offset(state, object_ty, field)
            if field_offset < 0 {
                field_offset = x64_lower_tuple_field_offset(object_ty, field)
            }
            if field_offset < 0 {
                return Fail("MIR 字段写入缺少结构布局：" ++ object_ty ++ "." ++ field)
            }
            let object_offset: i32 = x64_lower_value_offset(object, local_count, base)
            let value_offset: i32 = x64_lower_value_offset(value, local_count, base)
            return Fine([
                MovRegRspOffset { dst: Rax, offset: object_offset },
                MovRegRspOffset { dst: Rcx, offset: value_offset },
                MovMemRegReg { base: Rax, offset: field_offset, src: Rcx },
                MovRspOffsetImm32 { offset: result_offset, value: 0 as u32 }
            ])
        case PointerLoad { pointer }:
            let pointer_ty: utf8 = if (pointer as usize) < value_types.length() {
                value_types⁅pointer as usize⁆
            }
            else {
                ""
            }
            let pointee: utf8 = valkyrie_pointer_pointee(pointer_ty)
            if pointee.length() == 0 {
                return Fail("MIR 指针解引用需要 ◇T/◆T 接收者：" ++ pointer_ty)
            }
            let width: ValkyriePointeeWidth = valkyrie_pointee_width(pointee)
            if pointee_width_is_unknown(width) {
                return Fail("MIR 指针解引用被指类型无已知访存宽度：" ++ pointee)
            }
            let pointer_offset: i32 = x64_lower_value_offset(pointer, local_count, base)
            let mut load_out: ArrayList<X64Instruction> = ArrayList::new(0)
            load_out.push(MovRegRspOffset { dst: Rax, offset: pointer_offset })
            if pointee_width_is_1(width) {
                load_out.push(MovzxRegMem8 { dst: Rax, base: Rax, offset: 0 })
            }
            else if pointee_width_is_2(width) {
                load_out.push(MovzxRegMem16 { dst: Rax, base: Rax, offset: 0 })
            }
            else if pointee_width_is_4(width) {
                load_out.push(MovzxRegMem32 { dst: Rax, base: Rax, offset: 0 })
            }
            else {
                load_out.push(MovRegMemReg { dst: Rax, base: Rax, offset: 0 })
            }
            if valkyrie_pointee_signed(pointee) {
                if pointee_width_is_1(width) {
                    load_out.push(SignExtend8)
                }
                else if pointee_width_is_2(width) {
                    load_out.push(SignExtend16)
                }
                else if pointee_width_is_4(width) {
                    load_out.push(SignExtend32)
                }
            }
            load_out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(load_out.to_array())
        case PointerStore { pointer, value }:
            let pointer_ty: utf8 = if (pointer as usize) < value_types.length() {
                value_types⁅pointer as usize⁆
            }
            else {
                ""
            }
            if !pointer_ty.starts_with("◆") {
                return Fail("MIR 指针写入需要可变指针 ◆T 接收者：" ++ pointer_ty)
            }
            let pointee: utf8 = valkyrie_pointer_pointee(pointer_ty)
            let width: ValkyriePointeeWidth = valkyrie_pointee_width(pointee)
            if pointee_width_is_unknown(width) {
                return Fail("MIR 指针写入被指类型无已知访存宽度：" ++ pointee)
            }
            let pointer_offset: i32 = x64_lower_value_offset(pointer, local_count, base)
            let value_offset: i32 = x64_lower_value_offset(value, local_count, base)
            let mut store_out: ArrayList<X64Instruction> = ArrayList::new(0)
            store_out.push(MovRegRspOffset { dst: Rax, offset: pointer_offset })
            store_out.push(MovRegRspOffset { dst: Rcx, offset: value_offset })
            if pointee_width_is_1(width) {
                store_out.push(MovMem8Reg { base: Rax, offset: 0, src: Rcx })
            }
            else if pointee_width_is_2(width) {
                store_out.push(MovMem16Reg { base: Rax, offset: 0, src: Rcx })
            }
            else if pointee_width_is_4(width) {
                store_out.push(MovMem32Reg { base: Rax, offset: 0, src: Rcx })
            }
            else {
                store_out.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
            }
            store_out.push(MovRspOffsetImm32 { offset: result_offset, value: 0 as u32 })
            return Fine(store_out.to_array())
        case StructNew { type_name, field_names, field_values }:
            return x64_lower_struct_new(
                state,
                instruction,
                type_name,
                field_names,
                field_values,
                local_count,
                base,
                value_count)
        case ArrayLiteral { elements }:
            return x64_lower_array_literal(
                state,
                instruction,
                elements,
                local_count,
                base,
                value_count)
        case TupleLiteral { elements }:
            return x64_lower_array_literal(
                state,
                instruction,
                elements,
                local_count,
                base,
                value_count)
        case ArrayGet { object, index, cardinal }:
            let object_offset: i32 = x64_lower_value_offset(object, local_count, base)
            let index_offset: i32 = x64_lower_value_offset(index, local_count, base)
            return Fine([
                MovRegRspOffset { dst: Rax, offset: object_offset },
                MovRegImm32 { reg: Rcx, imm: 3 as u32 },
                MovRegRspOffset { dst: Rdx, offset: index_offset },
                ShiftLeftCl { dst: Rdx },
                AddRegReg { dst: Rax, src: Rdx },
                MovRegMemReg { dst: Rax, base: Rax, offset: 16 },
                MovRspOffsetReg32 { offset: result_offset, src: Rax }
            ])
        case ArraySet { object, index, value, cardinal }:
            let object_offset: i32 = x64_lower_value_offset(object, local_count, base)
            let index_offset: i32 = x64_lower_value_offset(index, local_count, base)
            let value_offset: i32 = x64_lower_value_offset(value, local_count, base)
            return Fine([
                MovRegRspOffset { dst: Rax, offset: object_offset },
                MovRegImm32 { reg: Rcx, imm: 3 as u32 },
                MovRegRspOffset { dst: Rdx, offset: index_offset },
                ShiftLeftCl { dst: Rdx },
                AddRegReg { dst: Rax, src: Rdx },
                MovRegRspOffset { dst: Rcx, offset: value_offset },
                MovMemRegReg { base: Rax, offset: 16, src: Rcx },
                MovRspOffsetImm32 { offset: result_offset, value: 0 as u32 }
            ])
        case EnumVariant { type_name, variant }:
            let empty_fields: [utf8] = []
            let empty_values: [u32] = []
            return x64_lower_variant_construct(
                state,
                instruction,
                type_name,
                variant,
                empty_fields,
                empty_values,
                local_count,
                base,
                value_count)
        case VariantConstruct { type_name, variant, field_names, field_values }:
            return x64_lower_variant_construct(
                state,
                instruction,
                type_name,
                variant,
                field_names,
                field_values,
                local_count,
                base,
                value_count)
        case VariantTest { value, type_name, variant }:
            let tag: i32 = x64_lower_variant_tag(state, type_name, variant)
            if tag < 0 {
                return Fail("MIR 变体测试声明缺失：" ++ type_name ++ "." ++ variant)
            }
            let value_offset: i32 = x64_lower_value_offset(value, local_count, base)
            return Fine([
                MovRegRspOffset { dst: Rax, offset: value_offset },
                MovRegMemReg { dst: Rax, base: Rax, offset: 0 },
                CmpRegImm32 { reg: Rax, imm: tag as u32 },
                SetccRax { cc: Equal },
                MovRspOffsetReg32 { offset: result_offset, src: Rax }
            ])
        case VariantField { value, type_name, variant, field }:
            let field_offset: i32 = x64_lower_variant_field_offset(state, type_name, variant, field)
            if field_offset < 0 {
                return Fail("MIR 变体字段声明缺失：" ++ type_name ++ "." ++ variant ++ "." ++ field)
            }
            let value_offset: i32 = x64_lower_value_offset(value, local_count, base)
            return Fine([
                MovRegRspOffset { dst: Rax, offset: value_offset },
                MovRegMemReg { dst: Rax, base: Rax, offset: 8 },
                MovRegMemReg { dst: Rax, base: Rax, offset: field_offset },
                MovRspOffsetReg32 { offset: result_offset, src: Rax }
            ])
        case Cast { value, ty }:
            let pointer_target: bool = ty.starts_with("◇") || ty.starts_with("◆") || ty == "any"
            if !pointer_target && ty != "i8" && ty != "i16" && ty != "i32" && ty != "i64"
                && ty != "u8" && ty != "u16" && ty != "u32" && ty != "u64"
                && ty != "isize" && ty != "usize" && ty != "bool" && ty != "char" {
                return Fail("MIR 降低暂不支持该转换目标：" ++ ty)
            }
            let value_offset: i32 = x64_lower_value_offset(value, local_count, base)
            let source_ty: utf8 = if (value as usize) < value_types.length() {
                value_types⁅value as usize⁆
            }
            else {
                "i64"
            }
            let mut cast_instructions: ArrayList<X64Instruction> = ArrayList::new(0)
            cast_instructions.push(MovRegRspOffset { dst: Rax, offset: value_offset })
            x64_lower_push_normalize(cast_instructions, x64_lower_normalize_of(source_ty))
            x64_lower_push_normalize(cast_instructions, x64_lower_normalize_of(ty))
            cast_instructions.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(cast_instructions.to_array())
        else:
            match instruction.kind {
                case Closure { declaration }:
                    let closure_target: X64FunctionLookup = x64_lower_declared_function_id(state, declaration)
                    if !closure_target.found {
                        return Fail("闭包目标缺少函数身份")
                    }
                    return Fine([
                        LeaTextRelative { dst: Rax, label: x64_lower_function_label(state, closure_target.function) },
                        MovRspOffsetReg32 { offset: result_offset, src: Rax }
                    ])
                case ConstFloat { value }:
                    return Fail("MIR 降低暂不支持浮点常量：" ++ value)
                case Nop:
                    return Fine([MovRspOffsetImm32 { offset: result_offset, value: 0 as u32 }])
                else:
                    return Fail("MIR 降低暂不支持该指令")
            }
    }
}

micro x64_lower_terminator(
    state: X64LowerState,
    terminator: MirTerminator,
    function: FunctionId,
    current_block: u32,
    local_count: usize,
    base: u32,
    frame_size: u32,
    return_type: utf8
) -> Result<[X64Instruction], utf8> {
    match terminator {
        case Return { value }:
            let value_offset: i32 = x64_lower_value_offset(value, local_count, base)
            let mut return_out: ArrayList<X64Instruction> = ArrayList::new(0)
            # 先退出根帧（调用破坏易失寄存器），再从栈槽恢复返回值到 Rax。
            x64_lower_gc_leave_frame(state, return_out)
            return_out.push(MovRegRspOffset { dst: Rax, offset: value_offset })
            x64_lower_push_normalize(return_out, x64_lower_normalize_of(return_type))
            return_out.push(AddRsp { imm: frame_size })
            return_out.push(Ret)
            return Fine(return_out.to_array())
        case ReturnVoid:
            let mut void_out: ArrayList<X64Instruction> = ArrayList::new(0)
            x64_lower_gc_leave_frame(state, void_out)
            void_out.push(AddRsp { imm: frame_size })
            void_out.push(Ret)
            return Fine(void_out.to_array())
        case Jump { target }:
            return Fine([
                Jmp { label: x64_lower_block_label(state, function, block_id(target)) }
            ])
        case CondBranch { condition, then_target, else_target }:
            let condition_offset: i32 = x64_lower_value_offset(condition, local_count, base)
            return Fine([
                MovRegRspOffset { dst: Rax, offset: condition_offset },
                CmpRegImm32 { reg: Rax, imm: 0 as u32 },
                Jne { label: x64_lower_block_label(state, function, block_id(then_target)) },
                Jmp { label: x64_lower_block_label(state, function, block_id(else_target)) }
            ])
        case Unreachable:
            return Fine([
                Jmp { label: x64_lower_block_label(state, function, block_id(current_block)) }
            ])
        else:
            return Fail("MIR 降低暂不支持该终止符")
    }
}

micro x64_lower_max_call_args(function: MirFunction) -> usize {
    # 至少 6 个参数槽：托管堆 allocate 需要 6 个参数（4 寄存器 + 2 栈参数），
    # 预留 shadow space 之后的栈参数区，避免覆盖局部槽。
    let mut max_args: usize = 6
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            match block.instructions⁅instruction_index⁆.kind {
                case Call { declaration, arguments, provider }:
                    if arguments.length() > max_args {
                        max_args = arguments.length()
                    }
                else:
                    ()
            }
            instruction_index = instruction_index + 1
        }
        block_index = block_index + 1
    }
    return max_args
}

micro x64_lower_function(
    state: X64LowerState,
    function: MirFunction,
    abi: NativeAbi
) -> Result<bool, utf8> {
    let locals: [utf8] = valkyrie_collect_mir_locals(function)
    let value_types: [utf8] = valkyrie_collect_mir_value_types(function)
    let local_types: [utf8] = valkyrie_collect_mir_local_types(function, locals)
    let local_count: usize = locals.length()
    let max_call_args: usize = x64_lower_max_call_args(function)
    let base: u32 = native_abi_frame_base_offset(abi, max_call_args)
    let slot_count: usize = local_count + function.value_count as usize + 16
    let frame_size: u32 = native_abi_frame_size(base, slot_count)
    let root_offsets: [i32] = x64_lower_collect_root_offsets(local_types, value_types, local_count, base)

    let target_function: X64FunctionLookup = x64_lower_declared_function_id(state, function.declaration)
    if !target_function.found {
        return Fail("MIR 函数缺少目标身份：" ++ function.symbol)
    }
    state.current_function = target_function.function
    state.encoder.push(Label { id: x64_lower_function_label(state, target_function.function) })
    if frame_size > 0 {
        state.encoder.push(SubRsp { imm: frame_size })
    }
    let mut param_index: usize = 0
    while param_index < function.params.length() {
        let param: MirParam = function.params⁅param_index⁆
        let offset: i32 = x64_lower_local_offset(param.name, locals, base)
        if offset < 0 {
            return Fail("参数未分配槽位：" ++ param.name)
        }
        let stack_index: i32 = native_abi_arg_stack_index(abi, param_index)
        if stack_index < 0 {
            state.encoder.push(MovRspOffsetReg32 {
                offset: offset,
                src: native_abi_arg_register(abi, param_index)
            })
        } else {
            # 入栈参数位于返回地址与 shadow space 之上（调用者栈帧）。
            let incoming_offset: i32 = frame_size as i32 + 8
                + native_abi_stack_arg_base(abi)
                + stack_index * 8
            state.encoder.push(MovRegRspOffset { dst: Rax, offset: incoming_offset })
            state.encoder.push(MovRspOffsetReg32 { offset: offset, src: Rax })
        }
        let normalize: IntegerNormalize = x64_lower_normalize_of(param.ty)
        if x64_lower_needs_normalize(normalize) {
            state.encoder.push(MovRegRspOffset { dst: Rax, offset: offset })
            x64_lower_encoder_push_normalize(state, normalize)
            state.encoder.push(MovRspOffsetReg32 { offset: offset, src: Rax })
        }
        param_index = param_index + 1
    }

    # 参数全部落入栈槽后进入根帧，避免调用破坏参数寄存器。
    let mut prologue: ArrayList<X64Instruction> = ArrayList::new(0)
    x64_lower_gc_enter_frame(state, root_offsets.length(), prologue)
    let mut prologue_index: usize = 0
    while prologue_index < prologue.length() {
        state.encoder.push(prologue⁅prologue_index⁆)
        prologue_index = prologue_index + 1
    }
    let mut param_publish_index: usize = 0
    while param_publish_index < function.params.length() {
        let param: MirParam = function.params⁅param_publish_index⁆
        let offset: i32 = x64_lower_local_offset(param.name, locals, base)
        if offset >= 0 && valkyrie_type_may_track(param.ty) {
            let slot: i32 = x64_lower_root_slot_index(root_offsets, offset)
            if slot >= 0 {
                let mut publish_out: ArrayList<X64Instruction> = ArrayList::new(0)
                x64_lower_gc_publish_root(state, slot as usize, offset, publish_out)
                let mut publish_index: usize = 0
                while publish_index < publish_out.length() {
                    state.encoder.push(publish_out⁅publish_index⁆)
                    publish_index = publish_index + 1
                }
            }
        }
        param_publish_index = param_publish_index + 1
    }

    if function.blocks⁅0⁆.id != function.entry_block {
        state.encoder.push(Jmp { label: x64_lower_block_label(state, target_function.function, block_id(function.entry_block)) })
    }

    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        state.encoder.push(Label { id: x64_lower_block_label(state, target_function.function, block_id(block.id)) })
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            let instruction: MirInstruction = block.instructions⁅instruction_index⁆
            let result_offset_for_root: i32 = x64_lower_value_offset(instruction.result, local_count, base)
            let result_root_slot: i32 = if valkyrie_type_may_track(instruction.ty) {
                x64_lower_root_slot_index(root_offsets, result_offset_for_root)
            }
            else {
                -1
            }
            let lowered: [X64Instruction] = match x64_lower_instruction(
                state,
                instruction,
                locals,
                value_types,
                base,
                abi,
                function.value_count,
                result_root_slot) {
                case Fine(items):
                    items
                case Fail(error):
                    return Fail(error)
            }
            let mut item_index: usize = 0
            while item_index < lowered.length() {
                state.encoder.push(lowered⁅item_index⁆)
                item_index = item_index + 1
            }
            # 引用类型结果写入栈槽后发布根，保证后续回收不会丢失对象。
            let result_offset: i32 = x64_lower_value_offset(instruction.result, local_count, base)
            if valkyrie_type_may_track(instruction.ty) {
                let slot: i32 = x64_lower_root_slot_index(root_offsets, result_offset)
                if slot >= 0 {
                    let mut publish_out: ArrayList<X64Instruction> = ArrayList::new(0)
                    x64_lower_gc_publish_root(state, slot as usize, result_offset, publish_out)
                    let mut publish_index: usize = 0
                    while publish_index < publish_out.length() {
                        state.encoder.push(publish_out⁅publish_index⁆)
                        publish_index = publish_index + 1
                    }
                }
            }
            match instruction.kind {
                case StoreLocal { name, value, ty }:
                    let local_offset: i32 = x64_lower_local_offset(name, locals, base)
                    if local_offset >= 0 && valkyrie_type_may_track(ty) {
                        let local_slot: i32 = x64_lower_root_slot_index(root_offsets, local_offset)
                        if local_slot >= 0 {
                            let mut publish_out: ArrayList<X64Instruction> = ArrayList::new(0)
                            x64_lower_gc_publish_root(state, local_slot as usize, local_offset, publish_out)
                            let mut publish_index: usize = 0
                            while publish_index < publish_out.length() {
                                state.encoder.push(publish_out⁅publish_index⁆)
                                publish_index = publish_index + 1
                            }
                        }
                    }
                else:
                    ()
            }
            instruction_index = instruction_index + 1
        }
        let terminator_instructions: [X64Instruction] = match x64_lower_terminator(
            state,
            block.terminator,
            target_function.function,
            block.id,
            local_count,
            base,
            frame_size,
            function.return_type) {
            case Fine(items):
                items
            case Fail(error):
                return Fail(error)
        }
        let mut terminator_index: usize = 0
        while terminator_index < terminator_instructions.length() {
            state.encoder.push(terminator_instructions⁅terminator_index⁆)
            terminator_index = terminator_index + 1
        }
        block_index = block_index + 1
    }
    return Fine(true)
}


# 按已绑定声明身份在函数表中定位目标函数：以 `declaration` 结构相等取代按符号文本匹配。
micro x64_lower_function_index_by_declaration(functions: [MirFunction], declaration: i32) -> i32 {
    if declaration < 0 {
        return -1
    }
    let mut index: usize = 0
    while index < functions.length() {
        if functions⁅index⁆.declaration == declaration {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro x64_lower_module_has_exports(module: MirModule) -> bool {
    let mut index: usize = 0
    while index < module.functions.length() {
        if module.functions⁅index⁆.is_exported {
            return true
        }
        index = index + 1
    }
    return false
}

micro x64_lower_reachable_has(reachable: [i32], function_index: i32) -> bool {
    let mut index: usize = 0
    while index < reachable.length() {
        if reachable⁅index⁆ == function_index {
            return true
        }
        index = index + 1
    }
    return false
}

micro x64_lower_reachable_push(reachable: [i32], function_index: i32) -> [i32] {
    let mut next: ArrayList<i32> = ArrayList::new(reachable.length() + 1)
    let mut index: usize = 0
    while index < reachable.length() {
        next.push(reachable⁅index⁆)
        index = index + 1
    }
    next.push(function_index)
    return next.to_array()
}

# 从所有导出函数出发收集可达函数下标集合（module.functions 下标），
# 去重与裁剪按下标比较，不再保存或按符号文本查找。
micro x64_lower_module_reachable(module: MirModule) -> [i32] {
    let mut reachable: [i32] = []
    let mut index: usize = 0
    while index < module.functions.length() {
        let function: MirFunction = module.functions⁅index⁆
        if function.is_exported && !x64_lower_reachable_has(reachable, index as i32) {
            reachable = x64_lower_reachable_push(reachable, index as i32)
        }
        index = index + 1
    }
    let mut cursor: usize = 0
    while cursor < reachable.length() {
        let function_index: i32 = reachable⁅cursor⁆
        if function_index >= 0 && (function_index as usize) < module.functions.length() {
            let function: MirFunction = module.functions⁅function_index as usize⁆
            let mut block_index: usize = 0
            while block_index < function.blocks.length() {
                let block: MirBlock = function.blocks⁅block_index⁆
                let mut instruction_index: usize = 0
                while instruction_index < block.instructions.length() {
                    match block.instructions⁅instruction_index⁆.kind {
                        case Call { declaration, arguments, provider }:
                            # 机器算子由结构化操作编码，不是同名函数引用；可达图不按文本引入函数。
                            match provider {
                                case NoProvider:
                                    let callee_index: i32 = x64_lower_function_index_by_declaration(module.functions, declaration)
                                    if callee_index >= 0 && !x64_lower_reachable_has(reachable, callee_index) {
                                        reachable = x64_lower_reachable_push(reachable, callee_index)
                                    }
                                else:
                                    ()
                            }
                        case Closure { declaration }:
                            let closure_index: i32 = x64_lower_function_index_by_declaration(module.functions, declaration)
                            if closure_index >= 0 && !x64_lower_reachable_has(reachable, closure_index) {
                                reachable = x64_lower_reachable_push(reachable, closure_index)
                            }
                        else:
                            ()
                    }
                    instruction_index = instruction_index + 1
                }
                block_index = block_index + 1
            }
        }
        cursor = cursor + 1
    }
    return reachable
}

# 把 MIR 模块的函数降低到已有状态中，供后续追加宿主包装代码。
# 存在导出函数时只降低从导出可达的函数并只登记实际引用的外部导入；
# 没有导出函数时保持整模块降低（兼容直接调用降低器的测试与诊断路径）。
micro mir_lower_module_into(state: X64LowerState, module: MirModule, abi: NativeAbi) -> Result<bool, utf8> {
    state.types = module.types
    state.functions = module.functions
    x64_lower_index_types(state)
    x64_lower_register_module_functions(state, module.functions)
    let pruned: bool = x64_lower_module_has_exports(module)
    let reachable: [i32] = if pruned {
        x64_lower_module_reachable(module)
    }
    else {
        []
    }
    let mut extern_index: usize = 0
    while extern_index < module.functions.length() {
        let candidate: MirFunction = module.functions⁅extern_index⁆
        if candidate.blocks.length() == 0 && mir_function_is_external(candidate) {
            if !pruned || x64_lower_reachable_has(reachable, extern_index as i32) {
                x64_lower_register_external(state, candidate)
            }
        }
        extern_index = extern_index + 1
    }
    let mut function_index: usize = 0
    let mut defined_declarations: ArrayList<i32> = ArrayList::new(module.functions.length())
    while function_index < module.functions.length() {
        let function: MirFunction = module.functions⁅function_index⁆
        if function.blocks.length() == 0 {
            function_index = function_index + 1
            continue
        }
        if pruned && !x64_lower_reachable_has(reachable, function_index as i32) {
            function_index = function_index + 1
            continue
        }
        # 同一布局内重复定义必须结构化失败，禁止标签静默覆盖产生错误制品。
        if defined_declarations.contains(function.declaration) {
            return Fail("重复的函数定义声明")
        }
        defined_declarations.push(function.declaration)
        match x64_lower_function(state, function, abi) {
            case Fine(unit_value):
                ()
            case Fail(error):
                return Fail(error)
        }
        function_index = function_index + 1
    }
    return Fine(true)
}

micro x64_lower_finish(mut state: X64LowerState) -> Result<ValkyrieX64LoweredModule, utf8> {
    x64_lower_gc_emit_runtime(state)
    let encoded: EncodedModule = match state.encoder.finish() {
        case Fine(module):
            module
        case Fail(error):
            return Fail(error)
    }
    return Fine(ValkyrieX64LoweredModule {
        encoded: encoded,
        rdata: state.rdata.to_array(),
        data: state.data.to_array(),
        rdata_labels: state.rdata_labels.to_array(),
        data_labels: state.data_labels.to_array(),
        imports: state.imports.requests(),
        text_ptr_fixups: state.text_ptr_fixups.to_array()
    })
}

# 降低整个 MIR 模块为 `.text` 编码结果与 `.rdata` 字符串描述符；函数身份由声明绑定记录给出。
micro mir_lower_module_x64_full(module: MirModule, abi: NativeAbi) -> Result<ValkyrieX64LoweredModule, utf8> {
    let state: X64LowerState = x64_lower_state()
    match mir_lower_module_into(state, module, abi) {
        case Fine(ok):
            return x64_lower_finish(state)
        case Fail(error):
            return Fail(error)
    }
}

# 兼容入口：仅返回编码结果（不含 `.rdata`）。
micro mir_lower_module_x64(module: MirModule, abi: NativeAbi) -> Result<EncodedModule, utf8> {
    match mir_lower_module_x64_full(module, abi) {
        case Fine(lowered):
            return Fine(lowered.encoded)
        case Fail(error):
            return Fail(error)
    }
}
