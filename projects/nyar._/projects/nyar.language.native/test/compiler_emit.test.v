namespace nyar.language.native;

using nyar.language.native;
using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;

using std.data.digest.{digest_hex_text, digest_sha256};
using std.data.text.valkyrie.{ValkyrieSpan};
using nyar.emitter.native.abi.{Win64};

# V 侧编译发射合同：MIR → x86-64 → PE32+ 制品字节的端到端接线。

micro compiler_emit_test_span() -> ValkyrieSpan {
    return ValkyrieSpan { start: 0, stop: 0 }
}

micro compiler_emit_test_u16(bytes: [u8], offset: usize) -> u16 {
    let b0: u16 = bytes⁅offset⁆ as u16
    let b1: u16 = bytes⁅offset + 1⁆ as u16
    return b0 | (b1 << 8)
}

micro compiler_emit_test_contains(haystack: [u8], needle: utf8) -> bool {
    let pattern: [u8] = needle.bytes()
    if pattern.length() == 0 || pattern.length() > haystack.length() {
        return false
    }
    let mut start: usize = 0
    while start + pattern.length() <= haystack.length() {
        let mut matched: bool = true
        let mut index: usize = 0
        while index < pattern.length() {
            if haystack⁅start + index⁆ != pattern⁅index⁆ {
                matched = false
                break
            }
            index = index + 1
        }
        if matched {
            return true
        }
        start = start + 1
    }
    return false
}

micro compiler_emit_test_module(exported: bool) -> MirModule {
    let span: ValkyrieSpan = compiler_emit_test_span()
    let function: MirFunction = MirFunction {
        declaration: 0,
        symbol: "answer",
        name: "answer",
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
        is_exported: exported,
        attributes: []
    }
    return MirModule {
        package_name: "test",
        name: "test",
        namespace_name: "",
        imports: [],
        functions: [function],
        types: []
    }
}

[test]
micro test_compiler_emit_x64_dll_exports_symbol() -> unit {
    let module: MirModule = compiler_emit_test_module(true)
    match valkyrie_emit_x64_dll(module, Win64, "probe.dll", []) {
        case Fine(image):
            if image.exports.length() != 1 || image.exports⁅0⁆ != "answer" {
                panic("导出符号清单不符")
            }
            if image.bytes⁅0⁆ != 77 || image.bytes⁅1⁆ != 90 {
                panic("PE DOS 魔数不符")
            }
            if compiler_emit_test_u16(image.bytes, 0x40 + 6) != 2 {
                panic("应写出 .text 与 .edata 两节")
            }
            if !compiler_emit_test_contains(image.bytes, "probe.dll") {
                panic("PE 中缺少模块名")
            }
            if !compiler_emit_test_contains(image.bytes, "answer") {
                panic("PE 中缺少导出名")
            }
        case Fail(error):
            panic("MIR 发射 DLL 不应失败")
    }
}

[test]
micro test_compile_project_windows_target_emits_artifact() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "emit_probe",
        path: "emit_probe.v",
        source: "[export] micro answer() -> i64 \{ return 42 \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project("x86_64-pc-windows-msvc", [unit])
    if !result.success {
        panic("Windows x86-64 目标应完成发射")
    }
    if result.artifact.length() == 0 || result.artifact⁅0⁆ != 77 || result.artifact⁅1⁆ != 90 {
        panic("发射制品应为 PE 字节")
    }
}

[test]
micro test_compile_project_emits_string_constant() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "emit_probe",
        path: "emit_probe.v",
        source: """[export] micro greeting() -> utf8 \{ return \"hi\" \}\n"""
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project("x86_64-pc-windows-msvc", [unit])
    if !result.success {
        panic("字符串常量应完成发射")
    }
    if !compiler_emit_test_contains(result.artifact, "hi") {
        panic("制品应包含字符串字面量字节")
    }
}

[test]
micro test_compile_project_emits_string_concat() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "emit_probe",
        path: "emit_probe.v",
        source: """[export] micro greeting() -> utf8 \{ return \"a\" ++ \"b\" \}\n"""
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project("x86_64-pc-windows-msvc", [unit])
    if !result.success {
        panic("字符串拼接应完成发射")
    }
    if !compiler_emit_test_contains(result.artifact, "HeapAlloc") {
        panic("字符串拼接应通过进程堆分配新 Utf8Text 对象")
    }
}

[test]
micro test_compile_project_reports_missing_entry() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "emit_probe",
        path: "emit_probe.v",
        source: "micro hidden() -> i64 \{ return 1 \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project("x86_64-pc-windows-msvc", [unit])
    if result.success {
        panic("没有导出入口时发射必须失败")
    }
    if result.error.code != "valkyrie.emit.no_entry" {
        panic("缺少导出入口应携带 valkyrie.emit.no_entry")
    }
}

[test]
micro test_compile_project_emits_native_import() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "emit_probe",
        path: "emit_probe.v",
        source: """[c(\"kernel32.dll\", \"GetCurrentProcessId\")]\nmicro native_pid() -> u32\n[export]\nmicro answer() -> u32 \{ return native_pid() \}\n"""
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project("x86_64-pc-windows-msvc", [unit])
    if !result.success {
        panic("外部原生函数调用应完成发射")
    }
    if !compiler_emit_test_contains(result.artifact, "GetCurrentProcessId") {
        panic("制品应包含导入函数名")
    }
    if !compiler_emit_test_contains(result.artifact, "kernel32.dll") {
        panic("制品应包含导入 DLL 名")
    }
}

[test]
micro test_compile_project_skips_unreachable_function_lowering() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "emit_probe",
        path: "emit_probe.v",
        source: "micro helper() -> i64 \{ return 42 \}\nmicro dead() -> f64 \{ return 1.5 \}\n[export]\nmicro answer() -> i64 \{ return helper() \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project("x86_64-pc-windows-msvc", [unit])
    if !result.success {
        panic("不可达函数不应阻断导出函数的原生降低")
    }
}

[test]
micro test_compile_project_omits_unused_external_import() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "emit_probe",
        path: "emit_probe.v",
        source: """[c(\"kernel32.dll\", \"GetCurrentProcessId\")]\nmicro unused_pid() -> u32\n[export]\nmicro answer() -> u32 \{ return 42 \}\n"""
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project("x86_64-pc-windows-msvc", [unit])
    if !result.success {
        panic("未引用的外部声明不应阻塞发射")
    }
    if compiler_emit_test_contains(result.artifact, "GetCurrentProcessId") {
        panic("未引用的外部声明不得进入导入表")
    }
}

[test]
micro test_compile_project_emits_node_addon_registration() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "[export]\nmicro answer() -> i64 \{ return 42 \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("Node-API 导出应完成发射")
    }
    if !compiler_emit_test_contains(result.artifact, "napi_register_module_v1") {
        panic("制品应导出 napi_register_module_v1")
    }
    if !compiler_emit_test_contains(result.artifact, "node.exe") {
        panic("制品应从 node.exe 导入 N-API 符号")
    }
    if !compiler_emit_test_contains(result.artifact, "napi_create_function") {
        panic("制品应导入 napi_create_function")
    }
    if !compiler_emit_test_contains(result.artifact, "napi_create_bigint_int64") {
        panic("整数返回应走 bigint 载体")
    }
    if !compiler_emit_test_contains(result.artifact, "answer") {
        panic("制品应包含导出函数名")
    }
}

[test]
micro test_compile_request_preserves_package_graph_root_and_product() -> unit {
    let dependency_source: utf8 = "namespace math;\n[export]\nmicro adjust(value: i64) -> i64 \{ return value + 35 \}\n"
    let root_source: utf8 = "namespace app;\nusing math.\{adjust\};\n[export]\nmicro ask(value: i64) -> i64 \{ return adjust(value) \}\n"
    let math: ValkyriePackageInput = ValkyriePackageInput {
        id: "packages/math",
        name: "math",
        directory: "packages/math",
        dependencies: [],
        units: [ValkyrieFrozenSource {
            path: "packages/math/source/adjust.v",
            relative_path: "source/adjust.v",
            sha256: digest_hex_text(digest_sha256(dependency_source.bytes())),
            source: dependency_source
        }]
    }
    let app: ValkyriePackageInput = ValkyriePackageInput {
        id: "packages/app",
        name: "sample",
        directory: "packages/app",
        dependencies: [ValkyriePackageDependency { local_name: "math", target_id: "packages/math" }],
        units: [ValkyrieFrozenSource {
            path: "packages/app/source/main.v",
            relative_path: "source/main.v",
            sha256: digest_hex_text(digest_sha256(root_source.bytes())),
            source: root_source
        }]
    }
    let result: ValkyrieCompileResult = compile_valkyrie_request(ValkyrieCompileRequest {
        root_package_id: "packages/app",
        product_name: "legion",
        target: "x86_64-pc-windows-msvc",
        host_abi: "node-api",
        preferred_entry: "",
        packages: [math, app],
        locale_bundle: [],
        stage_log: false
    })
    if !result.success {
        panic("具名双包 Node-API 请求应进入发射")
    }
    if !compiler_emit_test_contains(result.artifact, "legion.node") {
        panic("PE 模块名应取产品名，不应取依赖包名")
    }
    if result.exported_symbols.length() != 1 {
        panic("根包请求只应公开根包的函数")
    }
}

[test]
micro test_compile_request_rejects_undeclared_package_dependency() -> unit {
    let dependency_source: utf8 = "namespace math;\n[export]\nmicro adjust(value: i64) -> i64 \{ return value + 35 \}\n"
    let root_source: utf8 = "namespace app;\nusing math.\{adjust\};\n[export]\nmicro ask(value: i64) -> i64 \{ return adjust(value) \}\n"
    let math: ValkyriePackageInput = ValkyriePackageInput {
        id: "packages/math",
        name: "math",
        directory: "packages/math",
        dependencies: [],
        units: [ValkyrieFrozenSource {
            path: "packages/math/source/adjust.v",
            relative_path: "source/adjust.v",
            sha256: digest_hex_text(digest_sha256(dependency_source.bytes())),
            source: dependency_source
        }]
    }
    let app: ValkyriePackageInput = ValkyriePackageInput {
        id: "packages/app",
        name: "sample",
        directory: "packages/app",
        dependencies: [],
        units: [ValkyrieFrozenSource {
            path: "packages/app/source/main.v",
            relative_path: "source/main.v",
            sha256: digest_hex_text(digest_sha256(root_source.bytes())),
            source: root_source
        }]
    }
    let result: ValkyrieCompileResult = compile_valkyrie_request(ValkyrieCompileRequest {
        root_package_id: "packages/app",
        product_name: "legion",
        target: "x86_64-pc-windows-msvc",
        host_abi: "node-api",
        preferred_entry: "",
        packages: [math, app],
        locale_bundle: [],
        stage_log: false
    })
    if result.success {
        panic("undeclared package dependency must not resolve cross package symbol")
    }
    if result.error.code != "valkyrie.bind.missing_dependency" {
        panic("undeclared package dependency must fail at bind import validation: " ++ result.error.code)
    }
}

[test]
micro test_compile_request_rejects_transitive_package_import() -> unit {
    let math_source: utf8 = "namespace math;\n[export]\nmicro adjust(value: i64) -> i64 \{ return value + 35 \}\n"
    let middle_source: utf8 = "namespace middle;\nmicro identity(value: i64) -> i64 \{ return value \}\n"
    let root_source: utf8 = "namespace app;\nusing math.\{adjust\};\n[export]\nmicro ask(value: i64) -> i64 \{ return adjust(value) \}\n"
    let math: ValkyriePackageInput = ValkyriePackageInput {
        id: "packages/math",
        name: "math",
        directory: "packages/math",
        dependencies: [],
        units: [ValkyrieFrozenSource {
            path: "packages/math/source/adjust.v",
            relative_path: "source/adjust.v",
            sha256: digest_hex_text(digest_sha256(math_source.bytes())),
            source: math_source
        }]
    }
    let middle: ValkyriePackageInput = ValkyriePackageInput {
        id: "packages/middle",
        name: "middle",
        directory: "packages/middle",
        dependencies: [ValkyriePackageDependency { local_name: "math", target_id: "packages/math" }],
        units: [ValkyrieFrozenSource {
            path: "packages/middle/source/identity.v",
            relative_path: "source/identity.v",
            sha256: digest_hex_text(digest_sha256(middle_source.bytes())),
            source: middle_source
        }]
    }
    let app: ValkyriePackageInput = ValkyriePackageInput {
        id: "packages/app",
        name: "sample",
        directory: "packages/app",
        dependencies: [ValkyriePackageDependency { local_name: "middle", target_id: "packages/middle" }],
        units: [ValkyrieFrozenSource {
            path: "packages/app/source/main.v",
            relative_path: "source/main.v",
            sha256: digest_hex_text(digest_sha256(root_source.bytes())),
            source: root_source
        }]
    }
    let result: ValkyrieCompileResult = compile_valkyrie_request(ValkyrieCompileRequest {
        root_package_id: "packages/app",
        product_name: "legion",
        target: "x86_64-pc-windows-msvc",
        host_abi: "node-api",
        preferred_entry: "",
        packages: [math, middle, app],
        locale_bundle: [],
        stage_log: false
    })
    if result.success {
        panic("transitive package dependency must not be directly visible")
    }
    if result.error.code != "valkyrie.bind.missing_dependency" {
        panic("transitive package import must fail at bind validation: " ++ result.error.code)
    }
}

[test]
micro test_compile_request_rejects_pseudo_target() -> unit {
    let result: ValkyrieCompileResult = compile_valkyrie_request(ValkyrieCompileRequest {
        root_package_id: "packages/app",
        product_name: "legion",
        target: "x86_64-pc-windows-msvc-node-api",
        host_abi: "",
        preferred_entry: "",
        packages: [ValkyriePackageInput {
            id: "packages/app",
            name: "sample",
            directory: "packages/app",
            dependencies: [],
            units: [ValkyrieFrozenSource {
                path: "packages/app/source/main.v",
                relative_path: "source/main.v",
                sha256: "",
                source: "[export]\nmicro ask() -> i64 \{ return 42 \}\n"
            }]
        }],
        locale_bundle: [],
        stage_log: false
    })
    if result.success || result.error.code != "valkyrie.target.unsupported" {
        panic("拼接宿主后缀的伪目标必须按未注册目标拒绝")
    }
}

[test]
micro test_compile_project_emits_node_addon_bigint_parameter() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "[export]\nmicro add(a: i64, b: i64) -> i64 \{ return a + b \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("整数参数 Node-API 导出应完成发射")
    }
    if !compiler_emit_test_contains(result.artifact, "napi_get_cb_info") {
        panic("制品应导入 napi_get_cb_info")
    }
    if !compiler_emit_test_contains(result.artifact, "napi_get_value_bigint_int64") {
        panic("整数参数应走 bigint 载体读取")
    }
    if !compiler_emit_test_contains(result.artifact, "napi_throw_type_error") {
        panic("参数不符应抛出 TypeError")
    }
}

[test]
micro test_compile_project_emits_struct_field_access() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "structure Pair \{ left: i64, right: i64 \}\n[export]\nmicro score() -> i64 \{ let p: Pair = Pair \{ left: 3, right: 4 \}; return p.left * 10 + p.right \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("结构构造与字段访问应完成发射")
    }
    if !compiler_emit_test_contains(result.artifact, "HeapAlloc") {
        panic("结构对象应通过进程堆分配")
    }
}

[test]
micro test_compile_project_emits_array_literal_and_index() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "[export]\nmicro first_item() -> i64 \{ let items: [i64] = [7, 9]; return items[1] \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("数组字面量与下标读取应完成发射")
    }
}

[test]
micro test_compile_project_emits_unsigned_binary() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "[export]\nmicro above() -> bool \{ let x: u64 = (0 - 1) as u64; return x > 1 \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("无符号比较应完成发射")
    }
}

[test]
micro test_compile_project_emits_enum_match() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "enums Action \{\nStart\nStop\n\}\n[export]\nmicro action_score() -> i64 \{ let a: Action = Stop; match a \{ case Start: return 17 case Stop: return 41 \} \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("枚举构造与 match 测试应完成发射")
    }
}

[test]
micro test_compile_project_emits_unite_payload() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "unite Shape \{\n[constructor]\nPoint \{ x: i64, y: i64 \},\nEmpty,\n\}\n[export]\nmicro shape_score() -> i64 \{ let s: Shape = Point \{ x: 3, y: 4 \}; match s \{ case Point \{ x, y \}: return x * 10 + y case Empty: return 0 \} \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("联合体构造与字段绑定应完成发射")
    }
}

[test]
micro test_compile_project_emits_node_addon_stack_parameters() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "[export]\nmicro sum5(a: i64, b: i64, c: i64, d: i64, e: i64) -> i64 \{ return a + b + c + d + e \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("超过四个整数参数的 Node-API 导出应完成发射")
    }
}

[test]
micro test_compile_project_emits_struct_field_set() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "structure Counter \{ value: i64 \}\n[export]\nmicro bump(start: i64) -> i64 \{ let mut c: Counter = Counter \{ value: start \}; c.value = c.value + 5; return c.value \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("结构字段写入应完成发射")
    }
}

[test]
micro test_compile_project_emits_array_set() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "[export]\nmicro array_mut(a: i64, b: i64) -> i64 \{ let mut items: [i64] = [a, b]; items[0] = items[0] + items[1]; return items[0] \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("数组元素写入应完成发射")
    }
}

[test]
micro test_compile_project_emits_narrow_integer_normalization() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "[export]\nmicro add_u8(a: u8, b: u8) -> u8 \{ return a + b \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("窄整数运算规范化应完成发射")
    }
}

[test]
micro test_compile_project_emits_node_addon_bool_parameter() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "[export]\nmicro pick(flag: bool, a: i64, b: i64) -> i64 \{ if flag \{ return a \} return b \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("布尔参数与无 else 的 if 应完成发射")
    }
    if !compiler_emit_test_contains(result.artifact, "napi_get_value_bool") {
        panic("布尔参数应走 napi_get_value_bool")
    }
}

[test]
micro test_compile_project_emits_node_addon_array_parameter() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "[export]\nmicro pair_sum(values: [i64]) -> i64 \{ return values[0] * 10 + values[1] \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("整数数组参数 Node-API 导出应完成发射")
    }
    if !compiler_emit_test_contains(result.artifact, "napi_get_array_length") {
        panic("数组参数应读取 JS 数组长度")
    }
    if !compiler_emit_test_contains(result.artifact, "napi_get_element") {
        panic("数组参数应逐元素读取")
    }
}

[test]
micro test_compile_project_emits_node_addon_array_return() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "[export]\nmicro make_pair(a: i64, b: i64) -> [i64] \{ let items: [i64] = [a, b]; return items \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("整数数组返回 Node-API 导出应完成发射")
    }
    if !compiler_emit_test_contains(result.artifact, "napi_set_element") {
        panic("数组返回应逐元素写入 JS 数组")
    }
}

[test]
micro test_compile_project_emits_node_addon_utf8_boundary() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: """[export]\nmicro echo(text: utf8) -> utf8 \{ return text \}\n[export]\nmicro greeting() -> utf8 \{ return \"hi\" \}\n"""
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("utf8 参数与返回值应完成发射")
    }
    if !compiler_emit_test_contains(result.artifact, "napi_get_value_string_utf8") {
        panic("utf8 参数应从 JS 字符串复制")
    }
    if !compiler_emit_test_contains(result.artifact, "napi_create_string_utf8") {
        panic("utf8 返回值应创建 JS 字符串")
    }
}

[test]
micro test_compile_project_emits_node_addon_unit_return() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "[export]\nmicro nothing() -> unit \{ \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("unit 返回的 Node-API 导出应完成发射")
    }
}

[test]
micro test_compile_project_emits_char_literal() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "[export]\nmicro char_code() -> u8 \{ let c: char = 'A'; return c as u8 \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("字符常量应完成发射")
    }
}

[test]
micro test_compile_project_keeps_host_contract_body() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "emit_probe",
        path: "emit_probe.v",
        source: "[host_contract]\nmicro bumped(x: i64) -> i64 \{ return x + 1 \}\n[export]\nmicro answer() -> i64 \{ return bumped(41) \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project("x86_64-pc-windows-msvc", [unit])
    if !result.success {
        panic("带函数体的 host_contract 应参与类型检查与降低")
    }
}

[test]
micro test_compile_project_mangles_overloaded_method_symbols() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "structure Over \{ value: i64 \}\nimply Over \{ micro pick(self, x: i64) -> i64 \{ return x + 1 \} micro pick(self, x: bool) -> i64 \{ if x \{ return 2 \} return 3 \} \}\n[export]\nmicro answer() -> i64 \{ let o: Over = Over \{ value: 0 \}; return o.pick(1) + o.pick(true) \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("同名不同参数类型的重载方法应生成唯一链接符号并完成发射")
    }
}

[test]
micro test_compile_project_emits_radix_integer_literal() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "emit_probe",
        path: "emit_probe.v",
        source: "[export]\nmicro answer() -> i64 \{ return 0x7F + 0b10 + 0o10 \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project("x86_64-pc-windows-msvc", [unit])
    if !result.success {
        panic("十六进制、二进制与八进制整数常量应完成发射")
    }
}

[test]
micro test_compile_project_emits_char_cast() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "[export]\nmicro next_letter(x: u32) -> u32 \{ let c: char = x as char; return c as u32 \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("char 转换应完成发射")
    }
}

[test]
micro test_compile_project_emits_tuple_literal() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "[export]\nmicro pair_score(a: i64, b: i64) -> i64 \{ let pair = (a, b); return pair.0 * 10 + pair.1 \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("元组字面量与字段访问应完成发射")
    }
}

[test]
micro test_compile_project_emits_node_export_camel_case_projection() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: """[export]\nmicro move_zeroes(x: i64) -> i64 \{ return x + 1 \}\n[export(case: \"snake_case\")]\nmicro two_sum(a: i64, b: i64) -> i64 \{ return a + b \}\n"""
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !result.success {
        panic("Node-API 导出命名投影应完成发射")
    }
    if !compiler_emit_test_contains(result.artifact, "moveZeroes") {
        panic("无注解导出应投影为 camelCase 公开名")
    }
    if !compiler_emit_test_contains(result.artifact, "two_sum") {
        panic("显式 snake_case 注解应保留源码拼写")
    }
}

[test]
micro test_compile_project_rejects_node_export_name_collision() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "[export]\nmicro foo_bar(x: i64) -> i64 \{ return x \}\n[export]\nmicro fooBar(x: i64) -> i64 \{ return x \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if result.success {
        panic("Node 导出投影冲突必须在写出前拒绝")
    }
    if result.error.code != "valkyrie.emit.lowering" {
        panic("导出命名冲突应携带 valkyrie.emit.lowering")
    }
    if result.error.arguments.length() == 0 {
        panic("导出命名冲突应携带冲突明细")
    }
    if !result.error.arguments⁅0⁆.value.contains("fooBar") {
        panic("冲突明细应包含公开名")
    }
}

[test]
micro test_compile_project_rejects_node_addon_unsupported_signature() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "node_probe",
        path: "node_probe.v",
        source: "[export]\nmicro greet(weight: f64) -> i64 \{ return 1 \}\n"
    }
    let result: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if result.success {
        panic("浮点参数的 Node-API 导出当前必须结构化拒绝")
    }
    if result.error.code != "valkyrie.emit.lowering" {
        panic("不支持的导出签名应携带 valkyrie.emit.lowering")
    }
}

[test]
micro test_compiler_emit_x64_executable_entry() -> unit {
    let module: MirModule = compiler_emit_test_module(false)
    match valkyrie_emit_x64_executable(module, Win64, "answer", []) {
        case Fine(image):
            if compiler_emit_test_u16(image.bytes, 0x40 + 22) != 0x0023 {
                panic("可执行文件 COFF 标志不符")
            }
            if compiler_emit_test_u16(image.bytes, 0x40 + 6) == 0 {
                panic("可执行文件至少应包含 .text 节")
            }
        case Fail(error):
            panic("MIR 发射可执行文件不应失败")
    }
}

[test]
micro test_production_compile_routes_dll_and_node_through_optimizer_pipeline() -> unit {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "pipeline_probe",
        path: "pipeline_probe.v",
        source: "[export] micro answer() -> i64 \{ return 42 \}\n"
    }
    let dll: ValkyrieCompileResult = compile_valkyrie_project("x86_64-pc-windows-msvc", [unit])
    let node: ValkyrieCompileResult = compile_valkyrie_project_with_host("x86_64-pc-windows-msvc", "node-api", [unit])
    if !dll.success || !node.success {
        panic("DLL 与 Node-API 生产入口都应完成空优化管线后的发射")
    }
    if dll.artifact.length() < 2 || node.artifact.length() < 2 {
        panic("两条生产入口都应返回非空 PE 制品")
    }
    if dll.artifact⁅0⁆ != 77 || dll.artifact⁅1⁆ != 90 {
        panic("DLL 生产入口应返回 PE 制品")
    }
    if node.artifact⁅0⁆ != 77 || node.artifact⁅1⁆ != 90 {
        panic("Node-API 生产入口应返回 PE 制品")
    }
}
