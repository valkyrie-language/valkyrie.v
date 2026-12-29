namespace std.data.text.wat;

# std.data.text.wat — WAT 文本格式包。
#
# 词法段 `lex_wat(TextSource) -> DataOutcome<TokenStream<WatTokenKind>>`。
# 旧 token 扫描 builder 与无结构根解析已清退；语法与 CST/AST 提取待正式实现。
# 诊断统一收敛到 `std.diagnostic::Diagnostic`；词素按 span 从快照切回，不另存文本表。
