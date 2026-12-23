# 目标降级与机器表示边界

## 概述

本文说明语言侧已验证事实如何进入目标发射器，以及发射器内部按职责组织的数据与流程。`LIR`、`LLIR` 只作为编译理论中的相对层级描述，不作为工程模块、公共协议或类型命名。

- 语言的最后一级 IR 归具体语言所有：Valkyrie 拥有自己的 HIR/MIR。
- 发射器拥有各自目标的表示与发射过程：Native 使用机器函数、块、值和指令；Wasm/JVM/CLR/OVM/文本各用自身领域对象。
- 两者之间不建立公共 LIR、公共 God IR 或 `nyar.lir`/`nyar.llir`。

## 工作流程

每个方框表达的是一项工作，不要求每项工作都产生一种新的 IR：

```text
Valkyrie 已验证 MIR
  → 语言侧操作投影
  → 目标构造服务
  → 机器函数、块、值与调用
  → 指令选择
  → 寄存器与栈帧分配
  → 具体 ISA 指令
  → 指令编码
  → 布局与链接
  → 目标制品
```

寄存器分配可以直接修改已有机器函数，或只产出 `RegisterAllocation` 映射；无需为表示“已分配寄存器”再定义一套 `PostAllocationLir`。是否需要独立表示，由数据结构、不变量和算法需求决定，而不是预设层级名称。

## 命名规则

| 名称 | 用途 |
|---|---|
| `HIR` / `MIR` | 具体语言拥有的高级/中级中间表示 |
| `Emitter` | 目标发射服务 |
| `Machine` | Native 内部机器层对象与处理（`NativeFunction`、`NativeBlock`、`NativeInstruction`） |
| `Instruction` | 具体目标指令（`X64Instruction`、`WasmInstruction`、`JvmInstruction` 等） |
| `Layout` | 存储与物理布局 |
| `Link` | 定义、引用、链接与重定位 |
| `Encoding` | 确定格式的编码 |

各目标直接使用领域术语，不强制所有目标都有 `Function`/`Block`/`Instruction` 基类或公共节点：CSS 发射器没有寄存器与栈帧，文本发射器不需要机器块。

## 公开接口边界

公共协议不暴露统一 `Lir` 类型，也不要求统一 `lower_to_lir/optimize_lir/emit_lir` 阶段。Native 目标构造接口按需提供 `declare_function/create_block/parameter/integer_binary/compare/call/load/store/terminate/finish`；文本发射器可直接提供 `create_module/emit_declaration/emit_statement/finish`。接口只规定构造能力与制品结果，内部可自由缓冲、分析、布局、重排与回填。

## 禁止事项

- 建立 `nyar.emitter/source/native/lir`、`nyar.lir`、`nyar.llir` 或公共 LIR 节点体系。
- 用 LIR/LLIR 统一表达本应属于编码、容器、宿主装配或语言语义的细节。
- 让发射器反向依赖语言类型或根据名称/文本猜测语言语义。
- 为了目录结构漂亮预建未实现目标（ARM64/Wasm/JVM/CLR/OVM 等）的空壳目录。
- 把语言私有 IR 复制成目标公共 IR 再层层一对一转换。

真正稳定的边界是：具体语言拥有语义、类型、绑定与私有 IR；目标构造服务提供受检构造能力；目标发射器拥有自己的机器表示、指令选择、布局、编码与链接。