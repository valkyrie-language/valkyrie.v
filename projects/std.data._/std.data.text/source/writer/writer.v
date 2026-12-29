namespace std.data.text;

using std.data.{DataOutcome, data_outcome_of, data_outcome_failed};
using std.data.text.{SyntaxTreeView, SyntaxNode, TextSource, syntax_tree_view_validate};
using std.diagnostic.{Diagnostic};
using std.text.{utf8, Utf8Builder};

# ---------- 无损重放 ----------

# 按绑定快照逐叶原样回写：保留 BOM、换行、注释、全部 trivia 与原词素；Missing
# 零宽不产出字符；Poison 外壳下的子节点完整保留。不接受调用方以任意同长字符串
# 代替源；树未覆盖源或结构自洽失败时返回 Failed，不静默截断。
micro write_lossless_tree<TokenKind, SyntaxKind>(view: SyntaxTreeView<TokenKind, SyntaxKind>) -> DataOutcome<utf8> {
    let diagnostics: [Diagnostic] = syntax_tree_view_validate(view)
    if diagnostics.length() != 0 {
        return data_outcome_failed::<utf8>(diagnostics)
    }
    let mut builder: Utf8Builder = Utf8Builder::new(view.source.byte_length)
    replay_syntax_node(view.tree.root, view.source, 0, builder)
    return data_outcome_of(builder.build())
}

private micro replay_syntax_node<K, N>(
    node: SyntaxNode<K, N>,
    source: TextSource,
    offset: usize,
    builder: Utf8Builder
) -> usize {
    match node {
        case Node(kind, text_length, children):
            let mut cursor: usize = offset
            let mut index: usize = 0
            while index < children.length() {
                cursor = replay_syntax_node(children⁅index⁆, source, cursor, builder)
                index = index + 1
            }
            return cursor
        case Token(kind, text_length):
            if text_length > 0 {
                builder.append(source.text.byte_slice(offset, text_length))
            }
            return offset + text_length
        case Missing(text_length, reason):
            return offset + text_length
        case Poison(text_length, children, reason):
            let mut cursor: usize = offset
            let mut index: usize = 0
            while index < children.length() {
                cursor = replay_syntax_node(children⁅index⁆, source, cursor, builder)
                index = index + 1
            }
            return cursor
    }
}

# ---------- 模型编码（独立接口） ----------

# 模型编码是格式自定义的独立能力，与无损重放、受检替换互不混入。编码器承诺按
# 格式等价关系重新读回；注释丢失、精度损失、未知字段处置不得暗中发生。项目
# 风格、自动修复、模板执行与重构意图归上层，不在本接口内。
trait ModelEncoder<Model, Options, Output> {
    micro encode(self, model: Model, options: Options) -> DataOutcome<Output>
}
