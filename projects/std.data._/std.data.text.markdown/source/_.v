namespace std.data.text.markdown;

# Markdown 格式包：词法、块级语法树、源映射、安全写回与诊断。
# 本包只实现格式文法、结构模型、结构约束与无损回写；文档渲染、绘图、排版、
# 编号与产品组装归上层 `document.*` 适配器，格式包不反向依赖产品渲染/绘图包。
# 位置一律走 `std.diagnostic::Span`，绑定在不可变 `TextSource` 快照上，不另设局部 span。
