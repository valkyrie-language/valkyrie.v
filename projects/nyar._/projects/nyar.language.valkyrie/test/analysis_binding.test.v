namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie;
using nyar.analysis.model;
using nyar.analysis.integer;
using nyar.analysis.integer.{IntegerMagnitude};
using std.types.{Option};

micro install_bounded_constant(mut bindings: ValkyrieModelBindings) -> unit {
    bindings.declare(ModelConstructor {
        path: "sample.bounded_constant", arity: 2,
        run: micro(publication: ModelPublication, arguments: [AnalysisValueId]) -> bool {
            let domain: Option<IntegerDomain> = bindings.integer_input(arguments⁅0⁆)
            let value: Option<IntegerMagnitude> = bindings.magnitude_input(arguments⁅1⁆)
            if domain.is_none() || value.is_none() { return false }
            return integer_magnitude_fits(value.unwrap(), domain.unwrap())
        }
    })
}

micro check_bounded_constant(source: utf8, extensions: [AnalysisExtension]) -> utf8 {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "sample", path: "main.v", source: "namespace sample; " ++ source }
    let result: ValkyrieCompileResult = valkyrie_run_frontend_with_analysis([unit], [], [], false, extensions)
    if result.success { return "" }
    return result.error.code
}

micro model_check(source: utf8) -> utf8 {
    let result: ValkyrieCompileResult = valkyrie_run_frontend([
        ValkyrieSourceUnit { package_name: "sample", path: "main.v", source: "namespace sample; " ++ source }
    ])
    if result.success { return "" }
    return result.error.code
}

micro analysis_binding_probe() -> i64 {
    let domain: utf8 = r"[primitive(integer.signed(24))] structure T {} "
    let add: utf8 = r"micro add(x:T,y:T)->T{return x + y}"
    if model_check(domain ++ add) != "valkyrie.typecheck.unresolved_method" { return -1 }
    if model_check(domain ++ r"imply T { infix `+`(self,y:T):T{return y} } " ++ add) != "" { return -2 }
    if model_check(domain ++ r"micro max()->T{return 8388607}") != "" { return -3 }
    if model_check(domain ++ r"micro too_large()->T{return 8388608}") != "valkyrie.typecheck.integer_literal_range" { return -4 }
    if model_check(domain ++ r"[primitive(integer.signed(24))] structure U {} micro f(x:T)->U{return x}") != "valkyrie.typecheck.return_mismatch" { return -5 }
    if model_check(r"[primitive(integer.unsigned(256))] structure Wide {} micro wide()->Wide{return 18446744073709551616}") != "" { return -6 }
    if model_check(r"[primitive(integer.signed(0))] structure T {}") != "valkyrie.bind.invalid_model" { return -7 }
    if model_check(r"[primitive(integer.missing(24))] structure T {}") != "valkyrie.bind.invalid_model" { return -8 }
    if model_check(r"[primitive(integer.signed)] structure T {}") != "valkyrie.bind.invalid_model" { return -9 }
    if model_check(r"[primitive(integer.signed(3))] micro f() {}") != "valkyrie.bind.invalid_model" { return -10 }
    if model_check(domain ++ r"micro forged()->T{return T {}}") != "valkyrie.typecheck.hidden_representation" { return -11 }
    if model_check(r"[opaque] structure H {} micro forged()->H{return H {}}") != "valkyrie.typecheck.hidden_representation" { return -12 }
    let logic: utf8 = r"micro run(x:T)->T{return x && x}"
    if model_check(domain ++ logic) != "valkyrie.typecheck.unresolved_method" { return -13 }
    if model_check(domain ++ r"imply T { infix `&&`(self, rhs:micro()->T):T{return rhs()} } " ++ logic) != "" { return -14 }
    if model_check(domain ++ r"[host_contract] micro read(x:T):T [host_provider(sample::read)] micro empty(x:T):T {}") != "valkyrie.bind.invalid_provider" { return -15 }
    if model_check(r"[primitive(24)] structure T {}") != "valkyrie.bind.invalid_model" { return -16 }
    if model_check(r"[primitive(integer.signed(logic.boolean()))] structure T {}") != "valkyrie.bind.invalid_model" { return -17 }
    if model_check(r"[primitive(integer.signed(18446744073709551617))] structure T {}") != "valkyrie.bind.invalid_model" { return -18 }
    let extension: AnalysisExtension = AnalysisExtension {
        install: micro(bindings: ValkyrieModelBindings) -> unit { install_bounded_constant(bindings) }
    }
    let wide: utf8 = r"[primitive(sample.bounded_constant(integer.unsigned(256), 18446744073709551616))] structure Wide {}"
    let narrow: utf8 = r"[primitive(sample.bounded_constant(integer.unsigned(3), 18446744073709551616))] structure Narrow {}"
    if check_bounded_constant(wide, [extension]) != "" { return -19 }
    if check_bounded_constant(narrow, [extension]) != "valkyrie.bind.invalid_model" { return -20 }
    if check_bounded_constant(wide, []) != "valkyrie.bind.invalid_model" { return -21 }
    if check_bounded_constant(wide, [extension, extension]) != "valkyrie.bind.invalid_model" { return -22 }
    let contract: utf8 = domain ++ r"[host_contract] micro read(x:T):T "
    if model_check(contract ++ r"[host_provider(sample::missing)] micro provide(x:T):T{return x}") != "valkyrie.bind.unresolved_contract" { return -23 }
    if model_check(contract ++ r"[host_provider(sample::read)] micro provide(x:T,y:T):T{return x}") != "valkyrie.typecheck.provider_signature" { return -24 }
    if model_check(contract ++ r"[host_provider(sample::read())] micro provide(x:T):T{return x}") != "valkyrie.bind.invalid_provider" { return -25 }
    if model_check(contract ++ r"[host_provider(sample.read)] micro provide(x:T):T{return x} micro run(x:T):T{return read(x)}") != "" { return -26 }
    if model_check(contract ++ r"[host_provider(sam::ple::read)] micro provide(x:T):T{return x}") != "valkyrie.bind.unresolved_contract" { return -27 }
    if valkyrie_namespace_path_equal("ab.c", "a::bc") || valkyrie_namespace_is_prefix("ab.c", "a.bc.d") { return -28 }
    if !valkyrie_namespace_path_equal("ab.c", "ab::c") || !valkyrie_namespace_is_prefix("ab::c", "ab.c.d") { return -29 }
    let api: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "api", path: "api.v", source: r"namespace api.inner; [host_contract] private micro read<T>(x:T):T" }
    let adapter: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "platform", path: "host.v", source: r"namespace platform; [host_provider(lib::inner::read)] micro provide<U>(x:U):U{return x}" }
    let edge: ValkyriePackageEdge = ValkyriePackageEdge { from_id: "host", local_name: "lib", to_id: "one" }
    let other: ValkyriePackageEdge = ValkyriePackageEdge { from_id: "host", local_name: "lib", to_id: "two" }
    let units: [ValkyrieSourceUnit] = [api, api, adapter]
    let ids: [utf8] = ["one", "two", "host"]
    if !valkyrie_run_frontend_with_graph(units, ids, [edge], false).success { return -30 }
    if valkyrie_run_frontend_with_graph(units, ids, [], false).error.code != "valkyrie.bind.unresolved_contract" { return -31 }
    if valkyrie_run_frontend_with_graph(units, ids, [edge, other], false).error.code != "valkyrie.bind.ambiguous_contract" { return -32 }
    if model_check(domain ++ r"[host_contract] micro invalid(x:T):T {}") != "valkyrie.bind.invalid_contract" { return -33 }
    if model_check(domain ++ r"[host_contract] micro invalid(x:T):T {return x}") != "valkyrie.bind.invalid_contract" { return -34 }
    if model_check(domain ++ r"[host_contract(1)] micro invalid(x:T):T") != "valkyrie.bind.invalid_contract" { return -35 }
    if model_check(domain ++ r"[host_contract] [host_contract] micro invalid(x:T):T") != "valkyrie.bind.invalid_contract" { return -36 }
    if model_check(r"""[c("lib", "f")] micro unused<U>(x:U):U {}""") != "valkyrie.bind.invalid_c_import" { return -37 }
    if model_check(r"""[host_contract] [c("lib", "f")] micro unused<U>(x:U):U""") != "valkyrie.bind.invalid_c_import" { return -38 }
    if model_check(r"""[c("lib", "f")] [host_contract] micro unused<U>(x:U):U""") != "valkyrie.bind.invalid_contract" { return -39 }
    if model_check(r"""[c("lib", "")] micro unused<U>(x:U):U""") != "valkyrie.bind.invalid_c_import" { return -40 }
    if model_check(r"""[c("lib", "f")] [c("lib", "g")] micro unused<U>(x:U):U""") != "valkyrie.bind.invalid_c_import" { return -41 }
    if model_check(r"micro unused<U>(x:U):U") != "valkyrie.bind.missing_implementation" { return -42 }
    if model_check(domain ++ r"imply T { micro absent(self):T }") != "valkyrie.bind.missing_implementation" { return -43 }
    if model_check(r"trait Read { micro read(self):Self }") != "" { return -44 }
    if model_check(r"[unrecognized] micro unused<U>(x:U):U") != "valkyrie.bind.missing_implementation" { return -45 }
    if model_check(r"trait Mark {} structure Box<T: Mark> {}") != "" { return -46 }
    if model_check(domain ++ r"trait Mark {} micro need<U: Mark>(x:U):U {return x} micro f(x:T):T {return need(x)}") == "" { return -47 }
    if model_check(domain ++ r"trait Mark {} imply T: Mark {} micro need<U: Mark>(x:U):U {return x} micro f(x:T):T {return need(x)}") != "" { return -48 }
    return 42
}

[test]
micro `models supply facts but never operations or constructors`() {
    if analysis_binding_probe() != 42 { panic("analysis binding failed") }
}
