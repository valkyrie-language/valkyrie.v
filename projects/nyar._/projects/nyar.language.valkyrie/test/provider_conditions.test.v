namespace nyar.language.valkyrie.test;

using nyar;
using nyar.language.valkyrie;
using std.data.text.valkyrie;
using std.types.{Fine, Fail};

micro provider_condition_probe() -> i64 {
    let source: utf8 = r'''[when(vendor = "wechat")]
namespace sample;
[host_provider(sample::contract)] [gate(feature = "asgard.ssg.dom")]
micro gated() {}
[when(architecture = "wasm32")]
micro filtered() {}
micro inherited() {}
[when(target.system != "windows")] micro negative() {}
[when(target.system == "windows")] micro expression() {}
[when(specification = "browser")] micro unknown() {}
[gate(feature = "x")] [gate(feature = "x")] micro repeated() {}
[gate(feature = get())] micro computed() {}
[when(other.system == "linux")] micro unrelated() {}
[when(system = "linux", true)] micro extra() {}
[gate()] micro empty() {}
[gate(other = "x")] micro wrong_label() {}
[when(system = "{dynamic}")] micro interpolated() {}
[when(system = "linux")] [when(vendor = "pc")] micro duplicate() {}'''
    let parsed: ValkyrieModule = match test_parse_valkyrie("candidate.v", source) {
        case Fine(module): module
        case Fail(_): return -1
    }
    let module: ValkyrieModule = valkyrie_desugar_module_interpolations(parsed)
    if module.functions.length() != 14 || module.file_attributes.length() != 1 { return -2 }
    let gated: ProviderConditions = provider_declaration_conditions(module, 0)
    if !gated.valid || gated.requirements.length() != 2 { return -3 }
    match gated.requirements⁅0⁆ {
        case TargetEquals { field, value }:
            match field {
                case TargetVendor: ()
                else: return -4
            }
            if value != "wechat" { return -4 }
        else: return -5
    }
    match gated.requirements⁅1⁆ {
        case FeatureEnabled { feature }:
            if feature != "asgard.ssg.dom" { return -6 }
        else: return -7
    }
    let filtered: ProviderConditions = provider_declaration_conditions(module, 1)
    if !filtered.valid || filtered.requirements.length() != 2 { return -8 }
    match filtered.requirements⁅1⁆ {
        case TargetEquals { field, value }:
            match field {
                case TargetArchitecture: ()
                else: return -9
            }
            if value != "wasm32" { return -9 }
        else: return -10
    }
    let inherited: ProviderConditions = provider_declaration_conditions(module, 2)
    if !inherited.valid || inherited.requirements.length() != 1 { return -11 }
    let mut slot: usize = 3
    while slot <= module.functions.length() {
        let rejected: ProviderConditions = provider_declaration_conditions(module, slot)
        if rejected.valid || rejected.requirements.length() != 0 { return -20 - slot as i64 }
        slot = slot + 1
    }
    match test_parse_valkyrie("plain.v", r'''[when(system = "windows")] micro local() {} micro plain() {}''') {
        case Fine(plain):
            let sibling: ProviderConditions = provider_declaration_conditions(plain, 1)
            if !sibling.valid || sibling.requirements.length() != 0 { return -40 }
        case Fail(_): return -41
    }
    return 42
}

micro provider_origin_probe() -> i64 {
    let a: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "sample", path: "left.v",
        source: r'''[when(system = "linux")] namespace left; micro candidate() {}'''
    }
    let b: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "sample", path: "right.v",
        source: r'''namespace right; [gate(feature = "example")] micro candidate() {}'''
    }
    let first: ValkyrieModule = match test_parse_valkyrie(a.path, a.source) {
        case Fine(module): module
        case Fail(_): return -1
    }
    let second: ValkyrieModule = match test_parse_valkyrie(b.path, b.source) {
        case Fine(module): module
        case Fail(_): return -2
    }
    let mut analyzer: ValkyrieAnalyzer = ValkyrieAnalyzer::new([a, b], [first, second])
    analyzer.collect_symbols()
    let symbols: [ValkyrieFunctionSymbol] = analyzer.symbols()
    if analyzer.failed() || symbols.length() != 2 { return -3 }
    let left: ProviderConditions = analyzer.provider_conditions(symbols⁅0⁆)
    let right: ProviderConditions = analyzer.provider_conditions(symbols⁅1⁆)
    if !left.valid || !right.valid || left.requirements.length() != 1 || right.requirements.length() != 1 { return -4 }
    match left.requirements⁅0⁆ {
        case TargetEquals { field, value }:
            match field {
                case TargetSystem: ()
                else: return -5
            }
            if value != "linux" { return -5 }
        else: return -6
    }
    match right.requirements⁅0⁆ {
        case FeatureEnabled { feature }:
            if feature != "example" { return -7 }
        else: return -8
    }
    return 42
}

[test]
micro provider_conditions_keep_file_and_candidate_scopes_separate() {
    if provider_condition_probe() != 42 { panic("provider conditions lost scope or accepted invalid syntax") }
}

[test]
micro provider_conditions_follow_the_original_declaration() {
    if provider_origin_probe() != 42 { panic("provider conditions followed a name instead of the original declaration") }
}
