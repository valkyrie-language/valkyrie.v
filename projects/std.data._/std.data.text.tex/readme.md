# std.data.text.tex

TeX 数学子集格式包：`tex_lex` → `tex_parse_source` 产出无损语法树；数学 AST 映射归 `vutex` 适配器。

## 定位

- 子集：`\frac{a}{b}`、`\sqrt{a}`、上下标（`^`/`_`，可换序、同槽重复即诊断）、
  小写希腊字母命令、字母/数字/常见运算符、编组 `{ }`
- 产物：`SyntaxNode` 语法树；`vutex::MathNode` 数学 AST 由适配器映射（盒构造与 SVG 发射归 `vutex`）
- 合同：std.data 三段——`TextSource` 快照 + `TokenStream<TexTokenKind>`，`DataOutcome` 三态，
  不首错返回；`Space` 为 trivia，span 为码点偏移（半开区间）

## 失败模型

- 非法字符：`Illegal` token + `tex.lex.illegal_code_point`，继续扫描
- 未闭合编组/游离 `}`：`Missing`/`Poison` 占位 + `tex.parse.*`，继续
- 未知命令/环境：适配器降级为可见符号并登记 `tex.build.*`

## 边界

- 不做全 TeX；未支持命令不做语义猜测
- 排版内核（盒树、度量）归 `document.layout` / `vutex`
