namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie;

micro callable_case(body: utf8) -> utf8 {
    let library: utf8 = r"""namespace lib;
[primitive(integer.signed(3))] structure Word {}
structure Box { f: micro(Word)->Word }
type Callback = micro(Word)->Word;
micro keep(x:Word)->Word{return x}
type Map<T> = micro(T)->Word;
structure Holder<T> { f: micro(T)->Word }
micro give()->Word{return 1}
unite Slot<T> { Empty, [constructor] Full { value:T } }
structure Envelope { entry: Slot<Word> }
"""
    let app: utf8 = r"""namespace app; using lib.{Box, Callback, Map, Holder, keep, give, Envelope, Slot}; [primitive(integer.signed(64))] structure Word {}
unite Other<T> { Empty, [constructor] Full { value:T } }
"""
    let result: ValkyrieCompileResult = valkyrie_run_frontend_with_graph([
        ValkyrieSourceUnit { package_name: "lib", path: "lib.v", source: library },
        ValkyrieSourceUnit { package_name: "app", path: "app.v", source: app ++ body }
    ], ["lib", "app"], [ValkyriePackageEdge { from_id: "app", local_name: "lib", to_id: "lib" }], false)
    if !result.success { return result.error.code }
    return "ok"
}

micro callable_identity_probe() -> i64 {
    if callable_case(r"micro run(b:Box)->lib.Word{return b.f(3)}") != "ok" { return -1 }
    if callable_case(r"micro run(b:Box)->lib.Word{return b.f(4)}") != "valkyrie.typecheck.integer_literal_range" { return -2 }
    if callable_case(r"micro run(b:Box,x:Word)->lib.Word{return b.f(x)}") != "valkyrie.typecheck.function_value_call_args" { return -3 }
    if callable_case(r"micro run(b:Box)->lib.Word{let g=b.f;return g(3)}") != "ok" { return -4 }
    if callable_case(r"micro run(b:Callback)->lib.Word{return b(3)}") != "ok" { return -5 }
    if callable_case(r"micro run(x:Word)->lib.Word{let f=keep;return f(x)}") != "valkyrie.typecheck.function_value_call_args" { return -6 }
    if callable_case(r"micro run()->lib.Word{let f:Callback=keep;return f(3)}") != "ok" { return -7 }
    if callable_case(r"micro run(g:Holder<Word>,x:Word)->lib.Word{return g.f(x)}") != "ok" { return -8 }
    if callable_case(r"micro run(g:Map<Word>)->lib.Word{return g(give())}") != "valkyrie.typecheck.function_value_call_args" { return -9 }
    if callable_case(r"micro run(g:Map<Word>,x:Word)->lib.Word{return g(x)}") != "ok" { return -10 }
    if callable_case(r"micro run(b:Box)->lib.Word{let h=micro(){let f=micro(){return b.f(3)}; f()};return h()}") != "ok" { return -11 }
    if callable_case(r"micro run(b:Box)->lib.Word{let h=micro()->Word{b.f(3)};return h()}") != "valkyrie.typecheck.return_mismatch" { return -12 }
    if callable_case(r"micro run()->lib.Word{let h:micro()->lib.Word=micro(){return 4};return h()}") != "valkyrie.typecheck.integer_literal_range" { return -13 }
    if callable_case(r"micro run(f:micro(Callback)->lib.Word)->lib.Word{return f(micro(x:lib.Word){x})}") != "ok" { return -14 }
    if callable_case(r"micro run(b:Box)->lib.Word{return b.f()}") != "valkyrie.typecheck.function_value_call_arity" { return -15 }
    if callable_case(r"micro run()->Box{return Box{f:keep}}") != "ok" { return -16 }
    if callable_case(r"micro run()->Envelope{return Envelope{entry:Empty}}") != "ok" { return -17 }
    if callable_case(r"micro run()->Envelope{return Envelope{entry:Full(3)}}") != "ok" { return -18 }
    if callable_case(r"micro run()->Envelope{return Envelope{entry:Full(4)}}") != "valkyrie.typecheck.integer_literal_range" { return -19 }
    if callable_case(r"micro run(x:Word)->Envelope{return Envelope{entry:Full(x)}}") != "valkyrie.typecheck.variant_construction_args" { return -20 }
    if callable_case(r"micro run()->Envelope{return Envelope{entry:Full{value:3}}}") != "ok" { return -21 }
    if callable_case(r"micro run(x:Word)->Envelope{return Envelope{entry:Full{value:x}}}") != "valkyrie.typecheck.variant_field_type" { return -22 }
    if callable_case(r"micro run()->Word{let x=Empty;return 1}") != "valkyrie.typecheck.ambiguous_variant_construction" { return -23 }
    if callable_case(r"micro run()->lib.Word{let f=micro()->lib.Word{return};return f()}") != "valkyrie.typecheck.return_missing" { return -24 }
    return 42
}

[test]
micro `callables and variant payloads retain the declaring scope across packages`() {
    if callable_identity_probe() != 42 { panic("cross-package identity mismatch") }
}
