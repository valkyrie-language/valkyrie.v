namespace template.node;

using template.node;
using template;

# ──────────────────────────────────────────────────────────────────────────
# N-API 边界导出。签名只用 export_contract 允许类型：bool / utf8 / i64 / [i64] / unit。
#
# 边界约定：
# - 0 = Fine 探测通过；非 0 = 绑定层 / 核心故障码投影（见 abi.v `node_binding_fault_code`）。
# - 合同身份（namespace / revision / serialization_version）接通核心 identity.v；
#   绑定层不手写命名空间、版本号字面量。
# ──────────────────────────────────────────────────────────────────────────

# 合同命名空间查询：直接返回核心 template_contract_namespace()（utf8）。
# 返回值仅在 contract_status() == 0 时有效；ABI 无 Result 通道，错误态经状态传达。
[export]
micro contract_namespace() -> utf8 {
    return template_contract_namespace()
}

# 合同身份通道故障状态：真实探测命名空间非空、修订号与序列化版本号为正；
# 0 = Fine；非 0 = 对应结构化故障码。
[export]
micro contract_status() -> i64 {
    match node_contract_identity_is_wired() {
        case Fine(_): return 0
        case Fail(fault): return node_binding_fault_code(fault)
    }
}

# 合同修订号：直接来自核心 template_contract_revision()。
[export]
micro contract_revision() -> i64 {
    return template_contract_revision()
}

# 序列化版本号：直接来自核心 template_serialization_version()。
[export]
micro serialization_version() -> i64 {
    return template_serialization_version()
}

# 过滤器注册表成员查询（真实调用核心注册表）。
[export]
micro registry_has_filter(name: utf8) -> bool {
    return node_registry_has_filter(name)
}

# 函数注册表成员查询（真实调用核心注册表）。
[export]
micro registry_has_function(name: utf8) -> bool {
    return node_registry_has_function(name)
}

# 测试注册表成员查询（真实调用核心注册表）。
[export]
micro registry_has_test(name: utf8) -> bool {
    return node_registry_has_test(name)
}

# 渲染入口状态：3004 = ExportMissing（AST / 目录 / 上下文值无法经 ABI 标量解码）。
[export]
micro render_status() -> i64 {
    return node_binding_fault_code(node_render_export_missing())
}

# 装配入口状态：3004 = ExportMissing。
[export]
micro assemble_status() -> i64 {
    return node_binding_fault_code(node_assemble_export_missing())
}

# 取消状态边界编码：Active = 0，Cancelled = 1（仅边界投影用，核心取消钩子未落地）。
micro node_cancel_state_from_code(code: i64) -> NodeCancelState {
    if code == 1 {
        return Cancelled
    }
    return Active
}

# 取消状态判定。状态由宿主取消通道回填；取消后操作须返回结构化 Cancelled 错误，
# 不返回部分结果。本轮核心取消钩子未接通，该入口标 blocked（见分发元数据）。
[export]
micro cancel_state_is_cancelled(state: i64) -> bool {
    return node_cancel_is_cancelled(node_cancel_state_from_code(state))
}
