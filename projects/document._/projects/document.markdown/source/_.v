namespace document.markdown;

# document.markdown — Markdown 产品装配适配器。
#
# 消费 `std.data.text.markdown` 产出的块级语法树，装配为 `document` 模型，
# 再经 `document.render` 发射 HTML；math / mermaid 扩展点在此拦截。
# 格式文法、结构模型与无损回写归格式包，本适配器不反向提供格式规则。
