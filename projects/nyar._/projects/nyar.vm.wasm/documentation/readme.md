# nyar.vm.wasm

`nyar.vm.wasm` 拥有 Wasm 模块验证、导入匹配、实例化、`start`、陷阱与内存边界。它消费 Wasm/WASI 制品和语言运行时合同，不定义源语言语义，也不导入语言前端。

## 装载到调用

成功路径为：

```text
validate → match_imports → instantiate → run_start → publish instance → invoke
```

验证按 store 的实际特性检查模块；导入匹配分别核对类型、地址宽度、共享性、最小与最大限制以及宿主能力。`Some(0)` 与 `None` 是不同声明，提供方的最小值不能更小，声明的最大值不能更大；WASI 还须核对组件与宿主能力。

缺导入时必须在运行 `start` 之前失败。`start` 失败不得发布半初始化实例，也不得自动重试；只有 `start` 成功后才发布可调用实例。越界访问产生 trap，不当作正常返回。线性内存中的偏移和裸地址不是 GC 根；增长内存或调整表后必须重新取得视图。无符号范围检查先比较再减法，避免回绕。

## 依赖与边界

本包按需依赖 `nyar.vm` 与 `std.data.binary.wasm`，不依赖语言前端、其他 VM 包或 `nyar.vm.legend_vm`。Wasm/WASI 残余直接走 Wasm 目标链，不经 `.odin`。本包不拥有 LegendVM guest 解释器、状态点或根交接协议；当前为职责与调用合同，不表示完整 Wasm 运行时已经实现。