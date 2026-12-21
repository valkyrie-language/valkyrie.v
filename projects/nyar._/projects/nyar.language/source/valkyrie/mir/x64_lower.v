namespace nyar.language.valkyrie.mir;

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
using std.data.binary.x64::{CmpRegReg, SetccRax, CmpRegImm32, NegReg, Je, Jne, Jmp, CallLabel, Ret};
using std.data.binary.x64::{SignExtend8, SignExtend16, SignExtend32, ZeroExtend8, ZeroExtend16, ZeroExtend32};
using std.data.binary.x64::{Reg64, Rax, Rcx, Rdx, R8, R9, Rdi, Rsi};
using std.data.binary.x64::{ConditionCode, Equal, NotEqual, Less, LessEqual, Greater, GreaterEqual};
using std.data.binary.x64::{Below, BelowEqual, Above, AboveEqual};
using std.data.binary.x64::{CallImport, X64TextPtrFixup};

# V 侧 MIR → x86-64 降低的首个可运行子集：
# 整数/布尔常量、局部变量槽、整数算术与比较、一元运算、内部调用、分支与返回。
# 所有 SSA 值与具名局部变量各占 8 字节栈槽；调用遵循目标 ABI 的寄存器参数约定。
# 未覆盖的 MIR 形状以明确错误闭合，不生成占位指令或伪造成功。

enums ValkyrieX64Abi {
    Win64
    SysV
}

# 外部原生函数调用所需的 PE 导入项，顺序即导入槽序号。
structure ValkyrieX64Import {
    dll: utf8
    function: utf8
}

structure ValkyrieX64LoweredModule {
    encoded: EncodedModule
    rdata: [u8]
    rdata_labels: [X64Label]
    imports: [ValkyrieX64Import]
    text_ptr_fixups: [X64TextPtrFixup]
}

class X64LowerState {
    encoder: X64Encoder
    rdata: ArrayList<u8>
    rdata_labels: ArrayList<X64Label>
    string_count: usize
    label_count: usize
    import_symbols: ArrayList<utf8>
    import_slots: ArrayList<usize>
    import_dlls: ArrayList<utf8>
    import_functions: ArrayList<utf8>
    text_ptr_fixups: ArrayList<X64TextPtrFixup>
    types: [MirTypeDecl]
}

micro x64_lower_state() -> X64LowerState {
    return X64LowerState {
        encoder: x64_encoder(),
        rdata: ArrayList::new(0),
        rdata_labels: ArrayList::new(0),
        string_count: 0,
        label_count: 0,
        import_symbols: ArrayList::new(0),
        import_slots: ArrayList::new(0),
        import_dlls: ArrayList::new(0),
        import_functions: ArrayList::new(0),
        text_ptr_fixups: ArrayList::new(0),
        types: []
    }
}

# 登记一条 PE 导入并按首次出现顺序分配槽号；同一 `(dll, function)` 复用已有槽。
micro x64_lower_ensure_import(mut state: X64LowerState, symbol: utf8, dll: utf8, function: utf8) -> usize {
    let known_slot: i32 = x64_lower_import_slot(state, symbol)
    if known_slot >= 0 {
        return known_slot as usize
    }
    let mut slot: usize = 0
    while slot < state.import_dlls.length() {
        if state.import_dlls⁅slot⁆ == dll && state.import_functions⁅slot⁆ == function {
            break
        }
        slot = slot + 1
    }
    if slot == state.import_dlls.length() {
        state.import_dlls.push(dll)
        state.import_functions.push(function)
    }
    state.import_symbols.push(symbol)
    state.import_slots.push(slot)
    return slot
}

# 登记 `[c("dll", "symbol")]` 外部函数：同一 MIR 符号只分配一个导入槽。
micro x64_lower_register_external(mut state: X64LowerState, function: MirFunction) -> unit {
    match mir_function_external_import(function) {
        case Fine(import_item):
            let slot: usize = x64_lower_ensure_import(state, function.symbol, import_item.dll, import_item.function)
            if slot > 0 {
                ()
            }
        case Fail(found):
            ()
    }
}

# 追加 NUL 结尾字符串到 `.rdata` 并返回标签名。
micro x64_lower_add_cstring(mut state: X64LowerState, label: utf8, text: utf8) -> utf8 {
    let offset: u32 = state.rdata.length() as u32
    x64_set_label(state.rdata_labels, label, offset)
    let raw: [u8] = text.bytes()
    let mut index: usize = 0
    while index < raw.length() {
        state.rdata.push(raw⁅index⁆)
        index = index + 1
    }
    state.rdata.push(0 as u8)
    return label
}

# 在 `.rdata` 追加指向 `.text` 标签的 8 字节指针槽。
micro x64_lower_add_text_ptr(mut state: X64LowerState, slot_label: utf8, text_label: utf8) -> unit {
    let offset: u32 = state.rdata.length() as u32
    x64_set_label(state.rdata_labels, slot_label, offset)
    let mut index: usize = 0
    while index < 8 {
        state.rdata.push(0 as u8)
        index = index + 1
    }
    state.text_ptr_fixups.push(X64TextPtrFixup { offset: offset, label: text_label })
}

micro x64_lower_import_slot(state: X64LowerState, symbol: utf8) -> i32 {
    let mut index: usize = 0
    while index < state.import_symbols.length() {
        if state.import_symbols⁅index⁆ == symbol {
            return state.import_slots⁅index⁆ as i32
        }
        index = index + 1
    }
    return -1
}

# 生成模块内唯一的控制流标签名。
micro x64_lower_next_label(mut state: X64LowerState, prefix: utf8) -> utf8 {
    let label: utf8 = "{prefix}:{state.label_count}"
    state.label_count = state.label_count + 1
    return label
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

micro x64_lower_stack_arg_base(abi: ValkyrieX64Abi) -> i32 {
    match abi {
        case Win64:
            return 32
        case SysV:
            return 0
        else:
            return 0
    }
}

# 超出寄存器参数数量的实参在栈上的序号；返回 -1 表示走寄存器。
micro x64_lower_arg_stack_index(abi: ValkyrieX64Abi, index: usize) -> i32 {
    let register_count: usize = x64_lower_arg_count(abi)
    if index < register_count {
        return -1
    }
    return (index - register_count) as i32
}

micro x64_lower_stack_args_size(abi: ValkyrieX64Abi, argument_count: usize) -> u32 {
    let register_count: usize = x64_lower_arg_count(abi)
    if argument_count <= register_count {
        return 0 as u32
    }
    return ((argument_count - register_count) * 8) as u32
}

micro x64_lower_collect_value_types(function: MirFunction) -> [utf8] {
    let mut types: ArrayList<utf8> = ArrayList::new(function.value_count as usize)
    let mut fill_index: usize = 0
    while fill_index < function.value_count as usize {
        types.push("i64")
        fill_index = fill_index + 1
    }
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            let instruction: MirInstruction = block.instructions⁅instruction_index⁆
            if instruction.result < function.value_count {
                types⁅instruction.result as usize⁆ = instruction.ty
            }
            instruction_index = instruction_index + 1
        }
        block_index = block_index + 1
    }
    return types.to_array()
}

# 窄整数规范化编码：1..3 有符号 8/16/32 位，4..6 无符号 8/16/32 位，0 表示无需规范化。
micro x64_lower_normalize_code(ty: utf8) -> i32 {
    if ty == "i8" { return 1 }
    if ty == "i16" { return 2 }
    if ty == "i32" { return 3 }
    if ty == "u8" { return 4 }
    if ty == "u16" { return 5 }
    if ty == "u32" { return 6 }
    if ty == "char" { return 6 }
    return 0
}

micro x64_lower_push_normalize(mut out: ArrayList<X64Instruction>, code: i32) -> unit {
    if code == 1 { out.push(SignExtend8) }
    if code == 2 { out.push(SignExtend16) }
    if code == 3 { out.push(SignExtend32) }
    if code == 4 { out.push(ZeroExtend8) }
    if code == 5 { out.push(ZeroExtend16) }
    if code == 6 { out.push(ZeroExtend32) }
}

micro x64_lower_encoder_push_normalize(state: X64LowerState, code: i32) -> unit {
    if code == 1 { state.encoder.push(SignExtend8) }
    if code == 2 { state.encoder.push(SignExtend16) }
    if code == 3 { state.encoder.push(SignExtend32) }
    if code == 4 { state.encoder.push(ZeroExtend8) }
    if code == 5 { state.encoder.push(ZeroExtend16) }
    if code == 6 { state.encoder.push(ZeroExtend32) }
}

micro x64_lower_base_offset(abi: ValkyrieX64Abi, max_call_args: usize) -> u32 {
    let extra: u32 = x64_lower_stack_args_size(abi, max_call_args)
    match abi {
        case Win64:
            return 32 as u32 + extra
        case SysV:
            return extra
        else:
            return extra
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
    let mut base: i64 = 10
    if index + 2 <= text.length() {
        let prefix: utf8 = text.slice(index, 2)
        if prefix == "0x" || prefix == "0X" {
            base = 16
            index = index + 2
        }
        else if prefix == "0b" || prefix == "0B" {
            base = 2
            index = index + 2
        }
        else if prefix == "0o" || prefix == "0O" {
            base = 8
            index = index + 2
        }
    }
    let mut value: i64 = 0
    let mut digit_count: i64 = 0
    while index < text.length() {
        let digit_text: utf8 = text.slice(index, 1)
        if digit_text == "_" {
            index = index + 1
            continue
        }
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
        if digit_text == "a" || digit_text == "A" { digit = 10 }
        if digit_text == "b" || digit_text == "B" { digit = 11 }
        if digit_text == "c" || digit_text == "C" { digit = 12 }
        if digit_text == "d" || digit_text == "D" { digit = 13 }
        if digit_text == "e" || digit_text == "E" { digit = 14 }
        if digit_text == "f" || digit_text == "F" { digit = 15 }
        if digit < 0 || digit >= base {
            return Fail("整数常量含非数字字符：" ++ text)
        }
        value = value * base + digit
        digit_count = digit_count + 1
        index = index + 1
    }
    if digit_count == 0 {
        return Fail("整数常量缺少数字")
    }
    if negative {
        value = 0 - value
    }
    return Fine(value)
}

# 解码字符常量的首个 UTF-8 码点；运行时槽位以码点整数承载 `char`。
micro x64_lower_parse_char(text: utf8) -> Result<u64, utf8> {
    let raw: [u8] = text.bytes()
    if raw.length() == 0 {
        return Fail("字符常量为空")
    }
    let b0: u32 = raw⁅0⁆ as u32
    if b0 < 0x80 as u32 {
        return Fine(b0 as u64)
    }
    if (b0 & 0xE0 as u32) == 0xC0 as u32 && raw.length() >= 2 {
        let b1: u32 = raw⁅1⁆ as u32
        return Fine((((b0 & 0x1F as u32) << 6) | (b1 & 0x3F as u32)) as u64)
    }
    if (b0 & 0xF0 as u32) == 0xE0 as u32 && raw.length() >= 3 {
        let b1: u32 = raw⁅1⁆ as u32
        let b2: u32 = raw⁅2⁆ as u32
        return Fine((((b0 & 0x0F as u32) << 12) | ((b1 & 0x3F as u32) << 6) | (b2 & 0x3F as u32)) as u64)
    }
    if (b0 & 0xF8 as u32) == 0xF0 as u32 && raw.length() >= 4 {
        let b1: u32 = raw⁅1⁆ as u32
        let b2: u32 = raw⁅2⁆ as u32
        let b3: u32 = raw⁅3⁆ as u32
        return Fine((((b0 & 0x07 as u32) << 18)
            | ((b1 & 0x3F as u32) << 12)
            | ((b2 & 0x3F as u32) << 6)
            | (b3 & 0x3F as u32)) as u64)
    }
    return Fail("字符常量编码非法：" ++ text)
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
        || symbol == "__builtin.length" || symbol == "__builtin.is_empty" {
        if arguments.length() == 0 {
            return Fail("数组内建调用缺少实参：" ++ symbol)
        }
        let array_offset: i32 = x64_lower_value_offset(arguments⁅0⁆, local_count, base)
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
    return -1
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

micro x64_lower_instruction(
    state: X64LowerState,
    instruction: MirInstruction,
    locals: [utf8],
    value_types: [utf8],
    base: u32,
    abi: ValkyrieX64Abi,
    value_count: u32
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
            let mut const_out: ArrayList<X64Instruction> = ArrayList::new(0)
            const_out.push(MovRegImm64 { reg: Rax, imm: parsed as u64 })
            x64_lower_push_normalize(const_out, x64_lower_normalize_code(instruction.ty))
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
                value_count))
        case ConstChar { value }:
            let codepoint: u64 = match x64_lower_parse_char(value) {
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
            if x64_lower_is_concat(op) {
                return x64_lower_concat(
                    state,
                    left,
                    right,
                    instruction.result,
                    local_count,
                    base,
                    value_count)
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
                x64_lower_type_is_unsigned(operand_ty),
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
            x64_lower_push_normalize(store_out, x64_lower_normalize_code(ty))
            store_out.push(MovRspOffsetReg32 { offset: offset, src: Rax })
            return Fine(store_out.to_array())
        case Call { symbol, arguments, return_type }:
            return x64_lower_call(
                state,
                symbol,
                arguments,
                instruction.result,
                local_count,
                base,
                abi,
                return_type,
                value_count)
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
            if ty != "i8" && ty != "i16" && ty != "i32" && ty != "i64"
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
            x64_lower_push_normalize(cast_instructions, x64_lower_normalize_code(source_ty))
            x64_lower_push_normalize(cast_instructions, x64_lower_normalize_code(ty))
            cast_instructions.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
            return Fine(cast_instructions.to_array())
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
    frame_size: u32,
    return_type: utf8
) -> Result<[X64Instruction], utf8> {
    match terminator {
        case Return { value }:
            let value_offset: i32 = x64_lower_value_offset(value, local_count, base)
            let mut return_out: ArrayList<X64Instruction> = ArrayList::new(0)
            return_out.push(MovRegRspOffset { dst: Rax, offset: value_offset })
            x64_lower_push_normalize(return_out, x64_lower_normalize_code(return_type))
            return_out.push(AddRsp { imm: frame_size })
            return_out.push(Ret)
            return Fine(return_out.to_array())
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

micro x64_lower_max_call_args(function: MirFunction) -> usize {
    let mut max_args: usize = 0
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            match block.instructions⁅instruction_index⁆.kind {
                case Call { symbol, arguments, return_type }:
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
    abi: ValkyrieX64Abi
) -> Result<bool, utf8> {
    let locals: [utf8] = x64_lower_collect_locals(function)
    let value_types: [utf8] = x64_lower_collect_value_types(function)
    let local_count: usize = locals.length()
    let max_call_args: usize = x64_lower_max_call_args(function)
    let base: u32 = x64_lower_base_offset(abi, max_call_args)
    let slot_count: usize = local_count + function.value_count as usize + 16
    let frame_size: u32 = x64_lower_frame_size(base, slot_count)

    state.encoder.push(Label { name: x64_lower_function_label(function.symbol) })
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
        let stack_index: i32 = x64_lower_arg_stack_index(abi, param_index)
        if stack_index < 0 {
            state.encoder.push(MovRspOffsetReg32 {
                offset: offset,
                src: x64_lower_arg_register(abi, param_index)
            })
        } else {
            # 入栈参数位于返回地址与 shadow space 之上（调用者栈帧）。
            let incoming_offset: i32 = frame_size as i32 + 8
                + x64_lower_stack_arg_base(abi)
                + stack_index * 8
            state.encoder.push(MovRegRspOffset { dst: Rax, offset: incoming_offset })
            state.encoder.push(MovRspOffsetReg32 { offset: offset, src: Rax })
        }
        let normalize_code: i32 = x64_lower_normalize_code(param.ty)
        if normalize_code != 0 {
            state.encoder.push(MovRegRspOffset { dst: Rax, offset: offset })
            x64_lower_encoder_push_normalize(state, normalize_code)
            state.encoder.push(MovRspOffsetReg32 { offset: offset, src: Rax })
        }
        param_index = param_index + 1
    }

    if function.blocks⁅0⁆.id != function.entry_block {
        state.encoder.push(Jmp { label: x64_lower_block_label(function.symbol, function.entry_block) })
    }

    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        state.encoder.push(Label { name: x64_lower_block_label(function.symbol, block.id) })
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            let lowered: [X64Instruction] = match x64_lower_instruction(
                state,
                block.instructions⁅instruction_index⁆,
                locals,
                value_types,
                base,
                abi,
                function.value_count) {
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
            instruction_index = instruction_index + 1
        }
        let terminator_instructions: [X64Instruction] = match x64_lower_terminator(
            block.terminator,
            function.symbol,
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

micro x64_lower_function_index_by_symbol(module: MirModule, symbol: utf8) -> i32 {
    let mut index: usize = 0
    while index < module.functions.length() {
        if module.functions⁅index⁆.symbol == symbol {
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

# 从所有导出函数出发收集可达符号：调用边与闭包引用均进入工作队列。
micro x64_lower_module_reachable(module: MirModule) -> [utf8] {
    let mut reachable: [utf8] = []
    let mut index: usize = 0
    while index < module.functions.length() {
        let function: MirFunction = module.functions⁅index⁆
        if function.is_exported && x64_lower_local_index(reachable, function.symbol) < 0 {
            reachable = x64_lower_push_text(reachable, function.symbol)
        }
        index = index + 1
    }
    let mut cursor: usize = 0
    while cursor < reachable.length() {
        let symbol: utf8 = reachable⁅cursor⁆
        let function_index: i32 = x64_lower_function_index_by_symbol(module, symbol)
        if function_index >= 0 {
            let function: MirFunction = module.functions⁅function_index as usize⁆
            let mut block_index: usize = 0
            while block_index < function.blocks.length() {
                let block: MirBlock = function.blocks⁅block_index⁆
                let mut instruction_index: usize = 0
                while instruction_index < block.instructions.length() {
                    match block.instructions⁅instruction_index⁆.kind {
                        case Call { symbol, arguments, return_type }:
                            if x64_lower_local_index(reachable, symbol) < 0 {
                                reachable = x64_lower_push_text(reachable, symbol)
                            }
                        case Closure { function_name }:
                            if x64_lower_local_index(reachable, function_name) < 0 {
                                reachable = x64_lower_push_text(reachable, function_name)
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
micro mir_lower_module_into(state: X64LowerState, module: MirModule, abi: ValkyrieX64Abi) -> Result<bool, utf8> {
    state.types = module.types
    let pruned: bool = x64_lower_module_has_exports(module)
    let reachable: [utf8] = if pruned {
        x64_lower_module_reachable(module)
    }
    else {
        []
    }
    let mut extern_index: usize = 0
    while extern_index < module.functions.length() {
        let candidate: MirFunction = module.functions⁅extern_index⁆
        if candidate.blocks.length() == 0 && mir_function_is_external(candidate) {
            if !pruned || x64_lower_local_index(reachable, candidate.symbol) >= 0 {
                x64_lower_register_external(state, candidate)
            }
        }
        extern_index = extern_index + 1
    }
    let mut function_index: usize = 0
    while function_index < module.functions.length() {
        let function: MirFunction = module.functions⁅function_index⁆
        if function.blocks.length() == 0 {
            function_index = function_index + 1
            continue
        }
        if pruned && x64_lower_local_index(reachable, function.symbol) < 0 {
            function_index = function_index + 1
            continue
        }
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

micro x64_lower_finish(state: X64LowerState) -> ValkyrieX64LoweredModule {
    let mut imports: [ValkyrieX64Import] = []
    let mut import_index: usize = 0
    while import_index < state.import_dlls.length() {
        imports = x64_lower_push_import(imports, ValkyrieX64Import {
            dll: state.import_dlls⁅import_index⁆,
            function: state.import_functions⁅import_index⁆
        })
        import_index = import_index + 1
    }
    return ValkyrieX64LoweredModule {
        encoded: state.encoder.finish(),
        rdata: state.rdata.to_array(),
        rdata_labels: state.rdata_labels.to_array(),
        imports: imports,
        text_ptr_fixups: state.text_ptr_fixups.to_array()
    }
}

# 降低整个 MIR 模块为 `.text` 编码结果与 `.rdata` 字符串描述符；每个函数以 `fn:<symbol>` 为标签。
micro mir_lower_module_x64_full(module: MirModule, abi: ValkyrieX64Abi) -> Result<ValkyrieX64LoweredModule, utf8> {
    let state: X64LowerState = x64_lower_state()
    match mir_lower_module_into(state, module, abi) {
        case Fine(ok):
            return Fine(x64_lower_finish(state))
        case Fail(error):
            return Fail(error)
    }
}

micro x64_lower_push_import(items: [ValkyrieX64Import], value: ValkyrieX64Import) -> [ValkyrieX64Import] {
    let mut list: ArrayList<ValkyrieX64Import> = ArrayList::new(items.length() + 1)
    let mut index: usize = 0
    while index < items.length() {
        list.push(items⁅index⁆)
        index = index + 1
    }
    list.push(value)
    return list.to_array()
}

# 兼容入口：仅返回编码结果（不含 `.rdata`）。
micro mir_lower_module_x64(module: MirModule, abi: ValkyrieX64Abi) -> Result<EncodedModule, utf8> {
    match mir_lower_module_x64_full(module, abi) {
        case Fine(lowered):
            return Fine(lowered.encoded)
        case Fail(error):
            return Fail(error)
    }
}
