# 源码布局

## 定位

`projects/nyar._/projects/nyar.language.valkyrie` 是 Valkyrie 具体语言的独立实现包。命名空间保持 `nyar.language.valkyrie`、`nyar.language.valkyrie.hir`、`nyar.language.valkyrie.mir`。

## 目录

```text
nyar.language.valkyrie/
├── legion.von
├── documentation/
├── locale/
├── source/
│   ├── compiler.v
│   ├── semantic*.v
│   ├── type_identity.v
│   ├── specialize.v
│   ├── hir/
│   ├── mir/
│   ├── format.v
│   ├── highlight.v
│   ├── lint.v
│   └── locale*.v
└── test/
```

`source/*` 直接承载 Valkyrie 源码，不再有 `source/valkyrie/` 重复层级，也不为尚未实现的语言预建空目录或空包。将来新增语言时建立自己的 `nyar.language.<language>` 包；目标实现属于 `nyar.emitter`，公共编译机制属于 `nyar`。

## 边界

- 语言包不依赖 `nyar.emitter`、x64、PE 等目标/格式实现，源码不出现寄存器、栈帧、PE RVA 等机器与容器概念。
- `nyar.emitter` 不依赖本语言包，不认识 Valkyrie 私有 AST、HIR、MIR、符号表或诊断类型。
- `nyar` 拥有会话、快照、查询、目标解析与构建调度；Legion 拥有工程策略与制品交付。
- 通用资源包格式、诊断 owner 目录与多语言呈现归 `nyar` / 二进制格式服务 / Legion；语言包只做语言语法与资源引用检查。
- 语言编译结果不包含最终目标制品字节；目标制品属于 `nyar.emitter`/`nyar` 构建结果。

## 维护要求

- 源码布局保持单语言包直接以 `source/` 为根。
- 不把语言私有中间层升级为全体系共享契约。
- 不在语言包内实现目标后端、GC 算法、宿主桥或工程编排。