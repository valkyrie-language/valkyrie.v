namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.data.text.{SyntaxTree, TextSource};

# 文档级解析结果与事件构树 CST。
# 树容器用 `ValkyrieSyntaxKind`，叶子用 `ValkyrieTokenKind`；叶保存相对文本长度，
# 不存绝对位置。CST 由解析路径经 `SyntaxBuilder` 逐事件提交产生（节点 / 叶 / 缺失 / 污染），
# 不再由 token 序列平铺重建，也不做区间回填。`module` 与 CST 由同一解析流程
# 同批填装，不从原文二次重扫。
structure ValkyrieParsedDocument {
    module: ValkyrieModule
    diagnostics: [ValkyrieDiagnostic]
    cst: SyntaxTree<ValkyrieTokenKind, ValkyrieSyntaxKind>
    source: TextSource
}

# 文档级三态结果：没有诊断时为 Fine，带污染/缺失但仍可查询后续声明时为 Partial，
# 只有无法构造任何文档结构时才为 Failed。诊断全部保留，不按首错截断。
unite ValkyrieDocumentParseResult {
    [tag(0)]
    [constructor]
    Fine { document: ValkyrieParsedDocument }
    [tag(1)]
    [constructor]
    Partial { document: ValkyrieParsedDocument }
    [tag(2)]
    [constructor]
    Failed { diagnostics: [ValkyrieDiagnostic] }
}
