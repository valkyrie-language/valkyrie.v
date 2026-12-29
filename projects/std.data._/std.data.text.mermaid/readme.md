# std.data.text.mermaid

mermaid 子集格式包：`mermaid_lex` → `mermaid_parse_source` 产出语句级无损语法树；图场景材料装配与 SVG 发射归 `document.mermaid` 适配器。

## 定位

- flowchart 子集：`graph TD/TB` / `flowchart TD/TB` 头；`A[Label] --> B[Label]`、
  `A -->|label| B`、裸节点语句、`%%` 注释；节点 v0 仅矩形（`[...]`）
- sequence 子集：`sequenceDiagram` 头；`A->>B: message`、自消息、`participant X as Label`
- 产物：语句级 `SyntaxNode` 语法树；`PlotDecl`/`PlotEdge` 材料映射与布局归 `document.mermaid` 适配器
- 合同：std.data 三段——`TextSource` 快照 + `TokenStream<MermaidTokenKind>`，`DataOutcome` 三态，不首错返回

## 失败模型

- 非法字符/孤立箭头：`Illegal` token + `mermaid.lex.*`，继续扫描
- 无法归类的语句：`Poison` 挂起 + `mermaid.parse.unexpected_statement`，跳过继续

## 边界

- 不支持的形态（其余箭头/节点形状、子图、note/alt/loop 等）按未支持处理，不猜测
- 布局与 SVG 发射归 `document.plot`；本包只做词法与语法树
