namespace database.node;

using database.node;
using database;

# ──────────────────────────────────────────────────────────────────────────
# N-API 边界导出。签名只用 export_contract 允许类型：bool / utf8 / i64 / [i64] / unit。
#
# 边界约定：
# - 0 = Fine 探测通过；非 0 = 绑定层 / 核心故障码投影（见 abi.v `node_binding_fault_code`）。
# - 合同身份（namespace / revision / serialization_version）接通核心 identity.v；
#   命名空间字节经 Utf8Text 严格解码，不手写字面量。
#
# 配对协议：ABI 无 Result 通道，错误态经状态通道传达。宿主必须先调 `contract_status()`；
# 返回非 0 时 `contract_namespace()` 的返回值无意义，不得当成功结果使用。
# ──────────────────────────────────────────────────────────────────────────

# 合同命名空间查询：核心 database_contract_namespace() 返回 [u8]，经
# Utf8Text::from_bytes 严格 UTF-8 校验后投影为 utf8。返回值仅在
# contract_status() == 0 时有效；解码失败时占位空串，不代表成功。
[export]
micro contract_namespace() -> utf8 {
    match node_contract_namespace_text() {
        case Fine(text): return text
        case Fail(_): return ""
    }
}

# 合同身份通道故障状态：真实探测命名空间解码、修订号与序列化版本号；
# 0 = Fine；非 0 = 对应结构化故障码（解码 / 修订号 / 版本号）。
[export]
micro contract_status() -> i64 {
    match node_contract_identity_is_wired() {
        case Fine(_): return 0
        case Fail(fault): return node_binding_fault_code(fault)
    }
}

# 合同修订号：直接来自核心 database_contract_revision()。
[export]
micro contract_revision() -> i64 {
    return database_contract_revision()
}

# 序列化版本号：直接来自核心 database_serialization_version()。
[export]
micro serialization_version() -> i64 {
    return database_serialization_version()
}

# 内存会话开/关探测：真实打开 database_memory_open，校验打开状态后关闭。
# 0 = Fine；非 0 = 核心故障码透传或绑定层故障码。
[export]
micro probe_memory_session() -> i64 {
    let opened: Result<NodeSessionOpen, NodeBindingFault> = node_session_open_memory()
    match opened {
        case Fine(open):
            let mut session: DatabaseNodeSession = open.session
            if !node_session_is_open(session) {
                let closed: Result<unit, NodeBindingFault> = node_session_close(session)
                match closed {
                    case Fine(value):
                        return node_binding_fault_code(CapabilityMissing { flag: node_capability_session() })
                    case Fail(fault):
                        return node_binding_fault_code(fault)
                }
            }
            let closed: Result<unit, NodeBindingFault> = node_session_close(session)
            match closed {
                case Fine(value):
                    return 0
                case Fail(fault):
                    return node_binding_fault_code(fault)
            }
        case Fail(fault):
            return node_binding_fault_code(fault)
    }
}

# 能力面探测：真实打开会话、读取核心八槽位能力、关闭会话。
# 0 = Fine；非 0 = 故障码投影。能力数组由 `node_session_capabilities` 供宿主装配；
# ABI 双值（flags + fault）通道待 N-API 错误通道落地，本轮探测只回状态码。
[export]
micro probe_memory_capabilities() -> i64 {
    let opened: Result<NodeSessionOpen, NodeBindingFault> = node_session_open_memory()
    match opened {
        case Fine(open):
            let caps: Result<[i64], NodeBindingFault> = node_session_capabilities(open.session)
            let mut session: DatabaseNodeSession = open.session
            let closed: Result<unit, NodeBindingFault> = node_session_close(session)
            match caps {
                case Fine(_flags):
                    match closed {
                        case Fine(value):
                            return 0
                        case Fail(fault):
                            return node_binding_fault_code(fault)
                    }
                case Fail(fault):
                    return node_binding_fault_code(fault)
            }
        case Fail(fault):
            return node_binding_fault_code(fault)
    }
}

# 取消状态边界编码：Active = 0，Cancelled = 1（仅边界投影用，核心操作取消钩子未落地）。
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
