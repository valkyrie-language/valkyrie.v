namespace nyar.language.native.mir;

using nyar.language.native.mir;
using nyar.language.valkyrie.mir;

using std.data.text.valkyrie.{ValkyrieSpan, ValkyrieAttribute};
using std.data.binary.x64.{EncodedModule, TextRelative, x64_apply_fixups, x64_label_offset, LabelId};
using nyar.emitter.native.abi.{Win64};

# V 侧 MIR → x86-64 首个可运行子集合同：常量返回、栈槽、内部调用与错误闭合。

micro x64_lower_test_span() -> ValkyrieSpan {
    return ValkyrieSpan { start: 0, stop: 0 }
}

micro x64_lower_test_expect(actual: [u8], expected: [u8]) -> unit {
    if actual.length() != expected.length() {
        panic("x86-64 降低字节长度不符")
    }
    let mut index: usize = 0
    while index < actual.length() {
        if actual⁅index⁆ != expected⁅index⁆ {
            panic("x86-64 降低字节不符")
        }
        index = index + 1
    }
}

micro x64_lower_test_has_label(encoded: EncodedModule, id: LabelId) -> bool {
    return x64_label_offset(encoded.labels, id) >= 0
}

[test]
micro test_x64_lower_constant_return() -> unit {
    let span: ValkyrieSpan = x64_lower_test_span()
    let function: MirFunction = MirFunction {
        declaration: 0,
        symbol: "f",
        name: "f",
        package_name: "test",
        namespace_name: "",
        params: [],
        return_type: "i64",
        entry_block: 0,
        blocks: [
            MirBlock {
                id: 0,
                label: "entry",
                instructions: [
                    MirInstruction {
                        result: 0,
                        ty: "i64",
                        kind: ConstInt { value: "42" },
                        span: span
                    }
                ],
                terminator: Return { value: 0 },
                span: span
            }
        ],
        value_count: 1,
        is_exported: false,
        attributes: []
    }
    let module: MirModule = MirModule {
        package_name: "test",
        name: "test",
        namespace_name: "",
        imports: [],
        functions: [function],
        types: []
    }
    let state: X64LowerState = x64_lower_state()
    match mir_lower_module_into(state, module, Win64) {
        case Fail(error):
            panic("常量返回降低不应失败")
        case Fine(_):
            ()
    }
    let target: X64FunctionLookup = x64_lower_declared_function_id(state, 0)
    if !target.found {
        panic("缺少函数目标身份")
    }
    let function_label: LabelId = x64_lower_function_label(state, target.function)
    match x64_lower_finish(state) {
        case Fine(lowered):
            let encoded: EncodedModule = lowered.encoded
            x64_lower_test_expect(encoded.text, [
                0x48, 0x83, 0xEC, 0x28,
                0x48, 0xB8, 0x2A, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
                0x48, 0x89, 0x84, 0x24, 0x20, 0x00, 0x00, 0x00,
                0x48, 0x8B, 0x84, 0x24, 0x20, 0x00, 0x00, 0x00,
                0x48, 0x83, 0xC4, 0x28,
                0xC3
            ])
            if !x64_lower_test_has_label(encoded, function_label) {
                panic("缺少函数标签")
            }
        case Fail(error):
            panic("常量返回编码不应失败")
    }
}

[test]
micro test_x64_lower_dispatches_to_declared_entry_block_when_blocks_are_reordered() -> unit {
    let span: ValkyrieSpan = x64_lower_test_span()
    let function: MirFunction = MirFunction {
        declaration: 0,
        symbol: "entry_order",
        name: "entry_order",
        package_name: "test",
        namespace_name: "",
        params: [],
        return_type: "i64",
        entry_block: 1,
        blocks: [
            MirBlock {
                id: 0,
                label: "not_entry",
                instructions: [
                    MirInstruction { result: 0, ty: "i64", kind: ConstInt { value: "7" }, span: span }
                ],
                terminator: Return { value: 0 },
                span: span
            },
            MirBlock {
                id: 1,
                label: "entry",
                instructions: [
                    MirInstruction { result: 1, ty: "i64", kind: ConstInt { value: "42" }, span: span }
                ],
                terminator: Return { value: 1 },
                span: span
            }
        ],
        value_count: 2,
        is_exported: false,
        attributes: []
    }
    let module: MirModule = MirModule {
        package_name: "test",
        name: "test",
        namespace_name: "",
        imports: [],
        functions: [function],
        types: []
    }
    let state: X64LowerState = x64_lower_state()
    match mir_lower_module_into(state, module, Win64) {
        case Fail(error):
            panic("乱序 MIR 入口块应成功降低")
        case Fine(_):
            ()
    }
    let target: X64FunctionLookup = x64_lower_declared_function_id(state, 0)
    if !target.found {
        panic("缺少函数目标身份")
    }
    let entry_label: LabelId = x64_lower_block_label(state, target.function, block_id(1 as u32))
    let non_entry_label: LabelId = x64_lower_block_label(state, target.function, block_id(0 as u32))
    match x64_lower_finish(state) {
        case Fine(lowered):
            let encoded: EncodedModule = lowered.encoded
            let entry_offset: i32 = x64_label_offset(encoded.labels, entry_label)
            let non_entry_offset: i32 = x64_label_offset(encoded.labels, non_entry_label)
            if entry_offset < 0 || non_entry_offset < 0 {
                panic("乱序 MIR 块必须保留两个基本块标签")
            }
            if encoded.fixups.length() == 0 {
                panic("函数入口必须跳转到声明的 entry_block")
            }
            let mut found_entry_jump: bool = false
            let mut fixup_index: usize = 0
            while fixup_index < encoded.fixups.length() {
                match encoded.fixups⁅fixup_index⁆.kind {
                    case TextRelative { label }:
                        if label.value == entry_label.value {
                            found_entry_jump = true
                        }
                    else:
                        ()
                }
                fixup_index = fixup_index + 1
            }
            if !found_entry_jump {
                panic("函数序言必须以 rel32 跳到声明的入口块，而不是数组首块")
            }
        case Fail(error):
            panic("乱序 MIR 入口块编码不应失败")
    }
}

[test]
micro test_x64_lower_internal_call_records_fixup() -> unit {
    let span: ValkyrieSpan = x64_lower_test_span()
    let helper: MirFunction = MirFunction {
        declaration: 0,
        symbol: "helper",
        name: "helper",
        package_name: "test",
        namespace_name: "",
        params: [
            MirParam { name: "a", ty: "i64", is_mutable: false, is_self: false }
        ],
        return_type: "i64",
        entry_block: 0,
        blocks: [
            MirBlock {
                id: 0,
                label: "entry",
                instructions: [
                    MirInstruction {
                        result: 0,
                        ty: "i64",
                        kind: LoadLocal { name: "a", ty: "i64" },
                        span: span
                    }
                ],
                terminator: Return { value: 0 },
                span: span
            }
        ],
        value_count: 1,
        is_exported: false,
        attributes: []
    }
    let main_function: MirFunction = MirFunction {
        declaration: 1,
        symbol: "main",
        name: "main",
        package_name: "test",
        namespace_name: "",
        params: [],
        return_type: "i64",
        entry_block: 0,
        blocks: [
            MirBlock {
                id: 0,
                label: "entry",
                instructions: [
                    MirInstruction {
                        result: 0,
                        ty: "i64",
                        kind: ConstInt { value: "42" },
                        span: span
                    },
                    MirInstruction {
                        result: 1,
                        ty: "i64",
                        kind: Call { declaration: 0, arguments: [0], provider: NoProvider },
                        span: span
                    }
                ],
                terminator: Return { value: 1 },
                span: span
            }
        ],
        value_count: 2,
        is_exported: false,
        attributes: []
    }
    let module: MirModule = MirModule {
        package_name: "test",
        name: "test",
        namespace_name: "",
        imports: [],
        functions: [helper, main_function],
        types: []
    }
    match mir_lower_module_x64(module, Win64) {
        case Fine(encoded):
            if encoded.labels.length() < 2 {
                panic("缺少函数标签")
            }
            if encoded.fixups.length() != 1 {
                panic("内部调用应记录一个 rel32 fixup")
            }
            match x64_apply_fixups(encoded, 0x1000 as u32, [], 0 as u32, [], 0 as u32, []) {
                case Fine(text):
                    if text.length() == 0 {
                        panic("回填后的 text 不得为空")
                    }
                case Fail(error):
                    panic("内部调用 rel32 回填不应失败")
            }
        case Fail(error):
            panic("内部调用降低不应失败")
    }
}

[test]
micro test_x64_lower_string_constant_interns_rdata() -> unit {
    let span: ValkyrieSpan = x64_lower_test_span()
    let function: MirFunction = MirFunction {
        declaration: 0,
        symbol: "greeting",
        name: "greeting",
        package_name: "test",
        namespace_name: "",
        params: [],
        return_type: "utf8",
        entry_block: 0,
        blocks: [
            MirBlock {
                id: 0,
                label: "entry",
                instructions: [
                    MirInstruction {
                        result: 0,
                        ty: "utf8",
                        kind: ConstString { value: "hi" },
                        span: span
                    }
                ],
                terminator: Return { value: 0 },
                span: span
            }
        ],
        value_count: 1,
        is_exported: false,
        attributes: []
    }
    let module: MirModule = MirModule {
        package_name: "test",
        name: "test",
        namespace_name: "",
        imports: [],
        functions: [function],
        types: []
    }
    match mir_lower_module_x64_full(module, Win64) {
        case Fine(lowered):
            if lowered.rdata.length() != 0 || lowered.rdata_labels.length() != 0 {
                panic("字符串字面量应在运行时构造 Utf8Text 对象，不再写入静态描述符")
            }
            if lowered.encoded.fixups.length() != 0 {
                panic("运行时字符串构造不应依赖 rdata 重定位")
            }
            if lowered.encoded.text.length() == 0 {
                panic("字符串常量降低应产生机器码")
            }
            if lowered.imports.length() < 2 {
                panic("字符串对象与数组分配应登记堆分配导入")
            }
        case Fail(error):
            panic("字符串常量降低不应失败")
    }
}

[test]
micro test_x64_lower_bitwise_binary_succeeds() -> unit {
    let span: ValkyrieSpan = x64_lower_test_span()
    let function: MirFunction = MirFunction {
        declaration: 0,
        symbol: "bits",
        name: "bits",
        package_name: "test",
        namespace_name: "",
        params: [
            MirParam { name: "a", ty: "i64", is_mutable: false, is_self: false },
            MirParam { name: "b", ty: "i64", is_mutable: false, is_self: false }
        ],
        return_type: "i64",
        entry_block: 0,
        blocks: [
            MirBlock {
                id: 0,
                label: "entry",
                instructions: [
                    MirInstruction {
                        result: 0,
                        ty: "i64",
                        kind: LoadLocal { name: "a", ty: "i64" },
                        span: span
                    },
                    MirInstruction {
                        result: 1,
                        ty: "i64",
                        kind: LoadLocal { name: "b", ty: "i64" },
                        span: span
                    },
                    MirInstruction {
                        result: 2,
                        ty: "i64",
                        kind: Binary { op: BitAnd, left: 0, right: 1 },
                        span: span
                    },
                    MirInstruction {
                        result: 3,
                        ty: "i64",
                        kind: Binary { op: ShiftLeft, left: 2, right: 1 },
                        span: span
                    }
                ],
                terminator: Return { value: 3 },
                span: span
            }
        ],
        value_count: 4,
        is_exported: false,
        attributes: []
    }
    let module: MirModule = MirModule {
        package_name: "test",
        name: "test",
        namespace_name: "",
        imports: [],
        functions: [function],
        types: []
    }
    match mir_lower_module_x64(module, Win64) {
        case Fine(encoded):
            if encoded.text.length() == 0 {
                panic("位运算降低不得产生空 text")
            }
            if encoded.fixups.length() != 0 {
                panic("无调用时不应产生 fixup")
            }
        case Fail(error):
            panic("位运算与移位降低不应失败")
    }
}

[test]
micro test_x64_lower_stack_arguments_win64() -> unit {
    let span: ValkyrieSpan = x64_lower_test_span()
    let helper: MirFunction = MirFunction {
        declaration: 0,
        symbol: "take_five",
        name: "take_five",
        package_name: "test",
        namespace_name: "",
        params: [
            MirParam { name: "a", ty: "i64", is_mutable: false, is_self: false },
            MirParam { name: "b", ty: "i64", is_mutable: false, is_self: false },
            MirParam { name: "c", ty: "i64", is_mutable: false, is_self: false },
            MirParam { name: "d", ty: "i64", is_mutable: false, is_self: false },
            MirParam { name: "e", ty: "i64", is_mutable: false, is_self: false }
        ],
        return_type: "i64",
        entry_block: 0,
        blocks: [
            MirBlock {
                id: 0,
                label: "entry",
                instructions: [
                    MirInstruction {
                        result: 0,
                        ty: "i64",
                        kind: LoadLocal { name: "e", ty: "i64" },
                        span: span
                    }
                ],
                terminator: Return { value: 0 },
                span: span
            }
        ],
        value_count: 1,
        is_exported: false,
        attributes: []
    }
    let caller: MirFunction = MirFunction {
        declaration: 1,
        symbol: "caller",
        name: "caller",
        package_name: "test",
        namespace_name: "",
        params: [],
        return_type: "i64",
        entry_block: 0,
        blocks: [
            MirBlock {
                id: 0,
                label: "entry",
                instructions: [
                    MirInstruction { result: 0, ty: "i64", kind: ConstInt { value: "1" }, span: span },
                    MirInstruction { result: 1, ty: "i64", kind: ConstInt { value: "2" }, span: span },
                    MirInstruction { result: 2, ty: "i64", kind: ConstInt { value: "3" }, span: span },
                    MirInstruction { result: 3, ty: "i64", kind: ConstInt { value: "4" }, span: span },
                    MirInstruction { result: 4, ty: "i64", kind: ConstInt { value: "5" }, span: span },
                    MirInstruction {
                        result: 5,
                        ty: "i64",
                        kind: Call { declaration: 0, arguments: [0, 1, 2, 3, 4], provider: NoProvider },
                        span: span
                    }
                ],
                terminator: Return { value: 5 },
                span: span
            }
        ],
        value_count: 6,
        is_exported: false,
        attributes: []
    }
    let module: MirModule = MirModule {
        package_name: "test",
        name: "test",
        namespace_name: "",
        imports: [],
        functions: [helper, caller],
        types: []
    }
    match mir_lower_module_x64(module, Win64) {
        case Fine(encoded):
            if encoded.text.length() == 0 || encoded.fixups.length() != 1 {
                panic("五参数调用应成功降低并记录一个调用 fixup")
            }
        case Fail(error):
            panic("Win64 栈参数降低不应失败")
    }
}

[test]
micro test_x64_lower_rejects_unsupported_instruction() -> unit {
    let span: ValkyrieSpan = x64_lower_test_span()
    let function: MirFunction = MirFunction {
        declaration: 0,
        symbol: "unsupported",
        name: "unsupported",
        package_name: "test",
        namespace_name: "",
        params: [],
        return_type: "i64",
        entry_block: 0,
        blocks: [
            MirBlock {
                id: 0,
                label: "entry",
                instructions: [
                    MirInstruction {
                        result: 0,
                        ty: "i64",
                        kind: FieldGet { object: 0, field: "x" },
                        span: span
                    }
                ],
                terminator: Return { value: 0 },
                span: span
            }
        ],
        value_count: 1,
        is_exported: false,
        attributes: []
    }
    let module: MirModule = MirModule {
        package_name: "test",
        name: "test",
        namespace_name: "",
        imports: [],
        functions: [function],
        types: []
    }
    match mir_lower_module_x64(module, Win64) {
        case Fine(encoded):
            panic("未覆盖的 MIR 指令必须失败")
        case Fail(error):
            ()
    }
}

[test]
micro test_x64_lower_external_call_uses_import_slot() -> unit {
    let span: ValkyrieSpan = x64_lower_test_span()
    let external_declaration: MirFunction = MirFunction {
        declaration: 0,
        symbol: "native.get_pid",
        name: "get_pid",
        package_name: "test",
        namespace_name: "",
        params: [],
        return_type: "u32",
        entry_block: 0,
        blocks: [],
        value_count: 0,
        is_exported: false,
        attributes: [
            ValkyrieAttribute {
                name: "c",
                arguments: ["kernel32", "GetCurrentProcessId"],
                span: span
            }
        ]
    }
    let caller: MirFunction = MirFunction {
        declaration: 1,
        symbol: "call_pid",
        name: "call_pid",
        package_name: "test",
        namespace_name: "",
        params: [],
        return_type: "u32",
        entry_block: 0,
        blocks: [
            MirBlock {
                id: 0,
                label: "entry",
                instructions: [
                    MirInstruction {
                        result: 0,
                        ty: "u32",
                        kind: Call { declaration: 0, arguments: [], provider: NoProvider },
                        span: span
                    }
                ],
                terminator: Return { value: 0 },
                span: span
            }
        ],
        value_count: 1,
        is_exported: false,
        attributes: []
    }
    let module: MirModule = MirModule {
        package_name: "test",
        name: "test",
        namespace_name: "",
        imports: [],
        functions: [external_declaration, caller],
        types: []
    }
    match mir_lower_module_x64_full(module, Win64) {
        case Fine(lowered):
            if lowered.imports.length() != 1 {
                panic("外部函数调用应登记一个导入项")
            }
            if lowered.imports⁅0⁆.dll != "kernel32" || lowered.imports⁅0⁆.function != "GetCurrentProcessId" {
                panic("导入项应来自 [c] 属性")
            }
            let mut found_call_import: bool = false
            let mut byte_index: usize = 0
            while byte_index + 1 < lowered.encoded.text.length() {
                if lowered.encoded.text⁅byte_index⁆ == 0xFF && lowered.encoded.text⁅byte_index + 1⁆ == 0x15 {
                    found_call_import = true
                    break
                }
                byte_index = byte_index + 1
            }
            if !found_call_import {
                panic("外部调用应编码为 FF 15 间接调用")
            }
            if lowered.encoded.fixups.length() != 1 {
                panic("外部调用应记录一个导入槽 fixup")
            }
        case Fail(error):
            panic("外部函数调用不应降低失败")
    }
}

[test]
micro test_x64_lower_deduplicates_same_provider_without_losing_symbol_slots() -> unit {
    let span: ValkyrieSpan = x64_lower_test_span()
    let first: MirFunction = MirFunction {
        declaration: 0,
        symbol: "native.first",
        name: "first",
        package_name: "test",
        namespace_name: "",
        params: [],
        return_type: "u32",
        entry_block: 0,
        blocks: [],
        value_count: 0,
        is_exported: false,
        attributes: [ValkyrieAttribute {
            name: "c", arguments: ["kernel32", "GetCurrentProcessId"], span: span
        }]
    }
    let second: MirFunction = MirFunction {
        declaration: 1,
        symbol: "native.second",
        name: "second",
        package_name: "test",
        namespace_name: "",
        params: [],
        return_type: "u32",
        entry_block: 0,
        blocks: [],
        value_count: 0,
        is_exported: false,
        attributes: [ValkyrieAttribute {
            name: "c", arguments: ["kernel32", "GetCurrentProcessId"], span: span
        }]
    }
    let root: MirFunction = MirFunction {
        declaration: 2,
        symbol: "root",
        name: "root",
        package_name: "test",
        namespace_name: "",
        params: [],
        return_type: "u32",
        entry_block: 0,
        blocks: [MirBlock {
            id: 0,
            label: "entry",
            instructions: [
                MirInstruction {
                    result: 0, ty: "u32",
                    kind: Call { declaration: 0, arguments: [], provider: NoProvider },
                    span: span
                },
                MirInstruction {
                    result: 1, ty: "u32",
                    kind: Call { declaration: 1, arguments: [], provider: NoProvider },
                    span: span
                }
            ],
            terminator: Return { value: 1 },
            span: span
        }],
        value_count: 2,
        is_exported: true,
        attributes: []
    }
    let module: MirModule = MirModule {
        package_name: "test", name: "test", namespace_name: "", imports: [],
        functions: [first, second, root], types: []
    }
    match mir_lower_module_x64_full(module, Win64) {
        case Fine(lowered):
            if lowered.imports.length() != 1 || lowered.encoded.fixups.length() != 2 {
                panic("同一 provider 的两个符号应共用一个导入且保留两处调用")
            }
            let mut fixup_index: usize = 0
            while fixup_index < lowered.encoded.fixups.length() {
                match lowered.encoded.fixups⁅fixup_index⁆.kind {
                    case ImportSlot { slot }:
                        if slot != 0 {
                            panic("两处同 provider 调用应引用同一导入槽")
                        }
                    else:
                        panic("provider 调用应产生导入槽 fixup")
                }
                fixup_index = fixup_index + 1
            }
        case Fail(error):
            panic("同一 provider 的两个符号应降低成功")
    }
}

[test]
micro test_x64_lower_same_display_name_instances_call_distinct_function_labels() -> unit {
    let span: ValkyrieSpan = x64_lower_test_span()
    let first: MirFunction = MirFunction {
        declaration: 0,
        symbol: "generic.same",
        name: "same",
        package_name: "test",
        namespace_name: "",
        params: [],
        return_type: "i64",
        entry_block: 0,
        blocks: [MirBlock {
            id: 0,
            label: "entry",
            instructions: [MirInstruction {
                result: 0, ty: "i64",
                kind: ConstInt { value: "1" },
                span: span
            }],
            terminator: Return { value: 0 },
            span: span
        }],
        value_count: 1,
        is_exported: false,
        attributes: []
    }
    let second: MirFunction = MirFunction {
        declaration: 1,
        symbol: "generic.same",
        name: "same",
        package_name: "test",
        namespace_name: "",
        params: [],
        return_type: "i64",
        entry_block: 0,
        blocks: [MirBlock {
            id: 0,
            label: "entry",
            instructions: [MirInstruction {
                result: 0, ty: "i64",
                kind: ConstInt { value: "2" },
                span: span
            }],
            terminator: Return { value: 0 },
            span: span
        }],
        value_count: 1,
        is_exported: false,
        attributes: []
    }
    let root: MirFunction = MirFunction {
        declaration: 2,
        symbol: "main",
        name: "main",
        package_name: "test",
        namespace_name: "",
        params: [],
        return_type: "i64",
        entry_block: 0,
        blocks: [MirBlock {
            id: 0,
            label: "entry",
            instructions: [
                MirInstruction {
                    result: 0, ty: "i64",
                    kind: Call { declaration: 0, arguments: [], provider: NoProvider },
                    span: span
                },
                MirInstruction {
                    result: 1, ty: "i64",
                    kind: Call { declaration: 1, arguments: [], provider: NoProvider },
                    span: span
                }
            ],
            terminator: Return { value: 1 },
            span: span
        }],
        value_count: 2,
        is_exported: true,
        attributes: []
    }
    let module: MirModule = MirModule {
        package_name: "test", name: "test", namespace_name: "", imports: [],
        functions: [first, second, root], types: []
    }
    let state: X64LowerState = x64_lower_state()
    match mir_lower_module_into(state, module, Win64) {
        case Fail(error):
            panic("同显示名泛型实例调用不应降低失败")
        case Fine(_):
            ()
    }
    let first_target: X64FunctionLookup = x64_lower_declared_function_id(state, 0)
    let second_target: X64FunctionLookup = x64_lower_declared_function_id(state, 1)
    if !first_target.found || !second_target.found {
        panic("两个泛型实例都应拥有函数身份")
    }
    let first_label: LabelId = x64_lower_function_label(state, first_target.function)
    let second_label: LabelId = x64_lower_function_label(state, second_target.function)
    if first_label.value == second_label.value {
        panic("同显示名不同实例不得共用同一机器标签")
    }
    match x64_lower_finish(state) {
        case Fine(lowered):
            let first_offset: i32 = x64_label_offset(lowered.encoded.labels, first_label)
            let second_offset: i32 = x64_label_offset(lowered.encoded.labels, second_label)
            if first_offset < 0 || second_offset < 0 || first_offset == second_offset {
                panic("两个泛型实例必须回填到不同函数入口")
            }
            let mut found_first: bool = false
            let mut found_second: bool = false
            let mut fixup_index: usize = 0
            while fixup_index < lowered.encoded.fixups.length() {
                match lowered.encoded.fixups⁅fixup_index⁆.kind {
                    case TextRelative { label }:
                        if label.value == first_label.value {
                            found_first = true
                        }
                        if label.value == second_label.value {
                            found_second = true
                        }
                    else:
                        ()
                }
                fixup_index = fixup_index + 1
            }
            if !found_first || !found_second {
                panic("根函数的两处调用必须分别绑定到对应实例标签")
            }
        case Fail(error):
            panic("同显示名泛型实例编码不应失败")
    }
}

[test]
micro test_x64_lower_keeps_distinct_providers_in_distinct_slots() -> unit {
    let state: X64LowerState = x64_lower_state()
    let first_slot: usize = state.imports.ensure("native.first", "kernel32.dll", "GetCurrentProcessId")
    let second_slot: usize = state.imports.ensure("native.second", "kernel32.dll", "GetCurrentThreadId")
    if first_slot != 0 || second_slot != 1 || state.imports.count() != 2 {
        panic("不同 DLL export 必须保留独立导入槽")
    }
    if state.imports.slot("native.first") != 0 || state.imports.slot("native.second") != 1 {
        panic("每个 MIR symbol 必须映射到自己的 provider slot")
    }
}
