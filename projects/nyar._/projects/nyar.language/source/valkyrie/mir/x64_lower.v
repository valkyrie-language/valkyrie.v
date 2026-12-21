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
    # 可写数据节：托管堆句柄、分配计数与根帧状态等可变全局槽。
    data: [u8]
    rdata_labels: [X64Label]
    data_labels: [X64Label]
    imports: [ValkyrieX64Import]
    text_ptr_fixups: [X64TextPtrFixup]
}

class X64LowerState {
    encoder: X64Encoder
    rdata: ArrayList<u8>
    rdata_labels: ArrayList<X64Label>
    data: ArrayList<u8>
    data_labels: ArrayList<X64Label>
    string_count: usize
    label_count: usize
    import_symbols: ArrayList<utf8>
    import_slots: ArrayList<usize>
    import_dlls: ArrayList<utf8>
    import_functions: ArrayList<utf8>
    text_ptr_fixups: ArrayList<X64TextPtrFixup>
    types: [MirTypeDecl]
    gc_runtime_emitted: bool
    gc_context_register: bool
}

micro x64_lower_state() -> X64LowerState {
    return X64LowerState {
        encoder: x64_encoder(),
        rdata: ArrayList::new(0),
        rdata_labels: ArrayList::new(0),
        data: ArrayList::new(0),
        data_labels: ArrayList::new(0),
        string_count: 0,
        label_count: 0,
        import_symbols: ArrayList::new(0),
        import_slots: ArrayList::new(0),
        import_dlls: ArrayList::new(0),
        import_functions: ArrayList::new(0),
        text_ptr_fixups: ArrayList::new(0),
        types: [],
        gc_runtime_emitted: false,
        gc_context_register: false
    }
}

# 登记对象引用偏移表到 `.rdata` 并返回标签；空表返回空串（表示无引用）。
# 同一组偏移复用同一标签，避免重复表数据。
micro x64_lower_reference_table(mut state: X64LowerState, offsets: [u32]) -> utf8 {
    if offsets.length() == 0 {
        return ""
    }
    let mut label: utf8 = "gc:refs"
    let mut index: usize = 0
    while index < offsets.length() {
        label = label ++ "_" ++ "{offsets⁅index⁆}"
        index = index + 1
    }
    let mut known: usize = 0
    while known < state.rdata_labels.length() {
        if state.rdata_labels⁅known⁆.name == label {
            return label
        }
        known = known + 1
    }
    let mut values: ArrayList<u64> = ArrayList::new(offsets.length())
    index = 0
    while index < offsets.length() {
        values.push(offsets⁅index⁆ as u64)
        index = index + 1
    }
    x64_lower_add_rdata_qwords(state, label, values.to_array())
    return label
}

# 数组类型 `[T]` 的元素是否为托管引用。
micro x64_lower_array_element_is_reference(ty: utf8) -> bool {
    let text: utf8 = ty.trim()
    if text.starts_with("[") && text.ends_with("]") && text.length() >= 3 {
        return mir_type_is_reference(text.slice(1, text.length() - 2).trim())
    }
    return false
}

# 元组类型 `(T1, T2, ...)` 的引用元素偏移（元素槽从 16 字节头之后开始）。
micro x64_lower_tuple_reference_offsets(ty: utf8) -> [u32] {
    let text: utf8 = ty.trim()
    let mut result: ArrayList<u32> = ArrayList::new(0)
    if !(text.starts_with("(") && text.ends_with(")") && text.length() >= 3) {
        return result.to_array()
    }
    let inner: utf8 = text.slice(1, text.length() - 2)
    let mut depth: i32 = 0
    let mut start: usize = 0
    let mut element_index: usize = 0
    let mut index: usize = 0
    while index <= inner.length() {
        let at_end: bool = index == inner.length()
        let ch: utf8 = if at_end { "" } else { inner.slice(index, 1) }
        if ch == "(" || ch == "[" || ch == "<" {
            depth = depth + 1
        }
        else if ch == ")" || ch == "]" || ch == ">" {
            if depth > 0 {
                depth = depth - 1
            }
        }
        if at_end || (ch == "," && depth == 0) {
            let part: utf8 = inner.slice(start, index - start).trim()
            if mir_type_is_reference(part) {
                result.push((16 + element_index * 8) as u32)
            }
            element_index = element_index + 1
            start = index + 1
        }
        index = index + 1
    }
    return result.to_array()
}

# 在 `.rdata` 追加 qword 序列并登记标签：用于托管堆引用偏移表等只读描述数据。
micro x64_lower_add_rdata_qwords(mut state: X64LowerState, label: utf8, values: [u64]) -> unit {
    let offset: u32 = state.rdata.length() as u32
    x64_set_label(state.rdata_labels, label, offset)
    let mut index: usize = 0
    while index < values.length() {
        let mut current: u64 = values⁅index⁆
        let mut byte_index: usize = 0
        while byte_index < 8 {
            state.rdata.push((current & (0xFF as u64)) as u8)
            current = current >> 8
            byte_index = byte_index + 1
        }
        index = index + 1
    }
}

# 在可写 `.data` 节追加零初始化字节区并登记标签（幂等）；返回节内偏移。
micro x64_lower_add_data_bytes(mut state: X64LowerState, label: utf8, bytes: u32) -> u32 {
    let mut known: usize = 0
    while known < state.data_labels.length() {
        if state.data_labels⁅known⁆.name == label {
            return state.data_labels⁅known⁆.offset
        }
        known = known + 1
    }
    let offset: u32 = state.data.length() as u32
    x64_set_label(state.data_labels, label, offset)
    let mut index: usize = 0
    while index < bytes as usize {
        state.data.push(0 as u8)
        index = index + 1
    }
    return offset
}

# 在可写 `.data` 节追加 8 字节零初始化全局槽并返回其节内偏移。
# 同名槽幂等复用，避免同一全局句柄被重复分配。
micro x64_lower_add_data_slot(mut state: X64LowerState, label: utf8) -> u32 {
    let mut known: usize = 0
    while known < state.data_labels.length() {
        if state.data_labels⁅known⁆.name == label {
            return state.data_labels⁅known⁆.offset
        }
        known = known + 1
    }
    let offset: u32 = state.data.length() as u32
    x64_set_label(state.data_labels, label, offset)
    let mut index: usize = 0
    while index < 8 {
        state.data.push(0 as u8)
        index = index + 1
    }
    return offset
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

# 收集与 locals 槽位对齐的局部类型；未知类型留空，由根槽收集按保守规则处理。
micro x64_lower_collect_local_types(function: MirFunction, locals: [utf8]) -> [utf8] {
    let mut types: ArrayList<utf8> = ArrayList::new(locals.length())
    let mut fill: usize = 0
    while fill < locals.length() {
        types.push("")
        fill = fill + 1
    }
    let mut array: [utf8] = types.to_array()
    let mut param_index: usize = 0
    while param_index < function.params.length() {
        let name: utf8 = function.params⁅param_index⁆.name
        let index: i32 = x64_lower_local_index(locals, name)
        if index >= 0 && array⁅index as usize⁆.length() == 0 {
            array⁅index as usize⁆ = function.params⁅param_index⁆.ty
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
                    let index: i32 = x64_lower_local_index(locals, name)
                    if index >= 0 && array⁅index as usize⁆.length() == 0 {
                        array⁅index as usize⁆ = ty
                    }
                case StoreLocal { name, value, ty }:
                    let index: i32 = x64_lower_local_index(locals, name)
                    if index >= 0 && array⁅index as usize⁆.length() == 0 {
                        array⁅index as usize⁆ = ty
                    }
                else:
                    ()
            }
            instruction_index = instruction_index + 1
        }
        block_index = block_index + 1
    }
    return array
}

# 函数根槽的栈偏移表：局部引用槽在前，SSA 引用槽在后，索引即根帧槽号。
micro x64_lower_collect_root_offsets(
    local_types: [utf8],
    value_types: [utf8],
    local_count: usize,
    base: u32
) -> [i32] {
    let mut offsets: ArrayList<i32> = ArrayList::new(0)
    let mut local_index: usize = 0
    while local_index < local_types.length() {
        if x64_lower_type_may_track(local_types⁅local_index⁆) {
            offsets.push(base as i32 + ((local_index * 8) as i32))
        }
        local_index = local_index + 1
    }
    let mut value_index: usize = 0
    while value_index < value_types.length() {
        if x64_lower_type_may_track(value_types⁅value_index⁆) {
            offsets.push(x64_lower_value_offset(value_index as u32, local_count, base))
        }
        value_index = value_index + 1
    }
    return offsets.to_array()
}

# 在根槽偏移表中查找目标栈偏移对应的根槽号；未登记返回 -1。
micro x64_lower_root_slot_index(offsets: [i32], target: i32) -> i32 {
    let mut index: usize = 0
    while index < offsets.length() {
        if offsets⁅index⁆ == target {
            return index as i32
        }
        index = index + 1
    }
    return -1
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

