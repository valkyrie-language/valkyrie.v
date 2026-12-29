namespace nyar.language.valkyrie.test;

using std.data.text.valkyrie;
using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;
using std.types.{Fine, Fail};

micro instance_body_probe() -> i64 {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "sample", path: "source/main.v", source: r"""namespace sample;
structure A {}
structure B {}
micro retained<T>(x:T)->T { let g = micro()->T {return x}; return g() }
micro left(x:A)->A {return retained(retained(x))}
micro right(x:B)->B {return retained(x)}
""" }
    let mut parsed: [ValkyrieModule] = []
    match test_parse_valkyrie(unit.path, unit.source) {
        case Fine(module): parsed = [module]
        case Fail(_): return -1
    }
    let mut template: usize = 0
    while template < parsed⁅0⁆.functions.length() && parsed⁅0⁆.functions⁅template⁆.type_parameters.length() == 0 { template = template + 1 }
    if template >= parsed⁅0⁆.functions.length() { return -16 }
    let block: i32 = parsed⁅0⁆.functions⁅template⁆.body_block
    let mut analyzer: ValkyrieAnalyzer = ValkyrieAnalyzer::new([unit], parsed)
    if !analyzer.analyze() { return -11 }
    if analyzer.modules().length() != 1 || analyzer.annotations().length() != 1
        || analyzer._units.length() != 1 || analyzer._unit_package_ids.length() != 1
        || analyzer._module_function_symbols.length() != 1 || analyzer._import_path_tables.length() != 1 { return -2 }
    if analyzer.specialization_count() != 2 || analyzer.specialization_reused() < 1 { return -3 }
    if parsed⁅0⁆.functions⁅template⁆.type_parameters.length() != 1 || parsed⁅0⁆.functions⁅template⁆.body_block != block { return -17 }
    let result: ValkyrieCompileResult = valkyrie_run_frontend([unit])
    if !result.success { return -12 }
    if result.parsed_modules.length() != 1 || result.instances.length() != 2 || result.hir_modules.length() != 3 { return -4 }
    let mut m: usize = 1
    while m < result.hir_modules.length() {
        if result.hir_modules⁅m⁆.source_index != 0 || result.hir_modules⁅m⁆.structures.length() != 0
            || result.hir_modules⁅m⁆.imports.length() != 0 { return -5 }
        m = m + 1
    }
    let mut i: usize = 0
    while i < result.instances.length() {
        let owner: usize = result.instances⁅i⁆.body.index
        let mut bodies: usize = 0
        let mut captures: usize = 0
        m = 0
        while m < result.mir_modules.length() {
            let functions: [MirFunction] = result.mir_modules⁅m⁆.functions
            let mut j: usize = 0
            while j < functions.length() {
                let f: MirFunction = functions⁅j⁆
                if f.declaration.index == owner { bodies = bodies + 1 }
                if f.captures.length() == 1 && f.captures⁅0⁆.source.owner.index == owner {
                    if f.captures⁅0⁆.ty.value != result.instances⁅i⁆.key.argument_types⁅0⁆.value { return -6 }
                    captures = captures + 1
                }
                j = j + 1
            }
            m = m + 1
        }
        if bodies != 1 || captures != 1 { return -7 }
        i = i + 1
    }
    let recursive: ValkyrieCompileResult = valkyrie_run_frontend([ValkyrieSourceUnit { package_name: "sample", path: "same.v",
        source: r"namespace sample; structure A {} micro same<T>(x:T)->T{return same(x)} micro run(x:A)->A{return same(x)}" }])
    if !recursive.success || recursive.instances.length() != 1 || recursive.hir_modules.length() != 2 { return -8 }
    let collision: ValkyrieCompileResult = valkyrie_run_frontend([ValkyrieSourceUnit { package_name: "sample", path: "collision.v",
        source: r"namespace sample; structure T {} structure Box { value:T } micro read<T>(x:T)->T{return x.value} micro run(x:Box)->Box{return read(x)}" }])
    if collision.success || collision.instances.length() != 0 || collision.error.code != "valkyrie.typecheck.return_mismatch" { return -9 }
    let field: ValkyrieCompileResult = valkyrie_run_frontend([ValkyrieSourceUnit { package_name: "sample", path: "field.v",
        source: r"namespace sample; structure T {} structure Box { value:T } micro read<T>(x:T)->sample.T{return x.value} micro run(x:Box)->T{return read(x)}" }])
    if !field.success { return -13 }
    let narrow: ValkyrieCompileResult = valkyrie_run_frontend([ValkyrieSourceUnit { package_name: "sample", path: "narrow.v",
        source: r"namespace sample; structure T {} [primitive(integer.signed(3))] structure Word {} micro three<T>(x:T)->T{return 3} micro run(x:Word)->Word{return three(x)}" }])
    if !narrow.success { return -14 }
    let overflow: ValkyrieCompileResult = valkyrie_run_frontend([ValkyrieSourceUnit { package_name: "sample", path: "overflow.v",
        source: r"namespace sample; [primitive(integer.unsigned(24))] structure T {} [primitive(integer.signed(3))] structure Word {} micro four<T>(x:T)->T{return 4} micro run(x:Word)->Word{return four(x)}" }])
    if overflow.success || overflow.error.code != "valkyrie.typecheck.integer_literal_range" { return -15 }
    return 42
}

[test]
micro `instance bodies share only their definition file and keep separate capture owners`() {
    if instance_body_probe() != 42 { panic("instance body isolation failed") }
}
