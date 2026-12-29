namespace std.data.text.msil;

# std.data.text.msil — MSIL/ILASM 文本格式包。
#
# 词法段 `lex_msil(TextSource) -> DataOutcome<TokenStream<MsilTokenKind>>`。
# 旧浅层 token 扫描 builder 已清退；结构模型由后续 CST 驱动实现负责。
# 诊断统一收敛到 `std.diagnostic::Diagnostic`；词素按 span 从快照切回，不另存文本表。
