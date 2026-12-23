namespace nyar.language.valkyrie.test;

using std.data.text.valkyrie;
using nyar.language.valkyrie;
using nyar;
using nyar.language.valkyrie.mir;

# 独立宿主验收：显式内存输入直接驱动 Nyar 的 Valkyrie 前端，
# 不安装 Legion、不读取 legion.von，也不依赖任何工程对象。

micro host_unit(source: utf8) -> ValkyrieSourceUnit {
    return ValkyrieSourceUnit {
        package_name: "host_probe",
        path: "host_probe.v",
        source: source
    }
}

[test]
micro `in memory frontend succeeds without legion manifest`() {
    let result: ValkyrieCompileResult = valkyrie_run_frontend([
        host_unit("micro add(a: i64, b: i64) -> i64 \{ return a + b \}\n")
    ])
    if !result.success {
        panic("in-memory source must compile without Legion")
    }
    if result.hir_modules.length() != 1 || result.mir_modules.length() != 1 {
        panic("frontend must produce HIR and MIR modules")
    }
}

[test]
micro `in memory frontend reports structured failure without legion manifest`() {
    let result: ValkyrieCompileResult = valkyrie_run_frontend([
        host_unit("micro f() -> i64 \{ return missing_identifier \}\n")
    ])
    if result.success {
        panic("undefined identifier must fail")
    }
    if compilation_stage_text(result.error.stage) != "typecheck" {
        panic("failure must be attributed to typecheck stage")
    }
    if result.error.code.length() == 0 || result.error.owner.length() == 0 {
        panic("diagnostic must keep stable owner and code")
    }
}

[test]
micro `locale keys normalize and conflicts keep both sources`() {
    if locale_normalize_key("§.compiler::type_mismatch") != "compiler.type_mismatch" {
        panic("locale key must normalize to the same identity")
    }
    let resources: [LocaleResource] = [
        LocaleResource {
            package_name: "a",
            language: "zh-CN",
            key: "§compiler.type_mismatch",
            template: "期望 \{0\}，实际 \{1\}",
            path: "a/locale/zh-CN/compiler.ftl"
        },
        LocaleResource {
            package_name: "b",
            language: "zh-CN",
            key: "compiler::type_mismatch",
            template: "重复键",
            path: "b/locale/zh-CN/compiler.ftl"
        }
    ]
    let validation: LocaleValidation = locale_validate(resources, "zh-CN", [
        LocaleReference {
            key: "§compiler.type_mismatch",
            argument_count: 1,
            dynamic: false,
            path: "host_probe.v"
        }
    ])
    if validation.conflicts.length() != 1 {
        panic("duplicate language and key must report a conflict")
    }
    if validation.conflicts⁅0⁆.first_path == validation.conflicts⁅0⁆.second_path {
        panic("conflict must carry both source paths")
    }
    if validation.argument_errors.length() != 1 {
        panic("argument count mismatch must be reported")
    }
}

[test]
micro `locale pruning keeps transitive resource references`() {
    let resources: [LocaleResource] = [
        LocaleResource {
            package_name: "a",
            language: "zh-CN",
            key: "root",
            template: "前缀 \{§detail\}",
            path: "a/locale/zh-CN/root.ftl"
        },
        LocaleResource {
            package_name: "a",
            language: "zh-CN",
            key: "detail",
            template: "细节",
            path: "a/locale/zh-CN/detail.ftl"
        },
        LocaleResource {
            package_name: "a",
            language: "zh-CN",
            key: "unused",
            template: "未使用",
            path: "a/locale/zh-CN/unused.ftl"
        }
    ]
    let roots: [LocaleReference] = [
        LocaleReference { key: "root", argument_count: 0, dynamic: false, path: "host_probe.v" }
    ]
    let pruned: [LocaleResource] = locale_prune_resources(resources, "zh-CN", roots, false)
    if pruned.length() != 2 {
        panic("pruning must keep root and transitive resource only")
    }
    let published: [LocaleResource] = locale_prune_resources(resources, "zh-CN", roots, true)
    if published.length() != 3 {
        panic("library publication must keep all public resources")
    }
}

[test]
micro `frontend locale validation rejects missing key and accepts resolved key`() {
    let units: [ValkyrieSourceUnit] = [
        host_unit("micro f() -> utf8 \{ return §greeting \}\n")
    ]
    let missing: ValkyrieCompileResult = valkyrie_run_frontend_with_locale(units, [], "zh-CN")
    if missing.success {
        panic("missing locale key must fail frontend")
    }
    if compilation_stage_text(missing.error.stage) != "locale" {
        panic("locale failure must be attributed to locale stage")
    }
    let resources: [LocaleResource] = [
        LocaleResource {
            package_name: "host_probe",
            language: "zh-CN",
            key: "§.greeting",
            template: "你好",
            path: "host_probe/locale/zh-CN/main.ftl"
        }
    ]
    let resolved: ValkyrieCompileResult = valkyrie_run_frontend_with_locale(units, resources, "zh-CN")
    if !resolved.success {
        panic("resolved locale key must pass frontend")
    }
}

[test]
micro `enum match exhaustiveness rejects added variant unless else present`() {
    let complete: utf8 = "enums Action \{\n    Start\n    Stop\n\}\nmicro run(a: Action) -> i32 \{\n    match a \{\n        case Start:\n            return 17\n        case Stop:\n            return 41\n    \}\n\}\n"
    let accepted: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(complete)])
    if !accepted.success {
        panic("complete enum match must compile")
    }
    let missing: utf8 = "enums Action \{\n    Start\n    Stop\n    Pause\n\}\nmicro run(a: Action) -> i32 \{\n    match a \{\n        case Start:\n            return 17\n        case Stop:\n            return 41\n    \}\n\}\n"
    let rejected: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(missing)])
    if rejected.success || rejected.error.code != "valkyrie.typecheck.match_non_exhaustive" {
        panic("added enum variant must report non-exhaustive match")
    }
    let fallback: utf8 = "enums Action \{\n    Start\n    Stop\n    Pause\n\}\nmicro run(a: Action) -> i32 \{\n    match a \{\n        case Start:\n            return 17\n        case Stop:\n            return 41\n        else:\n            return 0\n    \}\n\}\n"
    let with_else: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(fallback)])
    if !with_else.success {
        panic("explicit else arm must allow exhaustive fallback")
    }
}

[test]
micro `flags members combine and reject cross type`() {
    let source: utf8 = "flags Permission \{\n    Read = 1\n    Write = 2\n    All = Read | Write\n\}\nflags Other \{\n    One = 1\n\}\nmicro choose() -> Permission \{ return Permission::Read | Permission::Write \}\nmicro ops(p: Permission, q: Permission) -> i32 \{\n    let mut value: Permission = p.insert(q)\n    if !value.contains(Permission::Read) \{ return 1 \}\n    if value.intersects(Permission::Write) \{ return 2 \}\n    value = value.remove(Permission::Write)\n    if value.is_empty() \{ return 3 \}\n    if value.bits() == 0 \{ return 4 \}\n    let parsed: Permission? = Permission.from_bits(3)\n    if parsed.is_none() \{ return 5 \}\n    return 0\n\}\n"
    let accepted: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(source)])
    if !accepted.success {
        panic("flags member combination must compile")
    }
    let mut found_flags: bool = false
    let mut flag_values: [utf8] = []
    let mut type_index: usize = 0
    while type_index < accepted.mir_modules⁅0⁆.types.length() {
        let decl: MirTypeDecl = accepted.mir_modules⁅0⁆.types⁅type_index⁆
        match decl.kind {
            case Flags:
                found_flags = true
                flag_values = decl.member_values
            else:
                ()
        }
        type_index = type_index + 1
    }
    if !found_flags || flag_values.length() != 3 || flag_values⁅2⁆ != "3" {
        panic("MIR must carry resolved flags member bit values")
    }
    let cross: utf8 = "flags Permission \{\n    Read = 1\n\}\nflags Other \{\n    One = 1\n\}\nmicro bad() -> Permission \{ return Permission::Read | Other::One \}\n"
    let rejected: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(cross)])
    if rejected.success {
        panic("cross-type flags combination must fail")
    }
    let missing_member: utf8 = "flags Permission \{\n    Read = 1\n\}\nmicro bad() -> Permission \{ return Permission::Write \}\n"
    let missing_result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(missing_member)])
    if missing_result.success {
        panic("unknown flags member must fail")
    }
    let cross_domain: utf8 = "flags Permission \{\n    Read = 1\n\}\nflags Other \{\n    One = 1\n\}\nmicro bad(p: Permission) -> bool \{ return p.contains(Other::One) \}\n"
    let domain_result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(cross_domain)])
    if domain_result.success || domain_result.error.code != "valkyrie.typecheck.flags_domain" {
        panic("cross-domain flags member test must fail with stable code")
    }
    let ordered: utf8 = "flags Permission \{\n    Read = 1\n    Write = 2\n\}\nmicro bad(p: Permission, q: Permission) -> bool \{ return p < q \}\n"
    let ordered_result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(ordered)])
    if ordered_result.success || ordered_result.error.code != "valkyrie.typecheck.binary" {
        panic("flags ordering comparison must fail with stable code")
    }
    let matched: utf8 = "flags Permission \{\n    Read = 1\n    Write = 2\n\}\nmicro bad(p: Permission) -> i32 \{\n    match p \{\n        case Read:\n            return 1\n        else:\n            return 0\n    \}\n\}\n"
    let matched_result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(matched)])
    if matched_result.success || matched_result.error.code != "valkyrie.typecheck.flags_match" {
        panic("flags variant match must fail with stable code")
    }
    let out_of_range: utf8 = "flags Permission \{\n    Read = 1\n\}\nmicro bad() -> Permission? \{ return Permission.from_bits(2) \}\n"
    let range_result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(out_of_range)])
    if range_result.success || range_result.error.code != "valkyrie.typecheck.flags_out_of_range" {
        panic("flags from_bits literal with undeclared bit must fail with stable code")
    }
    let invalid_value: utf8 = "flags Permission \{\n    Read = Missing\n\}\nmicro ok() -> Permission \{ return Permission::Read \}\n"
    let invalid_result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(invalid_value)])
    if invalid_result.success || invalid_result.error.code != "valkyrie.typecheck.flags_value" {
        panic("unknown flags value expression must fail with stable code")
    }
    let duplicate_member: utf8 = "flags Permission \{\n    Read = 1\n    Read = 2\n\}\n"
    let duplicate_result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(duplicate_member)])
    if duplicate_result.success || duplicate_result.error.code != "valkyrie.typecheck.flags_duplicate" {
        panic("duplicate flags member must fail with stable code")
    }
    let duplicate_bit: utf8 = "flags Permission \{\n    Read = 1\n    Write = 1\n\}\n"
    let bit_result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(duplicate_bit)])
    if bit_result.success || bit_result.error.code != "valkyrie.typecheck.flags_duplicate_bit" {
        panic("duplicate single-bit flags value must fail with stable code")
    }
}

[test]
micro `custom binary operator resolves through owner symbol`() {
    let source: utf8 = "structure Vec \{\n    x: i64\n\}\nimply Vec \{\n    infix `+`(self, other: Vec): Vec \{\n        return Vec \{ x: self.x + other.x \}\n    \}\n\}\nmicro add(a: Vec, b: Vec) -> Vec \{\n    return a + b\n\}\n"
    let result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(source)])
    if !result.success {
        panic("custom infix operator on user type must resolve")
    }
}

micro lint_has_rule(findings: [ValkyrieLintFinding], rule: utf8) -> bool {
    let mut index: usize = 0
    while index < findings.length() {
        if findings⁅index⁆.rule == rule {
            return true
        }
        index = index + 1
    }
    return false
}

[test]
micro `semantic lint reports candidates and keeps small guards quiet`() {
    let candidate_source: utf8 = "micro classify(kind: i64, mask: i64) -> i32 \{\n    if kind == 1 \{ return 1 \}\n    if kind == 2 \{ return 2 \}\n    if kind == 3 \{ return 3 \}\n    if mask & 1 != 0 \{ return 4 \}\n    if mask & 2 != 0 \{ return 5 \}\n    if mask & 4 != 0 \{ return 6 \}\n    return 0\n\}\n"
    let candidate_unit: ValkyrieSourceUnit = host_unit(candidate_source)
    let candidate_result: ValkyrieCompileResult = valkyrie_run_frontend([candidate_unit])
    if !candidate_result.success {
        panic("lint candidate source must compile")
    }
    let findings: [ValkyrieLintFinding] = valkyrie_lint_units([candidate_unit], candidate_result.parsed_modules)
    if !lint_has_rule(findings, "valkyrie.prefer-match")
        || !lint_has_rule(findings, "valkyrie.raw-discriminant")
        || !lint_has_rule(findings, "valkyrie.raw-flags") {
        panic("semantic lint must report all three candidate rules")
    }
    let quiet_source: utf8 = "micro guard(kind: i64, mask: i64) -> i32 \{\n    if mask & 1 != 0 \{ return 1 \}\n    if kind == 1 \{ return 2 \}\n    if kind == 2 \{ return 3 \}\n    return 0\n\}\n"
    let quiet_unit: ValkyrieSourceUnit = host_unit(quiet_source)
    let quiet_result: ValkyrieCompileResult = valkyrie_run_frontend([quiet_unit])
    if !quiet_result.success {
        panic("lint quiet source must compile")
    }
    let quiet_findings: [ValkyrieLintFinding] = valkyrie_lint_units([quiet_unit], quiet_result.parsed_modules)
    if quiet_findings.length() != 0 {
        panic("single mask and two-way comparisons must not trigger lint candidates")
    }
}

[test]
micro `diagnostic localization keeps machine identity and falls back`() {
    let diagnostic: ValkyrieDiagnostic = new_valkyrie_diagnostic(
        "host_probe.v", "valkyrie.typecheck.undefined", "未定义的标识符：missing",
        0, 7, 1, 1)
    let entries: [DiagnosticMessageEntry] = [
        DiagnosticMessageEntry {
            owner: "std.data.text.valkyrie",
            code: "valkyrie.typecheck.undefined",
            language: "en-US",
            template: "undefined identifier: \{0\}"
        }
    ]
    let arguments: [DiagnosticArgument] = [
        DiagnosticArgument { name: "name", value: "missing" }
    ]
    let error: ValkyrieCompileError = compile_error_with_owner(
        Typecheck,
        "std.data.text.valkyrie",
        "valkyrie.typecheck.undefined",
        "",
        arguments,
        "host_probe.v",
        ValkyrieSpan { start: 0, stop: 7 },
        1,
        1)
    let rendered: utf8 = format_compile_error_localized(error, entries, "en-US")
    if !rendered.contains("undefined identifier: missing") {
        panic("localized template must render structured argument")
    }
    if !rendered.contains("valkyrie.typecheck.undefined") {
        panic("localized diagnostic must keep stable code")
    }
    let fallback: utf8 = format_compile_error_localized(error, entries, "zh-CN")
    if !fallback.contains("valkyrie.typecheck.undefined") || !fallback.contains("missing") {
        panic("missing translation must keep code and arguments")
    }
    let nested: utf8 = apply_diagnostic_template("\{0\}，期望 \{1\}", [
        DiagnosticArgument { name: "expected", value: "变量名包含 \{1\}" },
        DiagnosticArgument { name: "actual", value: "i64" }
    ])
    if nested != "变量名包含 \{1\}，期望 i64" {
        panic("positional template must substitute once without re-expanding argument values")
    }
    let unused: utf8 = apply_diagnostic_template("Hello \{1\}", [
        DiagnosticArgument { name: "first", value: "unused" },
        DiagnosticArgument { name: "second", value: "Bob" }
    ])
    if unused != "Hello Bob" {
        panic("unused caller arguments and non-zero slots must be accepted")
    }
}

[test]
micro `assignment mismatch emits structured locale arguments`() {
    let source: utf8 = """micro f() -> unit \{\n    let x: i32 = 1\n    x = \"a\"\n\}\n"""
    let result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(source)])
    if result.success {
        panic("assignment type mismatch must fail")
    }
    if result.error.code != "valkyrie.typecheck.assignment_mismatch" {
        panic("assignment mismatch must use its own stable code")
    }
    if result.error.message.length() != 0 || result.error.arguments.length() != 2 {
        panic("assignment mismatch must carry structured arguments without pre-rendered message")
    }
    if result.error.arguments⁅0⁆.name != "expected" || result.error.arguments⁅1⁆.name != "actual" {
        panic("assignment mismatch arguments must be named expected/actual")
    }
    let zh: utf8 = format_compile_error_localized(result.error, test_locale_entries(), "zh-CN")
    let en: utf8 = format_compile_error_localized(result.error, test_locale_entries(), "en-US")
    if !zh.contains("赋值类型不匹配：期望 i32，实际 utf8") {
        panic("zh-CN assignment mismatch must render from positional slots")
    }
    if !en.contains("Cannot assign utf8 to a value of type i32.") {
        panic("en-US assignment mismatch must render from positional slots")
    }
}

[test]
micro `assignment family diagnostics split into distinct structured codes`() {
    let init_source: utf8 = """micro f() -> unit \{\n    let x: i32 = \"a\"\n\}\n"""
    let init_result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(init_source)])
    if init_result.success || init_result.error.code != "valkyrie.typecheck.initialization_mismatch" {
        panic("initialization mismatch must use its own stable code")
    }
    if init_result.error.message.length() != 0 || init_result.error.arguments.length() != 2 {
        panic("initialization mismatch must carry structured arguments")
    }
    let init_zh: utf8 = format_compile_error_localized(init_result.error, test_locale_entries(), "zh-CN")
    if !init_zh.contains("初始化类型不匹配：期望 i32，实际 utf8") {
        panic("zh-CN initialization mismatch must render from positional slots")
    }
    let numeric_source: utf8 = "micro f() -> unit \{\n    let mut x: bool = false\n    x += 1\n\}\n"
    let numeric_result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(numeric_source)])
    if numeric_result.success || numeric_result.error.code != "valkyrie.typecheck.compound_assignment_numeric_target" {
        panic("non-numeric compound target must use its own stable code")
    }
    if numeric_result.error.arguments.length() != 1 || numeric_result.error.arguments⁅0⁆.name != "target" {
        panic("numeric target diagnostic must carry target argument")
    }
    let compound_source: utf8 = """micro f() -> unit \{\n    let mut x: i32 = 1\n    x += \"a\"\n\}\n"""
    let compound_result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(compound_source)])
    if compound_result.success || compound_result.error.code != "valkyrie.typecheck.compound_assignment_mismatch" {
        panic("compound mismatch must use its own stable code")
    }
    let compound_en: utf8 = format_compile_error_localized(compound_result.error, test_locale_entries(), "en-US")
    if !compound_en.contains("Compound assignment type mismatch: i32 and utf8.") {
        panic("en-US compound mismatch must render from positional slots")
    }
}

[test]
micro `return and condition diagnostics carry structured locale arguments`() {
    let ret_source: utf8 = """micro f() -> i32 \{\n    return \"a\"\n\}\n"""
    let ret_result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(ret_source)])
    if ret_result.success || ret_result.error.code != "valkyrie.typecheck.return_mismatch" {
        panic("return mismatch must use its own stable code")
    }
    if ret_result.error.arguments.length() != 2 || ret_result.error.message.length() != 0 {
        panic("return mismatch must carry structured arguments")
    }
    let ret_en: utf8 = format_compile_error_localized(ret_result.error, test_locale_entries(), "en-US")
    if !ret_en.contains("Return type mismatch: expected i32, found utf8.") {
        panic("en-US return mismatch must render from positional slots")
    }
    let cond_source: utf8 = "micro f() -> unit \{\n    if 1 \{\n    \}\n\}\n"
    let cond_result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(cond_source)])
    if cond_result.success || cond_result.error.code != "valkyrie.typecheck.if_condition" {
        panic("if condition must use its own stable code")
    }
    let cond_zh: utf8 = format_compile_error_localized(cond_result.error, test_locale_entries(), "zh-CN")
    if !cond_zh.contains("if 条件必须是 bool，实际 i32") {
        panic("zh-CN if condition must render from positional slots")
    }
    let missing_source: utf8 = "micro f() -> i32 \{\n    return\n\}\n"
    let missing_result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(missing_source)])
    if missing_result.success || missing_result.error.code != "valkyrie.typecheck.return_missing" {
        panic("missing return value must use its own stable code")
    }
    let break_source: utf8 = "micro f() -> unit \{\n    break\n\}\n"
    let break_result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(break_source)])
    if break_result.success || break_result.error.code != "valkyrie.typecheck.break" {
        panic("break outside loop must use its own stable code")
    }
    let break_en: utf8 = format_compile_error_localized(break_result.error, test_locale_entries(), "en-US")
    if !break_en.contains("break is only allowed inside a loop.") {
        panic("en-US break diagnostic must render from locale template")
    }
}

[test]
micro `parser diagnostics carry stable codes without pre-rendered messages`() {
    let source: utf8 = "micro bad(x: i32) -> i32 \{\n    match x \{\n        case 1: \{ return 10 \}\n        else:\n            return 0\n    \}\n\}\n"
    let result: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(source)])
    if result.success || result.error.code != "valkyrie.parse.match" {
        panic("braced match arm must report valkyrie.parse.match")
    }
    if result.error.message.length() != 0 {
        panic("parser diagnostic must not pre-render natural language")
    }
    let zh: utf8 = format_compile_error_localized(result.error, test_locale_entries(), "zh-CN")
    let en: utf8 = format_compile_error_localized(result.error, test_locale_entries(), "en-US")
    if !zh.contains("match 分支禁止用裸语句块包裹") || !en.contains("must not be wrapped in a bare statement block") {
        panic("parser diagnostic must render from locale templates")
    }
}

[test]
micro `locale positional slots allow unused and repeated references`() {
    let resources: [LocaleResource] = [
        LocaleResource {
            package_name: "a",
            language: "zh-CN",
            key: "§example.message",
            template: "Hello \{1\}",
            path: "a/locale/zh-CN/main.ftl"
        },
        LocaleResource {
            package_name: "a",
            language: "zh-CN",
            key: "§example.repeat",
            template: "\{1\}/\{0\}/\{1\}",
            path: "a/locale/zh-CN/repeat.ftl"
        },
        LocaleResource {
            package_name: "a",
            language: "zh-CN",
            key: "§example.named",
            template: "Hello \{name\}",
            path: "a/locale/zh-CN/named.ftl"
        },
        LocaleResource {
            package_name: "a",
            language: "zh-CN",
            key: "§example.oob",
            template: "\{0\}/\{2\}",
            path: "a/locale/zh-CN/oob.ftl"
        }
    ]
    let validation: LocaleValidation = locale_validate(resources, "zh-CN", [
        LocaleReference { key: "§example.message", argument_count: 2, dynamic: false, path: "a.v" },
        LocaleReference { key: "§example.repeat", argument_count: 2, dynamic: false, path: "b.v" },
        LocaleReference { key: "§example.named", argument_count: 1, dynamic: false, path: "c.v" },
        LocaleReference { key: "§example.oob", argument_count: 2, dynamic: false, path: "d.v" }
    ])
    if validation.argument_errors.length() != 2 {
        panic("only named and out-of-range slots must be reported")
    }
}

[test]
micro `match arms reject braced statement wrappers`() {
    let braced_case: utf8 = "micro bad(x: i32) -> i32 \{\n    match x \{\n        case 1: \{ return 10 \}\n        else:\n            return 0\n    \}\n\}\n"
    let rejected_case: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(braced_case)])
    if rejected_case.success || rejected_case.error.code != "valkyrie.parse.match" {
        panic("braced case arm must fail with valkyrie.parse.match")
    }
    let braced_else: utf8 = "micro bad(x: i32) -> i32 \{\n    match x \{\n        case 1:\n            return 10\n        else: \{ let y: i32 = 1; return y \}\n    \}\n\}\n"
    let rejected_else: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(braced_else)])
    if rejected_else.success || rejected_else.error.code != "valkyrie.parse.match" {
        panic("braced else arm must fail with valkyrie.parse.match")
    }
    let direct: utf8 = "structure Pair \{\n    a: i32\n    b: i32\n\}\nmicro pick(x: i32) -> Pair \{\n    match x \{\n        case 1:\n            Pair \{ a: 1, b: 2 \}\n        else:\n            Pair \{ a: 3, b: 4 \}\n    \}\n\}\n"
    let accepted: ValkyrieCompileResult = valkyrie_run_frontend([host_unit(direct)])
    if !accepted.success {
        panic("unbraced arms with object tail values must compile")
    }
}

[test]
micro `identity equality operators parse and lower`() {
    let result: ValkyrieCompileResult = valkyrie_run_frontend([
        host_unit("micro same(a: i64, b: i64) -> bool \{ return a === b \}\n"),
        host_unit("micro diff(a: i64, b: i64) -> bool \{ return a =!= b \}\n"),
        host_unit("micro compat(a: i64, b: i64) -> bool \{ return a !== b \}\n")
    ])
    if !result.success {
        panic("identity equality operators must compile")
    }
    let module: ValkyrieModule = result.parsed_modules⁅1⁆
    let mut found_identity_not_equal: bool = false
    let mut expr_index: usize = 0
    while expr_index < module.expressions.length() {
        let expr: ValkyrieExpression = module.expressions⁅expr_index⁆
        match expr.kind {
            case Binary { op, left, right }:
                match op {
                    case IdentityNotEqual:
                        found_identity_not_equal = true
                    else:
                        ()
                }
            else:
                ()
        }
        expr_index = expr_index + 1
    }
    if !found_identity_not_equal {
        panic("identity not-equal must lower to IdentityNotEqual")
    }
}

# 测试用最小 locale 条目：内容与 locale/<language>.von 资源一致，不依赖编译器内置表。
micro test_locale_entries() -> [DiagnosticMessageEntry] {
    return [
        DiagnosticMessageEntry { owner: "nyar.language.valkyrie", code: "valkyrie.typecheck.assignment_mismatch", language: "zh-CN", template: "赋值类型不匹配：期望 \{0\}，实际 \{1\}" },
        DiagnosticMessageEntry { owner: "nyar.language.valkyrie", code: "valkyrie.typecheck.assignment_mismatch", language: "en-US", template: "Cannot assign \{1\} to a value of type \{0\}." },
        DiagnosticMessageEntry { owner: "nyar.language.valkyrie", code: "valkyrie.typecheck.initialization_mismatch", language: "zh-CN", template: "初始化类型不匹配：期望 \{0\}，实际 \{1\}" },
        DiagnosticMessageEntry { owner: "nyar.language.valkyrie", code: "valkyrie.typecheck.compound_assignment_mismatch", language: "en-US", template: "Compound assignment type mismatch: \{0\} and \{1\}." },
        DiagnosticMessageEntry { owner: "nyar.language.valkyrie", code: "valkyrie.typecheck.return_mismatch", language: "en-US", template: "Return type mismatch: expected \{0\}, found \{1\}." },
        DiagnosticMessageEntry { owner: "nyar.language.valkyrie", code: "valkyrie.typecheck.if_condition", language: "zh-CN", template: "if 条件必须是 bool，实际 \{0\}" },
        DiagnosticMessageEntry { owner: "nyar.language.valkyrie", code: "valkyrie.typecheck.break", language: "en-US", template: "break is only allowed inside a loop." },
        DiagnosticMessageEntry { owner: "std.data.text.valkyrie", code: "valkyrie.parse.match", language: "zh-CN", template: "match 分支禁止用裸语句块包裹，直接写分支内容" },
        DiagnosticMessageEntry { owner: "std.data.text.valkyrie", code: "valkyrie.parse.match", language: "en-US", template: "A match arm must not be wrapped in a bare statement block; write the arm body directly." }
    ]
}

[test]
micro `dotted locale references accept direct and parameterized forms`() {
    let source: utf8 =
        "micro direct() -> utf8 \{ return §valkyrie.parse.no_sources \}\n" ++
        "micro parameterized(expected: utf8, actual: utf8) -> utf8 \{ return §valkyrie.typecheck.assignment_mismatch(expected, actual) \}\n"
    let resources: [LocaleResource] = [
        LocaleResource {
            package_name: "nyar.language.valkyrie",
            language: "en-US",
            key: "valkyrie.parse.no_sources",
            template: "No sources.",
            path: "en.von"
        },
        LocaleResource {
            package_name: "nyar.language.valkyrie",
            language: "en-US",
            key: "valkyrie.typecheck.assignment_mismatch",
            template: "Cannot assign \{1\} to a value of type \{0\}.",
            path: "en.von"
        }
    ]
    let result: ValkyrieCompileResult = valkyrie_run_frontend_with_locale([host_unit(source)], resources, "en-US")
    if !result.success {
        panic("dotted locale references must validate: " ++ result.error.code)
    }
    let missing: [LocaleResource] = [
        LocaleResource {
            package_name: "nyar.language.valkyrie",
            language: "en-US",
            key: "valkyrie.parse.no_sources",
            template: "No sources.",
            path: "en.von"
        }
    ]
    let missing_result: ValkyrieCompileResult = valkyrie_run_frontend_with_locale([host_unit(source)], missing, "en-US")
    if missing_result.success || missing_result.error.code != "valkyrie.locale.missing_key" {
        panic("missing dotted locale key must fail with dotted code")
    }
}
