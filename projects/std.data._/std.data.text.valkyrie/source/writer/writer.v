namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.data.{DataOutcome, DataRevision, data_outcome_failed};
using std.data.text.{
    SyntaxTreeView, TextSource, TextEdit,
    new_syntax_tree_view, write_lossless_tree, apply_checked_replacement
};
using std.diagnostic.{Diagnostic, Error, new_span};
using std.types.{Option, Some, None};

# 无损 CST 源码回写：树与源快照绑定后，由 P3 无损重放逐叶切回；Poison 保留的
# 子节点照常回写，Missing 零宽不产出字符。结构写回与可选模型编码分开：这里只
# 处理树↔源，模型编码走独立的 `ModelEncoder` 接口，不把任意字符串接到任意树上。

micro write_valkyrie_cst(view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>) -> DataOutcome<utf8> {
    return write_lossless_tree::<ValkyrieTokenKind, ValkyrieSyntaxKind>(view)
}

micro write_valkyrie_document_cst(document: ValkyrieParsedDocument) -> DataOutcome<utf8> {
    match new_syntax_tree_view::<ValkyrieTokenKind, ValkyrieSyntaxKind>(document.cst, document.source) {
        case Some(view):
            return write_lossless_tree::<ValkyrieTokenKind, ValkyrieSyntaxKind>(view)
        case None:
            return data_outcome_failed::<utf8>([Diagnostic {
                code: "valkyrie.write.source_mismatch",
                severity: Error,
                message: "CST structure does not match the bound source snapshot",
                span: new_span(0, 0),
                related: new_span(0, 0)
            }])
    }
}

# 受检局部替换：在已绑定来源身份的源快照上按文本编辑应用，保留 trivia/宏语法/BOM/换行；
# 返回替换后的源快照与源映射（由调用方按需读取）。
micro valkyrie_apply_replacement(
    source: TextSource,
    expected_base_revision: DataRevision,
    edits: [TextEdit]
) -> DataOutcome<TextSource> {
    return apply_checked_replacement(source, expected_base_revision, edits)
}