namespace nyar.emitter.native.x64;

using nyar.emitter.native.x64;
using nyar.emitter.native.machine;
using nyar.emitter.native.builder;
using nyar.emitter.native.abi;
using nyar.emitter.native.link;
using std.data.binary.pe.{PeNativeExport};
using std.collection.{ArrayList};
using std.types.{Result};
using std.data.binary.x64.{
    LabelId, label_id, X64Instruction, Label, EncodedModule, x64_label_offset,
    SubRsp, AddRsp, Ret, Jmp, Je, Jne, CallLabel, CallImport, LeaRipRelative, LeaDataRelative,
    MovRegImm64, MovRegImm32, MovRegReg, MovRegRspOffset, MovRspOffsetReg32,
    MovRegMemReg, MovMemRegReg,
    MovzxRegMem8, MovzxRegMem16, MovzxRegMem32, MovMem8Reg, MovMem16Reg, MovMem32Reg,
    XorReg, CmpRegReg, CmpRegImm32, SetccRax, AddRegReg, SubRegReg, ImulRegReg,
    AndRegReg, OrRegReg, XorReg64, ShiftLeftCl, ShiftRightArithmeticCl, ShiftRightLogicalCl,
    NotReg, NegReg, Cqo, IdivReg, DivReg,
    SignExtend8, SignExtend16, SignExtend32, ZeroExtend8, ZeroExtend16, ZeroExtend32,
    ConditionCode, Equal, NotEqual, Less, LessEqual, Greater, GreaterEqual,
    Below, BelowEqual, Above, AboveEqual, Rax, Rcx, Rdx, R8, R9
};

# Native 机器表示 → x86-64 指令选择与帧计划。
# 本模块只认识 Native 机器表示、Native ABI 和 x64 编码器，不依赖任何语言前端类型。

structure NativeX64FunctionLabel {
    function: NativeFunctionId
    label: LabelId
}

structure NativeX64BlockLabel {
    function: NativeFunctionId
    block: NativeBlockId
    label: LabelId
}

structure NativeX64ValueSlot {
    value: NativeValueId
    slot: u32
}

structure NativeX64DataLabel {
    data: NativeDataId
    label: LabelId
    writable: bool
}

class NativeX64Codegen {
    next_label: u32
    function_labels: ArrayList<NativeX64FunctionLabel>
    block_labels: ArrayList<NativeX64BlockLabel>
    data_labels: ArrayList<NativeX64DataLabel>
}

micro native_x64_codegen() -> NativeX64Codegen {
    return NativeX64Codegen {
        next_label: 0 as u32,
        function_labels: ArrayList::new(0),
        block_labels: ArrayList::new(0),
        data_labels: ArrayList::new(0)
    }
}

micro native_x64_data_label(mut codegen: NativeX64Codegen, data: NativeDataId, writable: bool) -> LabelId {
    let mut index: usize = 0
    while index < codegen.data_labels.length() {
        if codegen.data_labels⁅index⁆.data.value == data.value {
            return codegen.data_labels⁅index⁆.label
        }
        index = index + 1
    }
    let label: LabelId = native_x64_new_label(codegen)
    codegen.data_labels.push(NativeX64DataLabel { data: data, label: label, writable: writable })
    return label
}

micro native_x64_data_is_writable(codegen: NativeX64Codegen, data: NativeDataId) -> bool {
    let mut index: usize = 0
    while index < codegen.data_labels.length() {
        if codegen.data_labels⁅index⁆.data.value == data.value {
            return codegen.data_labels⁅index⁆.writable
        }
        index = index + 1
    }
    return false
}

micro native_x64_new_label(mut codegen: NativeX64Codegen) -> LabelId {
    let result: LabelId = label_id(codegen.next_label)
    codegen.next_label = codegen.next_label + 1 as u32
    return result
}

micro native_x64_function_label(mut codegen: NativeX64Codegen, function: NativeFunctionId) -> LabelId {
    let mut index: usize = 0
    while index < codegen.function_labels.length() {
        let entry: NativeX64FunctionLabel = codegen.function_labels⁅index⁆
        if entry.function.value == function.value {
            return entry.label
        }
        index = index + 1
    }
    let label: LabelId = native_x64_new_label(codegen)
    codegen.function_labels.push(NativeX64FunctionLabel { function: function, label: label })
    return label
}

micro native_x64_block_label(
    mut codegen: NativeX64Codegen,
    function: NativeFunctionId,
    block: NativeBlockId
) -> LabelId {
    let mut index: usize = 0
    while index < codegen.block_labels.length() {
        let entry: NativeX64BlockLabel = codegen.block_labels⁅index⁆
        if entry.function.value == function.value && entry.block.value == block.value {
            return entry.label
        }
        index = index + 1
    }
    let label: LabelId = native_x64_new_label(codegen)
    codegen.block_labels.push(NativeX64BlockLabel {
        function: function,
        block: block,
        label: label
    })
    return label
}

micro native_x64_value_slot(slots: [NativeX64ValueSlot], value: NativeValueId) -> i32 {
    let mut index: usize = 0
    while index < slots.length() {
        if slots⁅index⁆.value.value == value.value {
            return slots⁅index⁆.slot as i32
        }
        index = index + 1
    }
    return -1
}

micro native_x64_add_value_slot(mut slots: ArrayList<NativeX64ValueSlot>, value: NativeValueId) -> unit {
    if native_x64_value_slot(slots.to_array(), value) >= 0 {
        return
    }
    slots.push(NativeX64ValueSlot { value: value, slot: slots.length() as u32 })
}

micro native_x64_function_slots(function: NativeFunction) -> [NativeX64ValueSlot] {
    let mut slots: ArrayList<NativeX64ValueSlot> = ArrayList::new(0)
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: NativeBlock = function.blocks⁅block_index⁆
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            match block.instructions⁅instruction_index⁆ {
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
                    native_x64_add_value_slot(slots, result)
                case CallImport { import_id, arguments, result }:
                    let mut argument_index: usize = 0
                    while argument_index < arguments.length() {
                        native_x64_add_value_slot(slots, arguments⁅argument_index⁆)
                        argument_index = argument_index + 1
                    }
                    native_x64_add_value_slot(slots, result)
                case DataAddress { data, offset, result }:
                    native_x64_add_value_slot(slots, result)
                case IntegerCast { value, from, to, kind, result }:
                    native_x64_add_value_slot(slots, value)
                    native_x64_add_value_slot(slots, result)
                case Load { base, offset, scalar, result }:
                    native_x64_add_value_slot(slots, base)
                    native_x64_add_value_slot(slots, result)
                case Store { base, offset, scalar, value }:
                    native_x64_add_value_slot(slots, base)
                    native_x64_add_value_slot(slots, value)
            }
            instruction_index = instruction_index + 1
        }
        match block.terminator {
            case BranchIfZero { condition, then_block, else_block }:
                native_x64_add_value_slot(slots, condition)
            case ReturnValue { value }:
                native_x64_add_value_slot(slots, value)
            else:
                ()
        }
        block_index = block_index + 1
    }
    return slots.to_array()
}

micro native_x64_max_call_args(function: NativeFunction) -> usize {
    let mut max_args: usize = 0
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: NativeBlock = function.blocks⁅block_index⁆
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            match block.instructions⁅instruction_index⁆ {
                case Call { callee, arguments, result }:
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

micro native_x64_value_offset(slots: [NativeX64ValueSlot], value: NativeValueId, frame_base: u32) -> i32 {
    let slot: i32 = native_x64_value_slot(slots, value)
    if slot < 0 {
        return -1
    }
    return frame_base as i32 + slot * 8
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

micro native_x64_import_request(imports: [NativeImportRequest], import_id: NativeImportId) -> i32 {
    let mut index: usize = 0
    while index < imports.length() {
        if imports⁅index⁆.id.value == import_id.value {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro native_x64_emit_instruction(
    mut codegen: NativeX64Codegen,
    mut builder: EmitterPeImageBuilder,
    slots: [NativeX64ValueSlot],
    imports: [NativeImportRequest],
    frame_base: u32,
    abi: NativeAbi,
    instruction: NativeInstruction
) -> Result<bool, utf8> {
    match instruction {
        case Parameter { index, scalar, result }:
            let result_offset: i32 = native_x64_value_offset(slots, result, frame_base)
            if result_offset < 0 {
                return Fail("Native 参数结果缺少栈槽")
            }
            let stack_index: i32 = native_abi_arg_stack_index(abi, index as usize)
            if stack_index < 0 {
                builder.push(MovRspOffsetReg32 {
                    offset: result_offset,
                    src: native_abi_arg_register(abi, index as usize)
                })
            } else {
                let incoming: i32 = native_abi_stack_arg_base(abi) + stack_index * 8
                builder.push(MovRegRspOffset { dst: Rax, offset: incoming })
                builder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            }
            return Fine(true)
        case IntegerConstant { value, result }:
            let result_offset: i32 = native_x64_value_offset(slots, result, frame_base)
            if result_offset < 0 {
                return Fail("Native 常量结果缺少栈槽")
            }
            builder.push(MovRegImm64 { reg: Rax, imm: value as u64 })
            builder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(true)
        case IntegerUnary { operation, scalar, operand, result }:
            let operand_offset: i32 = native_x64_value_offset(slots, operand, frame_base)
            let result_offset: i32 = native_x64_value_offset(slots, result, frame_base)
            if operand_offset < 0 || result_offset < 0 {
                return Fail("Native 整数一元运算操作数缺少栈槽")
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
            match overflow {
                case Wrap:
                    ()
                else:
                    return Fail("x64 仅实现 Wrap 溢出行为")
            }
            let lhs_offset: i32 = native_x64_value_offset(slots, lhs, frame_base)
            let rhs_offset: i32 = native_x64_value_offset(slots, rhs, frame_base)
            let result_offset: i32 = native_x64_value_offset(slots, result, frame_base)
            if lhs_offset < 0 || rhs_offset < 0 || result_offset < 0 {
                return Fail("Native 整数运算操作数缺少栈槽")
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
                case DivideSigned:
                    builder.push(Cqo)
                    builder.push(IdivReg { divisor: Rcx })
                case RemainderSigned:
                    builder.push(Cqo)
                    builder.push(IdivReg { divisor: Rcx })
                    builder.push(MovRegReg { dst: Rax, src: Rdx })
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
            let lhs_offset: i32 = native_x64_value_offset(slots, lhs, frame_base)
            let rhs_offset: i32 = native_x64_value_offset(slots, rhs, frame_base)
            let result_offset: i32 = native_x64_value_offset(slots, result, frame_base)
            if lhs_offset < 0 || rhs_offset < 0 || result_offset < 0 {
                return Fail("Native 比较操作数缺少栈槽")
            }
            builder.push(MovRegRspOffset { dst: Rax, offset: lhs_offset })
            builder.push(MovRegRspOffset { dst: Rcx, offset: rhs_offset })
            builder.push(CmpRegReg { dst: Rax, src: Rcx })
            builder.push(SetccRax { cc: native_x64_condition(operation) })
            builder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(true)
        case Call { callee, arguments, result }:
            let result_offset: i32 = native_x64_value_offset(slots, result, frame_base)
            if result_offset < 0 {
                return Fail("Native 调用结果缺少栈槽")
            }
            let mut argument_index: usize = 0
            while argument_index < arguments.length() {
                let argument_offset: i32 = native_x64_value_offset(slots, arguments⁅argument_index⁆, frame_base)
                if argument_offset < 0 {
                    return Fail("Native 调用实参缺少栈槽")
                }
                let stack_index: i32 = native_abi_arg_stack_index(abi, argument_index)
                if stack_index < 0 {
                    builder.push(MovRegRspOffset {
                        dst: native_abi_arg_register(abi, argument_index),
                        offset: argument_offset
                    })
                } else {
                    builder.push(MovRegRspOffset { dst: Rax, offset: argument_offset })
                    builder.push(MovRspOffsetReg32 {
                        offset: native_abi_stack_arg_base(abi) + stack_index * 8,
                        src: Rax
                    })
                }
                argument_index = argument_index + 1
            }
            builder.push(CallLabel { label: native_x64_function_label(codegen, callee) })
            builder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(true)
        case CallImport { import_id, arguments, result }:
            let result_offset: i32 = native_x64_value_offset(slots, result, frame_base)
            if result_offset < 0 {
                return Fail("Native 外部调用结果缺少栈槽")
            }
            let import_index: i32 = native_x64_import_request(imports, import_id)
            if import_index < 0 {
                return Fail("Native 外部调用缺少导入声明")
            }
            let request: NativeImportRequest = imports⁅import_index as usize⁆
            let slot: usize = builder.import_symbol(request.library, request.symbol)
            let mut argument_index: usize = 0
            while argument_index < arguments.length() {
                let argument_offset: i32 = native_x64_value_offset(slots, arguments⁅argument_index⁆, frame_base)
                if argument_offset < 0 {
                    return Fail("Native 外部调用实参缺少栈槽")
                }
                let stack_index: i32 = native_abi_arg_stack_index(abi, argument_index)
                if stack_index < 0 {
                    builder.push(MovRegRspOffset {
                        dst: native_abi_arg_register(abi, argument_index),
                        offset: argument_offset
                    })
                } else {
                    builder.push(MovRegRspOffset { dst: Rax, offset: argument_offset })
                    builder.push(MovRspOffsetReg32 {
                        offset: native_abi_stack_arg_base(abi) + stack_index * 8,
                        src: Rax
                    })
                }
                argument_index = argument_index + 1
            }
            builder.push(CallImport { slot: slot })
            builder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(true)
        case DataAddress { data, offset, result }:
            let result_offset: i32 = native_x64_value_offset(slots, result, frame_base)
            if result_offset < 0 {
                return Fail("Native 数据地址结果缺少栈槽")
            }
            let label: LabelId = native_x64_data_label(codegen, data, native_x64_data_is_writable(codegen, data))
            if native_x64_data_is_writable(codegen, data) {
                builder.push(LeaDataRelative { dst: Rax, label: label })
            }
            else {
                builder.push(LeaRipRelative { dst: Rax, label: label })
            }
            if offset > 0 as u32 {
                builder.push(MovRegImm32 { reg: Rcx, imm: offset })
                builder.push(AddRegReg { dst: Rax, src: Rcx })
            }
            builder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(true)
        case IntegerCast { value, from, to, kind, result }:
            let value_offset: i32 = native_x64_value_offset(slots, value, frame_base)
            let result_offset: i32 = native_x64_value_offset(slots, result, frame_base)
            if value_offset < 0 || result_offset < 0 {
                return Fail("Native 整数转换操作数缺少栈槽")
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
        case Load { base, offset, scalar, result }:
            let base_offset: i32 = native_x64_value_offset(slots, base, frame_base)
            let result_offset: i32 = native_x64_value_offset(slots, result, frame_base)
            if base_offset < 0 || result_offset < 0 {
                return Fail("Native 访存读取操作数缺少栈槽")
            }
            builder.push(MovRegRspOffset { dst: Rax, offset: base_offset })
            match scalar {
                case I32:
                    builder.push(MovzxRegMem32 { dst: Rax, base: Rax, offset: offset })
                case Bool:
                    builder.push(MovzxRegMem8 { dst: Rax, base: Rax, offset: offset })
                case I64:
                    builder.push(MovRegMemReg { dst: Rax, base: Rax, offset: offset })
            }
            builder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(true)
        case Store { base, offset, scalar, value }:
            let base_offset: i32 = native_x64_value_offset(slots, base, frame_base)
            let value_offset: i32 = native_x64_value_offset(slots, value, frame_base)
            if base_offset < 0 || value_offset < 0 {
                return Fail("Native 访存写入操作数缺少栈槽")
            }
            builder.push(MovRegRspOffset { dst: Rax, offset: base_offset })
            builder.push(MovRegRspOffset { dst: Rcx, offset: value_offset })
            match scalar {
                case I32:
                    builder.push(MovMem32Reg { base: Rax, offset: offset, src: Rcx })
                case Bool:
                    builder.push(MovMem8Reg { base: Rax, offset: offset, src: Rcx })
                case I64:
                    builder.push(MovMemRegReg { base: Rax, offset: offset, src: Rcx })
            }
            return Fine(true)
    }
}

micro native_x64_emit_function(
    mut codegen: NativeX64Codegen,
    mut builder: EmitterPeImageBuilder,
    imports: [NativeImportRequest],
    function: NativeFunction,
    abi: NativeAbi
) -> Result<bool, utf8> {
    let slots: [NativeX64ValueSlot] = native_x64_function_slots(function)
    let max_call_args: usize = native_x64_max_call_args(function)
    let frame_base: u32 = native_abi_frame_base_offset(abi, max_call_args)
    let frame_size: u32 = native_abi_frame_size(frame_base, slots.length())
    builder.push(Label { id: native_x64_function_label(codegen, function.id) })
    builder.push(SubRsp { imm: frame_size })
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: NativeBlock = function.blocks⁅block_index⁆
        builder.push(Label { id: native_x64_block_label(codegen, function.id, block.id) })
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            match native_x64_emit_instruction(codegen, builder, slots, imports, frame_base, abi, block.instructions⁅instruction_index⁆) {
                case Fine(_):
                    ()
                case Fail(error):
                    return Fail(error)
            }
            instruction_index = instruction_index + 1
        }
        match block.terminator {
            case Jump { target }:
                builder.push(Jmp { label: native_x64_block_label(codegen, function.id, target) })
            case BranchIfZero { condition, then_block, else_block }:
                let condition_offset: i32 = native_x64_value_offset(slots, condition, frame_base)
                if condition_offset < 0 {
                    return Fail("Native 分支条件缺少栈槽")
                }
                builder.push(MovRegRspOffset { dst: Rax, offset: condition_offset })
                builder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
                builder.push(Je { label: native_x64_block_label(codegen, function.id, then_block) })
                builder.push(Jmp { label: native_x64_block_label(codegen, function.id, else_block) })
            case ReturnValue { value }:
                let value_offset: i32 = native_x64_value_offset(slots, value, frame_base)
                if value_offset < 0 {
                    return Fail("Native 返回值缺少栈槽")
                }
                builder.push(MovRegRspOffset { dst: Rax, offset: value_offset })
                builder.push(AddRsp { imm: frame_size })
                builder.push(Ret)
            case Unreachable:
                return Fail("Native 基本块缺少终结符")
        }
        block_index = block_index + 1
    }
    return Fine(true)
}

micro native_x64_emit_executable(module: NativeModule, abi: NativeAbi) -> Result<[u8], utf8> {
    let mut codegen: NativeX64Codegen = native_x64_codegen()
    let mut builder: EmitterPeImageBuilder = EmitterPeImageBuilder::new()
    let mut data_index: usize = 0
    while data_index < module.data_sections.length() {
        let section: NativeDataSection = module.data_sections⁅data_index⁆
        let label: LabelId = native_x64_data_label(codegen, section.id, section.writable)
        if section.writable {
            builder.add_data(label, section.bytes)
        }
        else {
            builder.add_rdata(label, section.bytes)
        }
        data_index = data_index + 1
    }
    let mut function_index: usize = 0
    while function_index < module.functions.length() {
        match native_x64_emit_function(codegen, builder, module.imports, module.functions⁅function_index⁆, abi) {
            case Fine(_):
                ()
            case Fail(error):
                return Fail(error)
        }
        function_index = function_index + 1
    }
    let entry_label: LabelId = native_x64_function_label(codegen, module.entry)
    return builder.build_executable(entry_label)
}

micro native_x64_emit_dll(module: NativeModule, abi: NativeAbi, module_name: utf8) -> Result<[u8], utf8> {
    let mut codegen: NativeX64Codegen = native_x64_codegen()
    let mut builder: EmitterPeImageBuilder = EmitterPeImageBuilder::new()
    let mut data_index: usize = 0
    while data_index < module.data_sections.length() {
        let section: NativeDataSection = module.data_sections⁅data_index⁆
        let label: LabelId = native_x64_data_label(codegen, section.id, section.writable)
        if section.writable {
            builder.add_data(label, section.bytes)
        }
        else {
            builder.add_rdata(label, section.bytes)
        }
        data_index = data_index + 1
    }
    let mut function_index: usize = 0
    while function_index < module.functions.length() {
        match native_x64_emit_function(codegen, builder, module.imports, module.functions⁅function_index⁆, abi) {
            case Fine(_):
                ()
            case Fail(error):
                return Fail(error)
        }
        function_index = function_index + 1
    }
    let encoded: EncodedModule = match builder.finish_encoded() {
        case Fine(value):
            value
        case Fail(error):
            return Fail(error)
    }
    let mut exports: ArrayList<PeNativeExport> = ArrayList::new(module.exports.length())
    let mut export_index: usize = 0
    while export_index < module.exports.length() {
        let export_item: NativeExport = module.exports⁅export_index⁆
        let offset: i32 = x64_label_offset(encoded.labels, native_x64_function_label(codegen, export_item.function))
        if offset < 0 {
            return Fail("Native 导出函数缺少标签")
        }
        exports.push(PeNativeExport { name: export_item.name, offset: offset as u32 })
        export_index = export_index + 1
    }
    return builder.build_encoded_dll(encoded, module_name, exports.to_array())
}