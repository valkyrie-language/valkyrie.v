namespace nyar.emitter.native.x64;

using nyar.emitter.native.x64;
using nyar.emitter.native.x64.program;
using nyar.emitter.native.x64.abi.{X64Abi, X64CallLayout, X64ParamPlacement, Register, Stack, x64_abi_call_layout, x64_abi_layout_for_count};
using nyar.emitter.native.x64.frame.{X64FramePlan, x64_plan_frame, x64_frame_local_offset, x64_frame_parameter_offset, x64_frame_call_stack_offset};
using std.collection.{ArrayList, HashMap};
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.data.binary.x64.{
    SubRsp, AddRsp, CallReg, Ret, Ud2, LeaRipRelative, LeaRspOffset,
    MovRegImm64, MovRegImm32, MovRegReg, MovRegRspOffset, MovRspOffsetReg32,
    MovRegMemReg, MovMemRegReg,
    MovzxRegMem8, MovzxRegMem16, MovzxRegMem32, MovMem8Reg, MovMem16Reg, MovMem32Reg,
    XorReg, CmpRegReg, CmpRegImm32, Setcc, MovzxRegReg8, AddRegReg, SubRegReg, ImulRegReg,
    AndRegReg, OrRegReg, XorReg64, ShiftLeftCl, ShiftRightArithmeticCl, ShiftRightLogicalCl,
    NotReg, NegReg, Cqo, Cdq, IdivReg, IdivReg32, DivReg,
    SignExtend8, SignExtend16, SignExtend32, ZeroExtend8, ZeroExtend16, ZeroExtend32,
    ConditionCode, Equal, NotEqual, Less, LessEqual, Greater, GreaterEqual,
    Below, BelowEqual, Above, AboveEqual, Rax, Rcx, Rdx, R8, R9
};
using std.data.binary.{LabelId, data_label_id};

# x64 机器表示 → x86-64 指令选择与帧计划。
# 本模块只认识 x64 程序表示、x64 ABI 和 x64 指令编码器，不依赖任何语言前端类型。

structure NativeX64DataLabel {
    label: LabelId
    writable: bool
}

class NativeX64Codegen {
    next_label: u32
    function_labels: HashMap<u64, LabelId>
    block_labels: HashMap<u64, LabelId>
    data_labels: HashMap<u64, NativeX64DataLabel>
}

micro native_x64_codegen() -> NativeX64Codegen {
    return NativeX64Codegen {
        next_label: 0 as u32,
        function_labels: HashMap::new(0),
        block_labels: HashMap::new(0),
        data_labels: HashMap::new(0)
    }
}

micro native_x64_new_label(mut codegen: NativeX64Codegen) -> LabelId {
    let result: LabelId = data_label_id(codegen.next_label)
    codegen.next_label = codegen.next_label + 1 as u32
    return result
}

micro native_x64_function_label(mut codegen: NativeX64Codegen, function: X64FunctionId) -> LabelId {
    let key: u64 = function.value as u64
    match codegen.function_labels.get(key) {
        case Some(existing): return existing
        case None: ()
    }
    let label: LabelId = native_x64_new_label(codegen)
    let previous: Option<LabelId> = codegen.function_labels.insert(key, label)
    return label
}

micro native_x64_block_label(mut codegen: NativeX64Codegen, function: X64FunctionId, basic_block: X64BlockId) -> LabelId {
    let key: u64 = ((function.value as u64) << 32) | (basic_block.value as u64)
    match codegen.block_labels.get(key) {
        case Some(existing): return existing
        case None: ()
    }
    let label: LabelId = native_x64_new_label(codegen)
    let previous: Option<LabelId> = codegen.block_labels.insert(key, label)
    return label
}

micro native_x64_add_value_slot(mut slots: HashMap<u64, u32>, value: X64ValueId) -> unit {
    let key: u64 = value.value as u64
    if slots.contains_key(key) { return }
    let previous: Option<u32> = slots.insert(key, slots.length() as u32)
}

micro native_x64_function_slots(function: X64Function) -> HashMap<u64, u32> {
    let mut slots: HashMap<u64, u32> = HashMap::new(0)
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let basic_block: X64Block = function.blocks⁅block_index⁆
        let mut instruction_index: usize = 0
        while instruction_index < basic_block.instructions.length() {
            match basic_block.instructions⁅instruction_index⁆ {
                case Parameter { index, scalar, result }:
                    native_x64_add_value_slot(slots, result)
                case IntegerConstant { value, result }:
                    native_x64_add_value_slot(slots, result)
                case IntegerUnary { operation, scalar, operand, result }:
                    native_x64_add_value_slot(slots, operand)
                    native_x64_add_value_slot(slots, result)
                case IntegerBinary { operation, scalar, lhs, rhs, overflow, result }:
                    native_x64_add_value_slot(slots, lhs)
                    native_x64_add_value_slot(slots, rhs)
                    native_x64_add_value_slot(slots, result)
                case Compare { operation, scalar, lhs, rhs, result }:
                    native_x64_add_value_slot(slots, lhs)
                    native_x64_add_value_slot(slots, rhs)
                    native_x64_add_value_slot(slots, result)
                case Call { callee, arguments, result }:
                    let mut argument_index: usize = 0
                    while argument_index < arguments.length() {
                        native_x64_add_value_slot(slots, arguments⁅argument_index⁆)
                        argument_index = argument_index + 1
                    }
                    if result.is_some() { native_x64_add_value_slot(slots, result.unwrap()) }
                case CallIndirect { address, arguments, result }:
                    native_x64_add_value_slot(slots, address)
                    let mut argument_index: usize = 0
                    while argument_index < arguments.length() {
                        native_x64_add_value_slot(slots, arguments⁅argument_index⁆)
                        argument_index = argument_index + 1
                    }
                    if result.is_some() { native_x64_add_value_slot(slots, result.unwrap()) }
                case CallImport { import_id, arguments, result }:
                    let mut argument_index: usize = 0
                    while argument_index < arguments.length() {
                        native_x64_add_value_slot(slots, arguments⁅argument_index⁆)
                        argument_index = argument_index + 1
                    }
                    native_x64_add_value_slot(slots, result)
                case FunctionAddress { callee, result }:
                    native_x64_add_value_slot(slots, result)
                case StackArea { slot_count, result }:
                    native_x64_add_value_slot(slots, result)
                case DataAddress { data, offset, result }:
                    native_x64_add_value_slot(slots, result)
                case IntegerCast { value, from, to, kind, result }:
                    native_x64_add_value_slot(slots, value)
                    native_x64_add_value_slot(slots, result)
                case Load { base, offset, width, result }:
                    native_x64_add_value_slot(slots, base)
                    native_x64_add_value_slot(slots, result)
                case Store { base, offset, width, value }:
                    native_x64_add_value_slot(slots, base)
                    native_x64_add_value_slot(slots, value)
            }
            instruction_index = instruction_index + 1
        }
        match basic_block.terminator {
            case BranchIfZero { condition, then_block, else_block }:
                native_x64_add_value_slot(slots, condition)
            case ReturnValue { value }:
                native_x64_add_value_slot(slots, value)
            else:
                ()
        }
        block_index = block_index + 1
    }
    return slots
}

micro native_x64_max_call_args(function: X64Function) -> usize {
    let mut max_args: usize = 0
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let basic_block: X64Block = function.blocks⁅block_index⁆
        let mut instruction_index: usize = 0
        while instruction_index < basic_block.instructions.length() {
            match basic_block.instructions⁅instruction_index⁆ {
                case Call { callee, arguments, result }:
                    if arguments.length() > max_args {
                        max_args = arguments.length()
                    }
                case CallIndirect { address, arguments, result }:
                    if arguments.length() > max_args { max_args = arguments.length() }
                case CallImport { import_id, arguments, result }:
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

micro native_x64_value_offset(slots: HashMap<u64, u32>, value: X64ValueId, plan: X64FramePlan, missing: utf8) -> Result<i32, utf8> {
    match slots.get(value.value as u64) {
        case Some(slot):
            return Fine(x64_frame_local_offset(plan, slot))
        case None:
            return Fail(missing)
    }
}

micro native_x64_condition(operation: NativeCompareOperation) -> ConditionCode {
    match operation {
        case Equal:
            return Equal
        case NotEqual:
            return NotEqual
        case LessSigned:
            return Less
        case LessEqualSigned:
            return LessEqual
        case GreaterSigned:
            return Greater
        case GreaterEqualSigned:
            return GreaterEqual
        case LessUnsigned:
            return Below
        case LessEqualUnsigned:
            return BelowEqual
        case GreaterUnsigned:
            return Above
        case GreaterEqualUnsigned:
            return AboveEqual
    }
}

micro native_x64_import_request(imports: [X64ImportRequest], import_id: X64ImportId) -> Result<X64ImportRequest, utf8> {
    let mut index: usize = 0
    while index < imports.length() {
        if imports⁅index⁆.id.value == import_id.value {
            return Fine(imports⁅index⁆)
        }
        index = index + 1
    }
    return Fail("x64 外部调用缺少导入声明：{import_id.value}")
}

private micro native_x64_place_arguments(
    mut builder: NativeX64ModuleEmitter,
    slots: HashMap<u64, u32>,
    plan: X64FramePlan,
    abi: X64Abi,
    arguments: [X64ValueId]
) -> Result<bool, utf8> {
    let call_layout: X64CallLayout = x64_abi_layout_for_count(abi, arguments.length())
    let mut argument_index: usize = 0
    while argument_index < arguments.length() {
        let argument_offset: i32 = match native_x64_value_offset(slots, arguments⁅argument_index⁆, plan, "x64 值缺少栈槽") {
            case Fine(displacement): displacement
            case Fail(error): return Fail(error)
        }
        let placement: X64ParamPlacement = call_layout.placements⁅argument_index⁆
        match placement {
            case Register { reg }:
                builder.push(MovRegRspOffset { dst: reg, offset: argument_offset })
            case Stack { entry_rsp_offset }:
                let stack_offset: i32 = match x64_frame_call_stack_offset(placement) {
                    case Fine(displacement): displacement
                    case Fail(error): return Fail(error)
                }
                builder.push(MovRegRspOffset { dst: Rax, offset: argument_offset })
                builder.push(MovRspOffsetReg32 { offset: stack_offset, src: Rax })
        }
        argument_index = argument_index + 1
    }
    return Fine(true)
}

private micro native_x64_save_call_result(mut builder: NativeX64ModuleEmitter, slots: HashMap<u64, u32>, plan: X64FramePlan, result: Option<X64ValueId>) -> Result<bool, utf8> {
    match result {
        case Some(value):
            match native_x64_value_offset(slots, value, plan, "missing result slot") {
                case Fine(offset): builder.push(MovRspOffsetReg32 { offset: offset, src: Rax })
                case Fail(error): return Fail(error)
            }
        case None: ()
    }
    return Fine(true)
}

micro native_x64_emit_instruction(
    mut codegen: NativeX64Codegen,
    mut builder: NativeX64ModuleEmitter,
    slots: HashMap<u64, u32>,
    imports: [X64ImportRequest],
    plan: X64FramePlan,
    abi: X64Abi,
    signature: X64Signature,
    instruction: X64Operation,
    area_slot: u32
) -> Result<bool, utf8> {
    match instruction {
        case Parameter { index, scalar, result }:
            let result_offset: i32 = match native_x64_value_offset(slots, result, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            let layout: X64CallLayout = x64_abi_call_layout(abi, signature)
            if index as usize >= layout.placements.length() {
                return Fail("x64 参数索引超出函数签名")
            }
            let placement: X64ParamPlacement = layout.placements⁅index as usize⁆
            match placement {
                case Register { reg }:
                    builder.push(MovRspOffsetReg32 { offset: result_offset, src: reg })
                case Stack { entry_rsp_offset }:
                    let incoming: i32 = match x64_frame_parameter_offset(plan, placement) {
                        case Fine(displacement): displacement
                        case Fail(error): return Fail(error)
                    }
                    builder.push(MovRegRspOffset { dst: Rax, offset: incoming })
                    builder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            }
            return Fine(true)
        case IntegerConstant { value, result }:
            let result_offset: i32 = match native_x64_value_offset(slots, result, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            builder.push(MovRegImm64 { reg: Rax, imm: value as u64 })
            builder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(true)
        case IntegerUnary { operation, scalar, operand, result }:
            let operand_offset: i32 = match native_x64_value_offset(slots, operand, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            let result_offset: i32 = match native_x64_value_offset(slots, result, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            builder.push(MovRegRspOffset { dst: Rax, offset: operand_offset })
            match operation {
                case Negate:
                    builder.push(NegReg { dst: Rax })
                case BitNot:
                    builder.push(NotReg { dst: Rax })
            }
            builder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(true)
        case IntegerBinary { operation, scalar, lhs, rhs, overflow, result }:
            match operation {
                case DivideSigned | DivideUnsigned | RemainderSigned | RemainderUnsigned:
                    match scalar {
                        case I64: ()
                        case I32:
                            match operation { case DivideSigned | RemainderSigned: () else: return Fail("unsupported division width") }
                        else: return Fail("expected integer division")
                    }
                    match overflow { case Trap: () else: return Fail("division requires fault semantics") }
                else:
                    match overflow { case Wrap: () else: return Fail("unsupported arithmetic overflow behavior") }
            }
            let lhs_offset: i32 = match native_x64_value_offset(slots, lhs, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            let rhs_offset: i32 = match native_x64_value_offset(slots, rhs, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            let result_offset: i32 = match native_x64_value_offset(slots, result, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            builder.push(MovRegRspOffset { dst: Rax, offset: lhs_offset })
            builder.push(MovRegRspOffset { dst: Rcx, offset: rhs_offset })
            match operation {
                case Add:
                    builder.push(AddRegReg { dst: Rax, src: Rcx })
                case Subtract:
                    builder.push(SubRegReg { dst: Rax, src: Rcx })
                case Multiply:
                    builder.push(ImulRegReg { dst: Rax, src: Rcx })
                case DivideSigned | RemainderSigned:
                    match scalar {
                        case I32:
                            builder.push(Cdq)
                            builder.push(IdivReg32 { divisor: Rcx })
                        case I64:
                            builder.push(Cqo)
                            builder.push(IdivReg { divisor: Rcx })
                        else: return Fail("expected signed division")
                    }
                    match operation {
                        case RemainderSigned: builder.push(MovRegReg { dst: Rax, src: Rdx })
                        else: ()
                    }
                    match scalar { case I32: builder.push(SignExtend32) else: () }
                case DivideUnsigned:
                    builder.push(XorReg64 { dst: Rdx, src: Rdx })
                    builder.push(DivReg { divisor: Rcx })
                case RemainderUnsigned:
                    builder.push(XorReg64 { dst: Rdx, src: Rdx })
                    builder.push(DivReg { divisor: Rcx })
                    builder.push(MovRegReg { dst: Rax, src: Rdx })
                case BitAnd:
                    builder.push(AndRegReg { dst: Rax, src: Rcx })
                case BitOr:
                    builder.push(OrRegReg { dst: Rax, src: Rcx })
                case BitXor:
                    builder.push(XorReg64 { dst: Rax, src: Rcx })
                case ShiftLeft:
                    builder.push(ShiftLeftCl { dst: Rax })
                case ShiftRightSigned:
                    builder.push(ShiftRightArithmeticCl { dst: Rax })
                case ShiftRightUnsigned:
                    builder.push(ShiftRightLogicalCl { dst: Rax })
            }
            builder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(true)
        case Compare { operation, scalar, lhs, rhs, result }:
            let lhs_offset: i32 = match native_x64_value_offset(slots, lhs, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            let rhs_offset: i32 = match native_x64_value_offset(slots, rhs, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            let result_offset: i32 = match native_x64_value_offset(slots, result, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            builder.push(MovRegRspOffset { dst: Rax, offset: lhs_offset })
            builder.push(MovRegRspOffset { dst: Rcx, offset: rhs_offset })
            builder.push(CmpRegReg { dst: Rax, src: Rcx })
            let condition: ConditionCode = native_x64_condition(operation)
            builder.push(Setcc { cc: condition, dst: Rax })
            builder.push(MovzxRegReg8 { dst: Rax, src: Rax })
            builder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(true)
        case Call { callee, arguments, result }:
            match native_x64_place_arguments(builder, slots, plan, abi, arguments) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
            builder.call_label(native_x64_function_label(codegen, callee))
            return native_x64_save_call_result(builder, slots, plan, result)
        case CallIndirect { address, arguments, result }:
            let target_offset: i32 = match native_x64_value_offset(slots, address, plan, "missing call target") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            match native_x64_place_arguments(builder, slots, plan, abi, arguments) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
            # RAX is scratch while moving stack arguments. Load the target last.
            builder.push(MovRegRspOffset { dst: Rax, offset: target_offset })
            builder.push(CallReg { reg: Rax })
            return native_x64_save_call_result(builder, slots, plan, result)
        case CallImport { import_id, arguments, result }:
            let result_offset: i32 = match native_x64_value_offset(slots, result, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            let request: X64ImportRequest = match native_x64_import_request(imports, import_id) {
                case Fine(value):
                    value
                case Fail(error):
                    return Fail(error)
            }
            match builder.import_slot(request.id) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
            match native_x64_place_arguments(builder, slots, plan, abi, arguments) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
            builder.call_import(import_id)
            builder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(true)
        case FunctionAddress { callee, result }:
            let destination: i32 = match native_x64_value_offset(slots, result, plan, "missing callback slot") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            builder.lea_text(Rax, native_x64_function_label(codegen, callee))
            builder.push(MovRspOffsetReg32 { offset: destination, src: Rax })
            return Fine(true)
        case StackArea { slot_count, result }:
            let destination: i32 = match native_x64_value_offset(slots, result, plan, "missing area slot") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            builder.push(LeaRspOffset { dst: Rax, offset: x64_frame_local_offset(plan, area_slot) })
            builder.push(MovRspOffsetReg32 { offset: destination, src: Rax })
            return Fine(true)
        case DataAddress { data, offset, result }:
            let result_offset: i32 = match native_x64_value_offset(slots, result, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            let section: NativeX64DataLabel = match codegen.data_labels.get(data.value as u64) {
                case Some(found): found
                case None: return Fail("unknown data identity")
            }
            let label: LabelId = section.label
            if section.writable {
                builder.lea_data(Rax, label)
            }
            else {
                builder.lea_rdata(Rax, label)
            }
            if offset > 0 as u32 {
                builder.push(MovRegImm32 { reg: Rcx, imm: offset })
                builder.push(AddRegReg { dst: Rax, src: Rcx })
            }
            builder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(true)
        case IntegerCast { value, from, to, kind, result }:
            let value_offset: i32 = match native_x64_value_offset(slots, value, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            let result_offset: i32 = match native_x64_value_offset(slots, result, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            builder.push(MovRegRspOffset { dst: Rax, offset: value_offset })
            match kind {
                case SignExtend:
                    match from {
                        case Bool:
                            builder.push(SignExtend8)
                        case I32:
                            builder.push(SignExtend32)
                        case I64:
                            ()
                    }
                case ZeroExtend:
                    match from {
                        case Bool:
                            builder.push(ZeroExtend8)
                        case I32:
                            builder.push(ZeroExtend32)
                        case I64:
                            ()
                    }
                case Truncate:
                    match to {
                        case Bool:
                            builder.push(ZeroExtend8)
                        case I32:
                            builder.push(ZeroExtend32)
                        case I64:
                            ()
                    }
            }
            builder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(true)
        case Load { base, offset, width, result }:
            let base_offset: i32 = match native_x64_value_offset(slots, base, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            let result_offset: i32 = match native_x64_value_offset(slots, result, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            builder.push(MovRegRspOffset { dst: Rax, offset: base_offset })
            match width {
                case Mem32:
                    builder.push(MovzxRegMem32 { dst: Rax, base: Rax, offset: offset })
                case Mem16:
                    builder.push(MovzxRegMem16 { dst: Rax, base: Rax, offset: offset })
                case Mem8:
                    builder.push(MovzxRegMem8 { dst: Rax, base: Rax, offset: offset })
                case Mem64:
                    builder.push(MovRegMemReg { dst: Rax, base: Rax, offset: offset })
            }
            builder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(true)
        case Store { base, offset, width, value }:
            let base_offset: i32 = match native_x64_value_offset(slots, base, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            let value_offset: i32 = match native_x64_value_offset(slots, value, plan, "x64 值缺少栈槽") {
                case Fine(displacement): displacement
                case Fail(error): return Fail(error)
            }
            builder.push(MovRegRspOffset { dst: Rax, offset: base_offset })
            builder.push(MovRegRspOffset { dst: Rcx, offset: value_offset })
            match width {
                case Mem32:
                    builder.push(MovMem32Reg { base: Rax, offset: offset, src: Rcx })
                case Mem16:
                    builder.push(MovMem16Reg { base: Rax, offset: offset, src: Rcx })
                case Mem8:
                    builder.push(MovMem8Reg { base: Rax, offset: offset, src: Rcx })
                case Mem64:
                    builder.push(MovMemRegReg { base: Rax, offset: offset, src: Rcx })
            }
            return Fine(true)
    }
}

micro native_x64_emit_function(
    mut codegen: NativeX64Codegen,
    mut builder: NativeX64ModuleEmitter,
    imports: [X64ImportRequest],
    function: X64Function,
    abi: X64Abi
) -> Result<bool, utf8> {
    let slots: HashMap<u64, u32> = native_x64_function_slots(function)
    let max_call_args: usize = native_x64_max_call_args(function)
    # Addressable storage follows value slots and is private to this activation.
    let mut local_count: usize = slots.length()
    let mut scan: usize = 0
    while scan < function.blocks.length() {
        let instructions: [X64Operation] = function.blocks⁅scan⁆.instructions
        let mut item: usize = 0
        while item < instructions.length() {
            match instructions⁅item⁆ {
                case StackArea { slot_count, result }:
                    if slot_count == 0 { return Fail("invalid stack area") }
                    let total: usize = local_count + (slot_count as usize)
                    if total < local_count { return Fail("stack area overflow") }
                    local_count = total
                else: ()
            }
            item = item + 1
        }
        scan = scan + 1
    }
    let plan: X64FramePlan = match x64_plan_frame(abi, max_call_args, local_count) {
        case Fine(layout): layout
        case Fail(reason): return Fail(reason)
    }
    let mut area_slot: u32 = slots.length() as u32
    let frame_size: i32 = plan.frame_size
    builder.label(native_x64_function_label(codegen, function.id))
    builder.push(SubRsp { imm: frame_size })
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let basic_block: X64Block = function.blocks⁅block_index⁆
        builder.label(native_x64_block_label(codegen, function.id, basic_block.id))
        let mut instruction_index: usize = 0
        while instruction_index < basic_block.instructions.length() {
            match native_x64_emit_instruction(codegen, builder, slots, imports, plan, abi, function.signature, basic_block.instructions⁅instruction_index⁆, area_slot) {
                case Fine(_):
                    ()
                case Fail(error):
                    return Fail(error)
            }
            match basic_block.instructions⁅instruction_index⁆ {
                case StackArea { slot_count, result }: area_slot = area_slot + slot_count
                else: ()
            }
            instruction_index = instruction_index + 1
        }
        match basic_block.terminator {
            case Jump { target }:
                builder.jump(native_x64_block_label(codegen, function.id, target))
            case BranchIfZero { condition, then_block, else_block }:
                let condition_offset: i32 = match native_x64_value_offset(slots, condition, plan, "x64 值缺少栈槽") {
                    case Fine(offset): offset
                    case Fail(error): return Fail(error)
                }
                builder.push(MovRegRspOffset { dst: Rax, offset: condition_offset })
                builder.push(CmpRegImm32 { reg: Rax, imm: 0 as i32 })
                builder.branch(Equal, native_x64_block_label(codegen, function.id, then_block))
                builder.jump(native_x64_block_label(codegen, function.id, else_block))
            case ReturnValue { value }:
                if function.signature.returns.is_none() { return Fail("void function returns a value") }
                let value_offset: i32 = match native_x64_value_offset(slots, value, plan, "x64 值缺少栈槽") {
                    case Fine(offset): offset
                    case Fail(error): return Fail(error)
                }
                builder.push(MovRegRspOffset { dst: Rax, offset: value_offset })
                builder.push(AddRsp { imm: frame_size })
                builder.push(Ret)
            case ReturnVoid:
                if function.signature.returns.is_some() { return Fail("missing function result") }
                builder.push(AddRsp { imm: frame_size })
                builder.push(Ret)
            case TrapInvalidControl: builder.push(Ud2)
            case Unreachable:
                return Fail("x64 基本块缺少终结符")
        }
        block_index = block_index + 1
    }
    return Fine(true)
}

# 把 x64 模块发射为容器中立的 x86-64 产物；导出按传入集合解析为标签。
micro native_x64_emit_module(module: X64Module, abi: X64Abi, exports_in: [X64Export]) -> Result<NativeX64Artifact, utf8> {
    let mut codegen: NativeX64Codegen = native_x64_codegen()
    let mut emitter: NativeX64ModuleEmitter = native_x64_module_emitter()
    let mut import_index: usize = 0
    while import_index < module.imports.length() {
        emitter.import_request(module.imports⁅import_index⁆)
        import_index = import_index + 1
    }
    let mut data_index: usize = 0
    while data_index < module.data_sections.length() {
        let section: X64DataSection = module.data_sections⁅data_index⁆
        let label: LabelId = native_x64_new_label(codegen)
        let old: Option<NativeX64DataLabel> = codegen.data_labels.insert(section.id.value as u64, NativeX64DataLabel { label: label, writable: section.writable })
        if old.is_some() { return Fail("duplicate data identity") }
        if section.writable {
            emitter.add_data(label, section.bytes)
        }
        else {
            emitter.add_rdata(label, section.bytes)
        }
        data_index = data_index + 1
    }
    let mut function_index: usize = 0
    while function_index < module.functions.length() {
        match native_x64_emit_function(codegen, emitter, module.imports, module.functions⁅function_index⁆, abi) {
            case Fine(_):
                ()
            case Fail(error):
                return Fail(error)
        }
        function_index = function_index + 1
    }
    let entry_label: LabelId = native_x64_function_label(codegen, module.entry)
    let mut exports: ArrayList<NativeX64Export> = ArrayList::new(exports_in.length())
    let mut export_index: usize = 0
    while export_index < exports_in.length() {
        let export_item: X64Export = exports_in⁅export_index⁆
        exports.push(NativeX64Export {
            name: export_item.name,
            label: native_x64_function_label(codegen, export_item.function)
        })
        export_index = export_index + 1
    }
    return emitter.finish(entry_label, exports.to_array())
}
