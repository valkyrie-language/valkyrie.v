# nyar.language.valkyrie

`nyar.language.valkyrie` 是 Valkyrie 具体语言的独立实现包，命名空间为 `nyar.language.valkyrie`。

## 定位

- 承载 Valkyrie 的解析消费、语义分析、绑定、类型检查、特化、HIR/MIR 与私有 MIR 验证
- 保留 Valkyrie 语言级格式、高亮、检查与资源引用规则
- 通过受检接口与装配点接入 `nyar` 会话和 `nyar.emitter`，不拥有目标后端

## 不适合承载什么

- `nyar.emitter`、x64/PE/其他目标实现与宿主桥
- GC 堆、标记、清扫算法
- 构建调度与制品交付流程
- `nyar` 公共分析/优化机制或其他语言前端
- 把 Valkyrie 私有 MIR 抬升成公共语言 IR

## 与其他项目的关系

- `nyar`：会话、快照、查询、目标解析、构建调度与通用资源/诊断协议
- `nyar.analyzer` / `nyar.optimizer`：公共分析算法与优化机制
- `nyar.emitter`：目标发射、链接与宿主桥；反向不得依赖本包
- `nyar.package_manager` / `nyar.package_registry`：生态与交付层

## 目录

源码直接位于 `source/`，不再有 `source/valkyrie/` 重复层级。未实现语言不预建占位包；将来以 `nyar.language.<language>` 独立建立。