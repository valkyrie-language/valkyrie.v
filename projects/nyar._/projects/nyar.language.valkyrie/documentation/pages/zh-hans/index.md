# nyar.language.valkyrie 文档

`nyar.language.valkyrie` 是 Valkyrie 具体语言的独立实现包，说明其语言语义所有权及接入 `nyar` 会话与发射服务的边界。

## 目录

- [前端契约](./frontend-contract.md)
- [工作流](./workflow.md)
- [源码布局](./source-layout.md)

## 范围

- 说明 `nyar.language.valkyrie` 在 `valkyrie.v` / `nyar` 体系中的语言实现定位
- 说明语言检查如何按需使用 Nyar 的分析、优化及专门化机制，以及如何通过受检接口接入目标发射服务
- 说明 `projects/nyar.language.valkyrie/source/*` 的组织方式与边界

## 不在本文档内展开的内容

- `nyar` 元优化核心本身的完整定义
- 具体某个目标家族的 backend input 与编码细节
- 具体 VM 家族的运行时约束
- 标准库与 adaptor 的完整绑定表

## 与 `nyar` 文档的区别

- `projects/nyar/documentation/pages/zh-hans`：定义 `nyar` 元优化核心
- `projects/nyar.language.valkyrie/documentation/pages/zh-hans`：定义语言前端如何接入该核心
