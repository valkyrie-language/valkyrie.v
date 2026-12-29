namespace std.data.text.valkyrie.test;

using std.data.text.valkyrie;
using std.types.{Fine, Fail};

micro declaration_bounds_probe() -> i64 {
    let source: utf8 = r'''namespace sample;
structure Entry<T: api::Marked, U> where U: Iter<Item = Pair<T,[U]>> & Sized {
    value: U
}
class Holder<T> where T: api::Marked {
    micro read<U: Reader>(self, x: U): T where U: Other
    micro sibling(self): T
}
unite Container⟨T⟩ where T: Clone {
    Single { item: T }, Multiple { items: [T] }
}
trait Resource<T: Clone>: Base<T> where T: api::Marked + Writer {
    type Item;
    micro read(self): T
}
type View<T: Reader> where T: Iter<Item = Box<T>> = [T];
[export] micro next(): T { return value }
'''
    let m: ValkyrieModule = match test_parse_valkyrie("types.v", source) {
        case Fine(module): module
        case Fail(_): return -1
    }
    if m.structures.length() != 3 || m.unites.length() != 1 || m.traits.length() != 1 { return -2 }
    let entry: ValkyrieStructure = m.structures⁅0⁆
    if entry.bounds.length() != 3 || entry.fields.length() != 1 || entry.fields⁅0⁆.ty != "U" { return -3 }
    let iter: ValkyrieTypeBound = entry.bounds⁅1⁆
    if iter.parameter != "U" || iter.trait_name != "Iter" || iter.arguments.length() != 1 { return -4 }
    if iter.arguments⁅0⁆.label != "Item" || iter.arguments⁅0⁆.ty != "Pair<T,[U]>" { return -5 }
    if source.slice(iter.span.start, iter.span.stop - iter.span.start) != "Iter<Item = Pair<T,[U]>>" { return -6 }
    if entry.bounds⁅2⁆.parameter != "U" || entry.bounds⁅2⁆.trait_name != "Sized" { return -7 }
    let holder: ValkyrieStructure = m.structures⁅1⁆
    if !holder.is_class || holder.bounds.length() != 1 || holder.bounds⁅0⁆.trait_name != "api.Marked" { return -8 }
    if entry.bounds⁅0⁆.trait_name != holder.bounds⁅0⁆.trait_name || entry.bounds⁅0⁆.parameter != holder.bounds⁅0⁆.parameter { return -9 }
    if m.functions.length() != 4 || m.functions⁅0⁆.has_body || m.functions⁅0⁆.bounds.length() != 2 { return -10 }
    if m.functions⁅1⁆.bounds.length() != 0 || m.functions⁅1⁆.name.name != "sibling" { return -11 }
    let container: ValkyrieUnite = m.unites⁅0⁆
    if container.bounds.length() != 1 || container.bounds⁅0⁆.trait_name != "Clone" || container.variants.length() != 2 { return -12 }
    let resource: ValkyrieTrait = m.traits⁅0⁆
    if resource.bounds.length() != 3 || resource.members.length() != 1 || resource.assoc_names.length() != 1 { return -13 }
    if resource.bounds⁅0⁆.trait_name != "Clone" || resource.bounds⁅1⁆.trait_name != "api.Marked" || resource.bounds⁅2⁆.trait_name != "Writer" { return -14 }
    let alias: ValkyrieStructure = m.structures⁅2⁆
    if !alias.is_alias || alias.bounds.length() != 2 || alias.fields⁅0⁆.ty != "[T]" { return -15 }
    if alias.bounds⁅1⁆.arguments⁅0⁆.ty != "Box<T>" || alias.bounds⁅0⁆.trait_name != "Reader" { return -16 }
    if m.functions⁅3⁆.name.name != "next" || !m.functions⁅3⁆.has_body || m.functions⁅3⁆.attributes.length() != 1 { return -17 }
    let invalid: [utf8] = [
        r"structure Broken<T> where T: {}",
        r"class Broken<T> where T Reader {}",
        r"unite Broken<T> where T: Reader;",
        r"trait Broken<T>: Base where T: Reader & {}",
        r"type Broken<T> where T: Iter<Item = > = T;",
        r"type Broken<T> where T: Reader; micro next(): T {}"
    ]
    let mut i: usize = 0
    while i < invalid.length() {
        match test_parse_valkyrie("bad.v", invalid⁅i⁆) {
            case Fine(_): return -18 - (i as i64)
            case Fail(_): ()
        }
        i = i + 1
    }
    return 42
}

[test]
micro type_declarations_keep_parameter_bounds_without_consuming_their_bodies() -> unit {
    if declaration_bounds_probe() != 42 { panic("type declaration requirements lost") }
}
