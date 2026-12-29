namespace std.data.text.valkyrie.test;

using std.data.text.valkyrie;
using std.types.{Fine, Fail};

micro bound_syntax_probe() -> i64 {
    let source: utf8 = r'''namespace api;
[host_contract] micro read<T>(x:T):T where T: Marker
micro f(n:i64)->i64 {return read(n)}
micro second<T,U>(x:T):U where T: api::Iter<Pair<T,U>, Item = Box<[U]>> & Reader + Writer, U: Mark⟨Item=T⟩;
[export] micro tail<T>(x:T):T where T: Iterator<Item = T> { return x }
'''
    let module: ValkyrieModule = match test_parse_valkyrie("bounds.v", source) {
        case Fine(value): value
        case Fail(_): return -1
    }
    if module.functions.length() != 4 { return -2 }
    let read: ValkyrieFunction = module.functions⁅0⁆
    if read.has_body || read.bounds.length() != 1 || read.bounds⁅0⁆.trait_name != "Marker" { return -3 }
    if read.bounds⁅0⁆.span.stop != read.span.stop || read.bounds⁅0⁆.arguments.length() != 0 { return -4 }
    if !module.functions⁅1⁆.has_body || module.functions⁅1⁆.name.name != "f" { return -5 }
    let second: ValkyrieFunction = module.functions⁅2⁆
    if second.has_body || second.bounds.length() != 4 { return -6 }
    let first: ValkyrieTypeBound = second.bounds⁅0⁆
    if first.parameter != "T" || first.trait_name != "api.Iter" || first.arguments.length() != 2 { return -7 }
    if source.slice(first.span.start, first.span.stop - first.span.start) != "api::Iter<Pair<T,U>, Item = Box<[U]>>" { return -8 }
    let key: ValkyrieBoundArgument = first.arguments⁅0⁆
    if key.label != "" || key.ty != "Pair<T,U>" { return -9 }
    let item: ValkyrieBoundArgument = first.arguments⁅1⁆
    if item.label != "Item" || item.ty != "Box<[U]>" { return -10 }
    if source.slice(item.span.start, item.span.stop - item.span.start) != "Item = Box<[U]>" { return -11 }
    if second.bounds⁅1⁆.trait_name != "Reader" || second.bounds⁅2⁆.trait_name != "Writer" { return -12 }
    let last: ValkyrieTypeBound = second.bounds⁅3⁆
    if last.parameter != "U" || last.arguments.length() != 1 || last.arguments⁅0⁆.label != "Item" { return -13 }
    let tail: ValkyrieFunction = module.functions⁅3⁆
    if !tail.has_body || tail.attributes.length() != 1 || tail.attributes⁅0⁆.name != "export" { return -14 }
    if tail.bounds.length() != 1 || tail.bounds⁅0⁆.arguments⁅0⁆.ty != "T" { return -15 }
    match test_parse_valkyrie("bad.v", "micro bad<T>(x:T):T where T: Mark<Item=>;") {
        case Fine(_): return -16
        case Fail(_): ()
    }
    match test_parse_valkyrie("bad.v", "micro bad<T>(x:T):T where T Marker;") {
        case Fine(_): return -17
        case Fail(error): if error.code != "valkyrie.parse.bound_colon" { return -18 }
    }
    match test_parse_valkyrie("inline.v", r"structure Box<T: Item> {} micro get<T: A + B<X, Y=Z>, U: C>(x:T):U where T: D;") {
        case Fail(_): return -19
        case Fine(parsed):
            if parsed.structures⁅0⁆.bounds⁅0⁆.trait_name != "Item" { return -20 }
            let requirements: [ValkyrieTypeBound] = parsed.functions⁅0⁆.bounds
            if requirements.length() != 4 || requirements⁅1⁆.arguments⁅1⁆.label != "Y" { return -21 }
            if requirements⁅2⁆.parameter != "U" || requirements⁅3⁆.trait_name != "D" { return -22 }
    }
    match test_parse_valkyrie("bad.v", "micro bad<T:>(x:T):T;") {
        case Fine(_): return -23
        case Fail(_): ()
    }
    return 42
}

[test]
micro where_clauses_stop_at_their_last_requirement() -> unit {
    if bound_syntax_probe() != 42 { panic("invalid bound syntax or declaration boundary") }
}
