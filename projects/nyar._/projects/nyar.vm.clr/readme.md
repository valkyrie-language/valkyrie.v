# nyar.vm.clr

`nyar.vm.clr` 拥有程序集与模块的装载上下文、元数据解析、泛型闭合和托管调用。`decode → load_and_validate → resolve → instantiate_checked → invoke` 是唯一调用边界；本包不定义源语言语义，不导入语言前端。

## 身份与装载

程序集和模块身份属于装载上下文。元数据引用先按表种类和行解析，再核对声明类型、实例与方法泛型实参、约束、签名和初始化规则。两个模块中相同的 `MethodDef` 行不是同一身份；同一定义以不同类型或方法实参闭合时，也拥有不同的调用上下文，不能混用缓存或入口。

`instantiate_checked` 只发布完成约束和签名检查的泛型闭合；加载校验、解析、闭合或调用失败分别报告。装载上下文卸载或模块代次失效后，旧句柄和旧 token 不能复活或指向新实例。

## 依赖与边界

本包按需依赖 `nyar.vm` 与 `std.data.binary.clr`，不依赖语言前端、其他 VM 包或 `nyar.vm.legend_vm`。CLR 残余和制品直接走 CLR 目标链，不经 `.odin`。本包不拥有 LegendVM guest 解释器、状态点或根交接协议；当前为职责与调用合同，不表示完整 CLR 运行时已经实现。