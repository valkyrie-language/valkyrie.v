namespace std.data.text.dejavu;

# std.data.text.dejavu — dejavu 模板方言包。
#
# dejavu 是文本模板格式：定界符外为文本，`<% %>` 内为代码（插值与语句共用），
# `<# #>` 为注释。解析走 std.data.text 冻结合同：
#
#   lex_dejavu(source)                              -> DataOutcome<TokenStream<TemplateTokenKind>>
#
# 正式解析入口：parse_dejavu_document(source) -> DataOutcome<TemplateDocument>。
# 词素不复制进 token，按 span 从快照切回（无损）；文本/注释/代码标签与表达式均进入公共结构。
