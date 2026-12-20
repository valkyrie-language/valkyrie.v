namespace nyar.language.valkyrie.mir;

using std.collection::{ArrayList};
using std.types::{Result};
using std.data.text.valkyrie;
using std.data.binary.x64::{X64Encoder, EncodedModule, x64_encoder, X64Instruction};
using std.data.binary.x64::{Label, SubRsp, AddRsp, MovRegImm32, MovRegImm64, MovRegReg, XorReg};
using std.data.binary.x64::{MovRegRspOffset, MovRspOffsetReg32, AddRegReg, SubRegReg, ImulRegReg, IdivReg};
using std.data.binary.x64::{AndRegReg, OrRegReg, XorReg64, NotReg};
using std.data.binary.x64::{ShiftLeftCl, ShiftRightArithmeticCl, ShiftRightLogicalCl, DivReg};
using std.data.binary.x64::{CmpRegReg, SetccRax, CmpRegImm32, NegReg, Je, Jne, Jmp, CallLabel, Ret};
using std.data.binary.x64::{Reg64, Rax, Rcx, Rdx, R8, R9, Rdi, Rsi};
using std.data.binary.x64::{ConditionCode, Equal, NotEqual, Less, LessEqual, Greater, GreaterEqual};

# V 侧 MIR → x86-64 降低的首个可运行子集：
# 整数/布尔常量、局部变量槽、整数算术与比较、一元运算、内部调用、分支与返回。
# 所有 SSA 值与具名局部变量各占 8 字节栈槽；调用遵循目标 ABI 的寄存器参数约定。
# 未覆盖的 MIR 形状以明确错误闭合，不生成占位指令或伪造成功。

enums ValkyrieX64Abi {
    Win64
    SysV
}

micro x64_lower_push_text(items: [utf8], value: utf8) -> [utf8] {
    let mut list: ArrayList<utf8> = ArrayList::new(items.length() + 1)
    let mut index: usize = 0
    while index < items.length() {
        list.push(items⁅index⁆)
        index = index + 1
    }
    list.push(value)
    return list.to_array()
}

micro x64_lower_local_index(locals: [utf8], name: utf8) -> i32 {
    let mut index: usize = 0
    while index < locals.length() {
        if locals⁅index⁆ == name {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro x64_lower_collect_locals(function: MirFunction) -> [utf8] {
    let mut locals: [utf8] = []
    let mut param_index: usize = 0
    while param_index < function.params.length() {
        let name: utf8 = function.params⁅param_index⁆.name
        if x64_lower_local_index(locals, name) < 0 {
            locals = x64_lower_push_text(locals, name)
        }
        param_index = param_index + 1
    }
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            match block.instructions⁅instruction_index⁆.kind {
                case LoadLocal { name, ty }:
                    if x64_lower_local_index(locals, name) < 0 {
                        locals = x64_lower_push_text(locals, name)
                    }
                case StoreLocal { name, value, ty }:
                    if x64_lower_local_index(locals, name) < 0 {
                        locals = x64_lower_push_text(locals, name)
                    }
                else:
                    ()
            }
            instruction_index = instruction_index + 1
        }
        block_index = block_index + 1
    }
    return locals
}

micro x64_lower_base_offset(abi: ValkyrieX64Abi) -> u32 {
    match abi {
        case Win64:
            return 32 as u32
        case SysV:
            return 0 as u32
        else:
            return 0 as u32
    }
}

micro x64_lower_arg_count(abi: ValkyrieX64Abi) -> usize {
    match abi {
        case Win64:
            return 4
        case SysV:
            return 6
        else:
            return 0
    }
}

micro x64_lower_arg_register(abi: ValkyrieX64Abi, index: usize) -> Reg64 {
    match abi {
        case Win64:
            if index == 0 { return Rcx }
            if index == 1 { return Rdx }
            if index == 2 { return R8 }
            if index == 3 { return R9 }
        case SysV:
            if index == 0 { return Rdi }
            if index == 1 { return Rsi }
            if index == 2 { return Rdx }
            if index == 3 { return Rcx }
            if index == 4 { return R8 }
            if index == 5 { return R9 }
        else:
            ()
    }
    return Rax
}

micro x64_lower_frame_size(base: u32, slot_count: usize) -> u32 {
    let raw: u32 = base + (slot_count * 8) as u32
    let mut size: u32 = raw
    while size % 16 != 8 {
        size = size + 1
    }
    return size
}

micro x64_lower_local_offset(name: utf8, locals: [utf8], base: u32) -> i32 {
    let index: i32 = x64_lower_local_index(locals, name)
    if index < 0 {
        return -1
    }
    return base as i32 + ((index as usize) * 8) as i32
}

micro x64_lower_value_offset(value: u32, local_count: usize, base: u32) -> i32 {
    return base as i32 + ((local_count + value as usize) * 8) as i32
}

micro x64_lower_parse_i64(text: utf8) -> Result<i64, utf8> {
    if text.length() == 0 {
        return Fail("整数常量为空")
    }
    let mut index: usize = 0
    let mut negative: bool = false
    if text.slice(0, 1) == "-" {
        negative = true
        index = 1
    }
    if index >= text.length() {
        return Fail("整数常量缺少数字")
    }
    let mut value: i64 = 0
    while index < text.length() {
        let digit_text: utf8 = text.slice(index, 1)
        let mut digit: i64 = -1
        if digit_text == "0" { digit = 0 }
        if digit_text == "1" { digit = 1 }
        if digit_text == "2" { digit = 2 }
        if digit_text == "3" { digit = 3 }
        if digit_text == "4" { digit = 4 }
        if digit_text == "5" { digit = 5 }
        if digit_text == "6" { digit = 6 }
        if digit_text == "7" { digit = 7 }
        if digit_text == "8" { digit = 8 }
        if digit_text == "9" { digit = 9 }
        if digit < 0 {
            return Fail("整数常量含非数字字符：" ++ text)
        }
        value = value * 10 + digit
        index = index + 1
    }
    if negative {
        value = 0 - value
    }
    return Fine(value)
}

micro x64_lower_unary(
    op: ValkyrieUnaryOperator,
    operand: u32,
    result: u32,
    local_count: usize,
    base: u32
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
    out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
    return Fine(out.to_array())
}

micro x64_lower_binary(
    op: ValkyrieBinaryOperator,
    left: u32,
    right: u32,
    result: u32,
    local_count: usize,
    base: u32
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
            out.push(IdivReg { divisor: Rcx })
        case Remainder:
            out.push(IdivReg { divisor: Rcx })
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
            out.push(ShiftRightArithmeticCl { dst: Rax })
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
            out.push(SetccRax { cc: Less })
        case LessEqual:
            out.push(CmpRegReg { dst: Rax, src: Rcx })
            out.push(SetccRax { cc: LessEqual })
        case Greater:
            out.push(CmpRegReg { dst: Rax, src: Rcx })
            out.push(SetccRax { cc: Greater })
        case GreaterEqual:
            out.push(CmpRegReg { dst: Rax, src: Rcx })
            out.push(SetccRax { cc: GreaterEqual })
        else:
            return Fail("MIR 降低暂不支持该二元运算")
    }
    out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
    return Fine(out.to_array())
}

micro x64_lower_call(
    symbol: utf8,
    arguments: [u32],
    result: u32,
    local_count: usize,
    base: u32,
    abi: ValkyrieX64Abi
) -> Result<[X64Instruction], utf8> {
    if arguments.length() > x64_lower_arg_count(abi) {
        return Fail("调用参数超出寄存器调用约定：" ++ symbol)
    }
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    let mut index: usize = 0
    while index < arguments.length() {
        let argument_offset: i32 = x64_lower_value_offset(arguments⁅index⁆, local_count, base)
        out.push(MovRegRspOffset {
            dst: x64_lower_arg_register(abi, index),
            offset: argument_offset
        })
        index = index + 1
    }
    out.push(CallLabel { label: x64_lower_function_label(symbol) })
    let result_offset: i32 = x64_lower_value_offset(result, local_count, base)
    out.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
    return Fine(out.to_array())
}

micro x64_lower_function_label(symbol: utf8) -> utf8 {
    return "fn:" ++ symbol
}

micro x64_lower_block_label(symbol: utf8, block_id: u32) -> utf8 {
    return "fn:" ++ symbol ++ "#b" ++ "{block_id}"
}

micro x64_lower_instruction(
    instruction: MirInstruction,
    locals: [utf8],
    base: u32,
    abi: ValkyrieX64Abi
) -> Result<[X64Instruction], utf8> {
    let local_count: usize = locals.length()
    let result_offset: i32 = x64_lower_value_offset(instruction.result, local_count, base)
    match instruction.kind {
        case ConstInt { value }:
            let parsed: i64 = match x64_lower_parse_i64(value) {
                case Fine(number):
                    number
                case Fail(error):
                    return Fail(error)
            }
            return Fine([
                MovRegImm64 { reg: Rax, imm: parsed as u64 },
                MovRspOffsetReg32 { offset: result_offset, src: Rax }
            ])
        case ConstBool { value }:
            let immediate: u64 = if value { 1 as u64 } else { 0 as u64 }
            return Fine([
                MovRegImm64 { reg: Rax, imm: immediate },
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
            return x64_lower_unary(op, operand, instruction.result, local_count, base)
        case Binary { op, left, right }:
            return x64_lower_binary(op, left, right, instruction.result, local_count, base)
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
            return Fine([
                MovRegRspOffset { dst: Rax, offset: value_offset },
                MovRspOffsetReg32 { offset: offset, src: Rax }
            ])
        case Call { symbol, arguments, return_type }:
            return x64_lower_call(symbol, arguments, instruction.result, local_count, base, abi)
        case Cast { value, ty }:
            if ty != "i64" && ty != "u64" && ty != "isize" && ty != "usize" && ty != "bool" {
                return Fail("MIR 降低暂不支持该转换目标：" ++ ty)
            }
            let value_offset: i32 = x64_lower_value_offset(value, local_count, base)
            return Fine([
                MovRegRspOffset { dst: Rax, offset: value_offset },
                MovRspOffsetReg32 { offset: result_offset, src: Rax }
            ])
        else:
            return Fail("MIR 降低暂不支持该指令")
    }
}

micro x64_lower_terminator(
    terminator: MirTerminator,
    symbol: utf8,
    block_id: u32,
    local_count: usize,
    base: u32,
    frame_size: u32
) -> Result<[X64Instruction], utf8> {
    match terminator {
        case Return { value }:
            let value_offset: i32 = x64_lower_value_offset(value, local_count, base)
            return Fine([
                MovRegRspOffset { dst: Rax, offset: value_offset },
                AddRsp { imm: frame_size },
                Ret
            ])
        case ReturnVoid:
            return Fine([
                AddRsp { imm: frame_size },
                Ret
            ])
        case Jump { target }:
            return Fine([
                Jmp { label: x64_lower_block_label(symbol, target) }
            ])
        case CondBranch { condition, then_target, else_target }:
            let condition_offset: i32 = x64_lower_value_offset(condition, local_count, base)
            return Fine([
                MovRegRspOffset { dst: Rax, offset: condition_offset },
                CmpRegImm32 { reg: Rax, imm: 0 as u32 },
                Jne { label: x64_lower_block_label(symbol, then_target) },
                Jmp { label: x64_lower_block_label(symbol, else_target) }
            ])
        case Unreachable:
            return Fine([
                Jmp { label: x64_lower_block_label(symbol, block_id) }
            ])
        else:
            return Fail("MIR 降低暂不支持该终止符")
    }
}

micro x64_lower_function(
    mut encoder: X64Encoder,
    function: MirFunction,
    abi: ValkyrieX64Abi
) -> Result<bool, utf8> {
    let locals: [utf8] = x64_lower_collect_locals(function)
    let local_count: usize = locals.length()
    let base: u32 = x64_lower_base_offset(abi)
    let slot_count: usize = local_count + function.value_count as usize
    let frame_size: u32 = x64_lower_frame_size(base, slot_count)

    encoder.push(Label { name: x64_lower_function_label(function.symbol) })
    if frame_size > 0 {
        encoder.push(SubRsp { imm: frame_size })
    }
    if function.params.length() > x64_lower_arg_count(abi) {
        return Fail("函数参数超出寄存器调用约定：" ++ function.symbol)
    }
    let mut param_index: usize = 0
    while param_index < function.params.length() {
        let param: MirParam = function.params⁅param_index⁆
        let offset: i32 = x64_lower_local_offset(param.name, locals, base)
        if offset < 0 {
            return Fail("参数未分配槽位：" ++ param.name)
        }
        encoder.push(MovRspOffsetReg32 {
            offset: offset,
            src: x64_lower_arg_register(abi, param_index)
        })
        param_index = param_index + 1
    }

    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        encoder.push(Label { name: x64_lower_block_label(function.symbol, block.id) })
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            let lowered: [X64Instruction] = match x64_lower_instruction(
                block.instructions⁅instruction_index⁆,
                locals,
                base,
                abi) {
                case Fine(items):
                    items
                case Fail(error):
                    return Fail(error)
            }
            let mut item_index: usize = 0
            while item_index < lowered.length() {
                encoder.push(lowered⁅item_index⁆)
                item_index = item_index + 1
            }
            instruction_index = instruction_index + 1
        }
        let terminator_instructions: [X64Instruction] = match x64_lower_terminator(
            block.terminator,
            function.symbol,
            block.id,
            local_count,
            base,
            frame_size) {
            case Fine(items):
                items
            case Fail(error):
                return Fail(error)
        }
        let mut terminator_index: usize = 0
        while terminator_index < terminator_instructions.length() {
            encoder.push(terminator_instructions⁅terminator_index⁆)
            terminator_index = terminator_index + 1
        }
        block_index = block_index + 1
    }
    return Fine(true)
}

# 降低整个 MIR 模块为单个 `.text` 编码结果；每个函数以 `fn:<symbol>` 为标签。
micro mir_lower_module_x64(module: MirModule, abi: ValkyrieX64Abi) -> Result<EncodedModule, utf8> {
    let mut encoder: X64Encoder = x64_encoder()
    let mut function_index: usize = 0
    while function_index < module.functions.length() {
        match x64_lower_function(encoder, module.functions⁅function_index⁆, abi) {
            case Fine(unit_value):
                ()
            case Fail(error):
                return Fail(error)
        }
        function_index = function_index + 1
    }
    return Fine(encoder.finish())
}
