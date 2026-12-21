# JS FFI 边界

## 概述

本文描述 `JavaScript` 绑定应该放在哪一层。核心原则是：`JS FFI` 属于宿主绑定与打包问题，不属于语言语义本身。

## 在管线中的位置

```mermaid
flowchart LR
    Semantics[Semantics]
    HIR[HIR]
    MIR[MIR]
    Partition[Partition]
    WasmLane[WASM Browser/Node Lane]
    BackendInput[Backend Input]
    Validate[Validate]
    Compile[Compile]
    Package[Package]

    Semantics --> HIR --> MIR --> Partition --> WasmLane --> BackendInput --> Validate --> Compile --> Package

    classDef phase fill:#f6f9fc,stroke:#8a9aad,stroke-width:1.2px,color:#1f2937;
    classDef boundary fill:#fff8e8,stroke:#d6a93d,stroke-width:1.2px,color:#5c4400;
    classDef delivery fill:#f3fbf6,stroke:#7fb77e,stroke-width:1.2px,color:#1f5130;

    class Semantics,HIR,MIR phase;
    class Partition,Validate boundary;
    class WasmLane,BackendInput,Compile,Package delivery;
```

`JavaScript` 相关绑定主要落在 `WASM Browser/Node` 这条路线的后半段，而不是公共前端。

## 前端需要确认什么

语义阶段只需要确认：

- 标注是否合法
- 参数和返回语义是否可绑定
- 调用是否需要宿主能力

这一步只确认“能不能绑定”，不生成具体宿主胶水。

## 后续阶段负责什么

### lane / backend

- 保留宿主绑定需要的最小事实
- 验证当前 family 是否支持对应绑定

### package

- 生成宿主胶水
- 组织模块依赖
- 产出 sidecar 和运行说明

也就是说，真正的 `JS glue` 属于交付层，不属于公共语义层。

```mermaid
flowchart TD
    Frontend[前端语义]
    LaneBackend[lane / backend]
    PackageStage[package]

    BindingLegal[标注是否合法]
    SignatureBinding[参数返回是否可绑定]
    MinFacts[保留最小绑定事实]
    SupportCheck[当前 family 是否支持]
    Glue[生成宿主胶水]
    Sidecar[组织模块依赖与 sidecar]

    Frontend --> BindingLegal
    Frontend --> SignatureBinding
    LaneBackend --> MinFacts
    LaneBackend --> SupportCheck
    PackageStage --> Glue
    PackageStage --> Sidecar

    classDef phase fill:#f6f9fc,stroke:#8a9aad,stroke-width:1.2px,color:#1f2937;
    classDef boundary fill:#fff8e8,stroke:#d6a93d,stroke-width:1.2px,color:#5c4400;
    classDef delivery fill:#f3fbf6,stroke:#7fb77e,stroke-width:1.2px,color:#1f5130;

    class Frontend phase;
    class LaneBackend boundary;
    class PackageStage,BindingLegal,SignatureBinding,MinFacts,SupportCheck,Glue,Sidecar delivery;
```

## 两类绑定来源

维护时可以区分两类来源：

- 面向宿主内建能力的绑定
- 面向外部包或模块导出的绑定

但不管是哪一类，都必须被视为宿主契约，而不是语言标准库语义本身。

## 与标准库的边界

如果某个能力属于统一标准库语义，就应该先进 `std` 或 `std.adaptor.*` 的边界，再由宿主路线决定如何绑定。

如果某个能力本来就是浏览器或 `Node` 专属 API，就不应伪装成全平台标准库能力。

## 与 `WASM` family 的关系

`JS FFI` 不等于全部 `WASM`。维护时要明确区分：

- `wasm-browser`
- `wasm`（Wasm 模块与 JS 胶水）
- `wasi`

只有前两者才通常需要 `JavaScript` 宿主绑定；`wasi` 不能被这套桥接逻辑污染。

## 依赖与打包

依赖声明、模块导入、胶水装配和运行时包装都属于交付层决策。它们可以影响：

- sidecar 文件
- 启动脚本
- 运行契约
- 产物布局

但不应该回灌到语言语义模型里。

## 失败信号

只要出现下面这些现象，就说明 `JS FFI` 边界开始坏掉：

- 在前端直接硬编码宿主胶水细节
- 把浏览器 API 当成语言统一语义
- 让 `wasi` 路线被 `browser/node` 绑定逻辑污染
- 把依赖装配和模块加载策略塞进统一公共后端结构

## 一句话原则

`JS FFI` 是宿主绑定与打包问题，不是语言语义问题；公共层只保留绑定事实，具体胶水留到对应 family 的交付阶段。
