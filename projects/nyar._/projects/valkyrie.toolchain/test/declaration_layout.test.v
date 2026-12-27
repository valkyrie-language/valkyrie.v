namespace valkyrie.toolchain.test;

using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using valkyrie.toolchain;
using std.types.{Fine, Fail};
using std.collection.{HashMap};

micro declaration_layout_probe() -> i64 {
    let source: utf8 = r"""namespace sample;
[primitive(integer.signed(64))] structure Word {}
type Alias = Word;
[primitive(integer.signed(64))] class Box {}
[primitive(integer.signed(64))] structure Pair { first:Word, second:Word }
[primitive(logic.boolean())] structure Flag {}
[primitive(logic.boolean())] class Switch {}
[primitive(text.utf8_value())] structure Span {}
[primitive(text.utf8_value())] class Text { owner:Word }
enums State {
    Ready
    Done
}
micro select_word(w:Alias, b:Box, p:Pair, f:Flag, s:Switch, v:Span, t:Text, state:State)->Word { return w }
"""
    let result: ValkyrieCompileResult = valkyrie_run_frontend([ValkyrieSourceUnit { package_name: "sample", path: "layout.v", source: source }])
    if !result.success || result.mir_modules.length() != 1 { return -1 }
    let module: MirModule = result.mir_modules⁅0⁆
    let table: TypeTable = module.type_table
    let args: [MirParam] = module.functions⁅0⁆.params
    let records: HashMap<u64, NodeRecordBinding> = match node_record_bindings(result.mir_modules, empty_node_type_hosts()) {
        case Fail(error): return -7
        case Fine(value): value
    }
    let word: TypeId = args⁅0⁆.ty
    if !node_i64_carrier(table, word) || win64_c_scalar(table, word).is_none() { return -2 }
    let mut i: usize = 1
    while i < 3 {
        let ty: TypeId = args⁅i⁆.ty
        if !type_table_is_integer(table, ty) || node_word_result(records, table, ty) || win64_c_scalar(table, ty).is_some() { return -3 }
        i = i + 1
    }
    if !x64_word_boolean(table, args⁅3⁆.ty) || !type_table_is_bool(table, args⁅4⁆.ty) { return -4 }
    if node_word_result(records, table, args⁅4⁆.ty) || win64_c_scalar(table, args⁅4⁆.ty).is_some() { return -5 }
    if !node_utf8_span(table, args⁅5⁆.ty) || !type_table_is_utf8(table, args⁅6⁆.ty) || node_utf8_span(table, args⁅6⁆.ty) { return -6 }
    if !node_word_result(records, table, args⁅7⁆.ty) || win64_c_scalar(table, args⁅7⁆.ty).is_some() { return -11 }
    match node_value_width(records, table, args⁅2⁆.ty) {
        case Fine(width): if width != 2 { return -8 }
        case Fail(error): return -9
    }
    match node_value_width(records, table, args⁅1⁆.ty) {
        case Fine(width): return -10
        case Fail(error): ()
    }
    return 42
}

[test]
micro test_declaration_layout() {
    if declaration_layout_probe() != 42 { panic("analysis facts replaced declaration shape") }
}
