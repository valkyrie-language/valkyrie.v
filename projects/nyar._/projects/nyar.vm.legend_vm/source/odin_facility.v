namespace nyar.vm.legend_vm;

using nyar.vm.legend_vm;
using nyar.vm.odin_vm.{OdinEntry, OdinInstanceId, OdinFunctionIndex};
using std.types.{Result};

# 残余目标：各目标直接走自身装载/绑定/实例/调用链，不生成或经过 .odin 中转。
# 解释路径是协调器回退目标，不是残余目标之一。
enums LegendResidualTarget {
    Interpreted
    Odin
    Jvm
    Clr
    Wasm
    Native
}

# 帧归属：残余目标自持帧时解释器帧留在语言侧；交出前解释器先发布活跃根。
enums LegendFrameOwner {
    InterpreterFrame
    TargetFrame
}

# 路由记录：目标身份、帧归属与根归属；协调器不解释目标字节码，也不按名称匹配入口。
structure LegendRoute<Entry> {
    target: LegendResidualTarget
    entry: Entry
    frame_owner: LegendFrameOwner
}

structure LegendRouter<Entry> {
    route: micro(Entry) -> LegendResidualTarget
}

imply LegendRouter<Entry> {
    # 解析入口到目标链；目标自持帧的残余由目标侧持有帧与根，解释器路径保留解释器帧。
    micro resolve(self, entry: Entry) -> LegendRoute<Entry> {
        let target: LegendResidualTarget = self.route(entry)
        match target {
            case Interpreted:
                return LegendRoute { target: target, entry: entry, frame_owner: InterpreterFrame }
            else: return LegendRoute { target: target, entry: entry, frame_owner: TargetFrame }
        }
    }
}

# Odin 设施复用：入口身份只用 odin_vm 公开的 OdinEntry（实例 + 函数索引）定位；
# 不启动第二台 VM、不重解码外码；实例寿命、函数范围与签名由 OdinVM 侧核对。
# 本包不读取 OdinVM 私有帧，也不绕过其装载/绑定/实例化阶段。
micro legend_odin_entry(instance: OdinInstanceId, function: OdinFunctionIndex) -> OdinEntry {
    return OdinEntry { instance: instance, function: function }
}

# 进入残余目标前是否需要 guest checkpoint：目标可能挂起、回调或重入时，
# 解释器侧在交出根前发布活跃根；checkpoint 归属随帧与根走。
enums LegendCheckpointOwner {
    InterpreterCheckpoint
    TargetCheckpoint
}

structure LegendTargetFacility<Entry> {
    target: LegendResidualTarget
    checkpoint_owner: LegendCheckpointOwner
}

# Odin 设施接口：open 按实例身份进入已绑定实例，invoke 在已核对实例上调用入口。
# 身份只传 OdinInstanceId/OdinFunctionIndex/OdinEntry，不传“已验证”标志、名称或私有帧；
# 装载、绑定、实例化与签名核对仍由 odin_vm 自身阶段完成，协调器不绕过。
structure LegendOdinFacility<C, O, E> {
    open: micro(OdinInstanceId, C) -> Result<OdinEntry, E>
    invoke: micro(OdinEntry, C) -> O
}
