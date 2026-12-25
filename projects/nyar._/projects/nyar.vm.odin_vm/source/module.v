namespace nyar.vm.odin_vm;

using nyar.vm.odin_vm;
using nyar.vm.{VmLoader, VmLoadError};
using std.types.{Result};

# .odin 是外码，不是可信映像。解码由格式库注入；这里不重复定义 opcode、版本和节表。
structure OdinModule {
    bytes: [u8]
}

# 同一加载路径供静态执行和动态特化使用。I 由引擎封装，不能由调用者传入“已验证”标志。
# 成功链为 decode -> verify -> prepare -> bind -> instantiate；open/实例化不在构建期执行。
# LegendVM 需要执行 .odin 残余时直接调用这些公开设施，不新增中间包，也不窥探实例私有帧。
structure OdinLoader<D, V, B, I, E> {
    stages: VmLoader<OdinModule, D, V, B, I, E>
}

imply OdinLoader<D, V, B, I, E> {
    micro load(self, module: OdinModule) -> Result<I, VmLoadError<E>> {
        return self.stages.load(module)
    }
}

# 入口只用于定位，执行前须在本域核对实例寿命、函数范围和签名。
# 实例身份不随槽位复用；同一个模块创建的两个实例不能互换。
structure OdinInstanceId { value: u64 }
structure OdinFunctionIndex { value: u32 }
structure OdinEntry {
    instance: OdinInstanceId
    function: OdinFunctionIndex
}

# 不可变执行映像：验证描述、声明 globals 与绑定槽位快照。映像可在实例间共享，
# 不含某次调用的授权、帧、任务或可变全局量。
structure OdinModuleImage {
    description: OdinModuleDescription
    globals: u32
    slots: [OdinHostSlot]
}

# 具体装载链：decode 出描述，verify 产生验证证据，bind 冻结绑定表，prepare 产出映像。
# 各阶段闭包由平台注入；本包固定阶段边界与产物类型，不读取 .nyar，也不导入语言前端。
structure OdinPipeline<E> {
    stages: VmLoader<OdinModule, OdinModuleDescription, OdinVerifiedModule, OdinBoundModule, OdinModuleImage, E>
}

imply OdinPipeline<E> {
    micro load(self, module: OdinModule) -> Result<OdinModuleImage, VmLoadError<E>> {
        return self.stages.load(module)
    }
}
