namespace nyar.vm.odin_vm;

using nyar.vm.odin_vm;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

# OdinVM 尽早确定执行事实。格式库拥有 .odin 编解码；这里消费已验证的导入。
# 解析器须先把模块局部索引和宿主声明归入同一链接会话的身份空间。
# 签名身份对应完整核对过的 ABI 与类型，不能拿签名散列或局部序号比较。
structure OdinCapabilityId { value: u64 }
structure OdinSignatureId { value: u64 }
structure OdinHostSlot { index: usize }

structure OdinImport {
    capability: OdinCapabilityId
    signature: OdinSignatureId
    may_allocate: bool
    may_suspend: bool
    may_reenter: bool
    may_retain: bool
}

structure OdinHostBinding {
    contract: OdinImport
    slot: OdinHostSlot
}

enums OdinBindError {
    MissingCapability
    AmbiguousCapability
    SignatureMismatch
    AllocationNotDeclared
    SuspensionNotDeclared
    ReentryNotDeclared
    RetentionNotDeclared
}

# 只能搜索当前实例获授权的能力。宿主副作用可更窄，不能超过调用点的根与恢复合同。
# 此处只在绑定期进行；执行帧按已绑定槽调用，不在热路径重新查找或解析名称。
# 宿主调用允许重入前先发布状态点与活跃根；回调返回后重新观察对象状态，不能沿用调用前缓存。
micro odin_bind_import(request: OdinImport, grants: [OdinHostBinding]) -> Result<OdinHostSlot, OdinBindError> {
    let mut selected: usize = grants.length()
    let mut index: usize = 0
    while index < grants.length() {
        if grants⁅index⁆.contract.capability.value == request.capability.value {
            if selected != grants.length() { return Fail(AmbiguousCapability) }
            selected = index
        }
        index = index + 1
    }
    if selected == grants.length() { return Fail(MissingCapability) }
    let provider: OdinHostBinding = grants⁅selected⁆
    let actual: OdinImport = provider.contract
    if actual.signature.value != request.signature.value { return Fail(SignatureMismatch) }
    if actual.may_allocate && !request.may_allocate { return Fail(AllocationNotDeclared) }
    if actual.may_suspend && !request.may_suspend { return Fail(SuspensionNotDeclared) }
    if actual.may_reenter && !request.may_reenter { return Fail(ReentryNotDeclared) }
    if actual.may_retain && !request.may_retain { return Fail(RetentionNotDeclared) }
    return Fine(provider.slot)
}

# 绑定表：绑定期累积授权并分配槽位。能力与签名在本表内唯一；
# 登记阶段就排除同能力多提供方，避免解析期才暴露歧义。绑定后调用按槽位派发。
class OdinBindTable {
    grants: ArrayList<OdinHostBinding>
}

imply OdinBindTable {
    micro new() -> Self {
        return OdinBindTable { grants: ArrayList::new(0) }
    }

    # 登记授权并分配下一个宿主槽位。同一能力只允许一个提供方；
    # 签名不同也属于歧义，绑定表不在二者之间猜测。
    micro register(mut self, grant: OdinHostBinding) -> Result<OdinHostSlot, OdinBindError> {
        let mut cursor: usize = 0
        while cursor < self.grants.length() {
            let existing: OdinHostBinding = self.grants⁅cursor⁆
            if existing.contract.capability.value == grant.contract.capability.value {
                return Fail(AmbiguousCapability)
            }
            cursor = cursor + 1
        }
        let slot: OdinHostSlot = OdinHostSlot { index: self.grants.length() }
        self.grants.push(OdinHostBinding { contract: grant.contract, slot: slot })
        return Fine(slot)
    }

    # 按导入合同核对义务并取回槽位；热路径只持有槽位，不再携带能力或名称反查。
    micro bind(self, request: OdinImport) -> Result<OdinHostSlot, OdinBindError> {
        return odin_bind_import(request, self.grants.to_array())
    }

    # 槽位到绑定记录的直查；槽位未登记返回 None，不回退到名称或第 0 项。
    micro lookup(self, slot: OdinHostSlot) -> Option<OdinHostBinding> {
        if slot.index >= self.grants.length() { return None }
        return Some(self.grants⁅slot.index⁆)
    }

    micro count(self) -> usize {
        return self.grants.length()
    }
}

# 已绑定模块表示：验证证据加上绑定表快照。映像准备与实例化只能消费本结构。
structure OdinBoundModule {
    verified: OdinVerifiedModule
    bindings: [OdinHostBinding]
}

# 绑定表冻结为模块快照；表内顺序即槽位顺序，后续不再按能力重排。
micro odin_finish_bound(verified: OdinVerifiedModule, table: OdinBindTable) -> OdinBoundModule {
    return OdinBoundModule { verified: verified, bindings: table.grants.to_array() }
}

# 槽位在已绑定模块内直查；未登记槽位显式缺失，不提供默认实现。
micro odin_bound_lookup(bound: OdinBoundModule, slot: OdinHostSlot) -> Option<OdinHostBinding> {
    if slot.index >= bound.bindings.length() { return None }
    return Some(bound.bindings⁅slot.index⁆)
}
