namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie;
using std.data.{new_data_source_identity};
using std.data.text.{new_syntax_tree_view, text_source_new};
using std.data.text.valkyrie::{parse_valkyrie_document, ValkyrieDocumentParseResult};

[test]
micro macro_binding_reads_cst_tokens_instead_of_source_slices() -> unit {
    let source: utf8 = r"""namespace sample;
# Textual @ghost(1) in a comment is never a macro call.
macro @compose(macro first: i32, mut second: i32) -> i32 {
    return first + second
}
micro caller() -> i32 {
    return @compose(20, 22)
}
"""
    let snapshot = text_source_new(new_data_source_identity(903, "macro-cst"), 0, source)
    match parse_valkyrie_document("<macro-cst>", snapshot) {
        case Fine(document):
            match new_syntax_tree_view(document.cst, document.source) {
                case Some(view):
                    let expansion: ValkyrieMacroExpansion = valkyrie_macro_expand(view)
                    if expansion.bindings.length() != 1 {
                        panic("expected one structured macro binding")
                    }
                    let binding: ValkyrieMacroBinding = expansion.bindings⁅0⁆
                    if binding.name != "compose" || binding.parameters.length() != 2 {
                        panic("macro name and parameters must come from CST tokens")
                    }
                    if binding.parameters⁅0⁆ != "first" || binding.parameters⁅1⁆ != "second" {
                        panic("macro parameter modifiers must not enter parameter identities")
                    }
                    if !binding.requires_at {
                        panic("macro @compose must record that @ call syntax is required")
                    }
                    if expansion.references.length() != 1 || expansion.references⁅0⁆.name != "compose" {
                        panic("comment text must not become a macro reference")
                    }
                    if expansion.reference_bindings.length() != 1 {
                        panic("bound reference must resolve to its definition binding identity")
                    }
                    if expansion.diagnostics.length() != 1 || expansion.diagnostics⁅0⁆.code != "valkyrie.macro.body_stage_eval_required" {
                        panic("bound macro with unavailable stage evaluator must report precise body_stage_eval_required code")
                    }
                case None:
                    panic("macro fixture CST view must bind its source")
            }
        case Partial(document):
            panic("macro fixture must parse without recovery")
        case Failed(diagnostics):
            panic("macro fixture must parse")
    }
}
