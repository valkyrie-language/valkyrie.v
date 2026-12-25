# nyar.vm.jvm

`nyar.vm.jvm` 拥有类文件解码后的定义、验证、链接、初始化与方法执行。JVM 运行时只消费语言前端和目标适配器提交的 class/JAR 制品，不定义源语言语义，也不导入语言前端。

## 装载到调用

成功路径为：

```text
decode → verify → prepare → loader.define
       → resolve → initialize_if_required → invoke
```

类身份由定义加载器与二进制名共同确定；发起加载器不等于定义加载器。同名类由不同定义加载器分别定义时，各自拥有独立静态字段和初始化状态。首次主动使用按平台规则初始化：同一线程递归进入不会重复执行，其他线程等待；初始化失败后该类记录错误态，不能当作从未初始化再重试。

解析常量池引用前核对访问、签名与初始化要求；`resolve` 只建立本次调用所需的已检查引用，`invoke` 再按类与方法身份执行。无效类文件、验证失败、解析失败、初始化失败与 guest 抛出分别报告。

## 依赖与边界

本包按需依赖 `nyar.vm` 与 `std.data.binary.class`，不依赖 `nyar.language.valkyrie` 或其他语言前端，也不依赖 `nyar.vm.legend_vm`、`nyar.vm.odin_vm`、`nyar.vm.clr`、`nyar.vm.wasm`。JVM 产物不由 `.odin` 中转。

`nyar.vm.legend_vm` 的 JVM 残余直接交给 JVM 目标链处理；本包不拥有 LegendVM 的 guest 状态、解释器或守卫恢复策略。当前为职责与接口合同，不表示完整 JVM 运行时已经实现。