namespace database.node;

using database.node;
using database;

# ──────────────────────────────────────────────────────────────────────────
# 垂直切片骨架：数据库内存会话的打开 / 关闭 / 能力投影。
#
# 只调用 database 核心真实存在的导出；合同身份与结构化错误字段已接通核心
# identity.v / fault.v；会话生命周期与取消钩子未接通部分由 exports.v 以
# ExportMissing / CapabilityMissing 显式标出。
# ──────────────────────────────────────────────────────────────────────────

# 绑定面会话值。宿主 N-API 侧以不透明指针持有该值；本表与句柄分配为 V 侧骨架。
structure DatabaseNodeSession {
    engine: DatabaseEngine?
}

structure NodeSessionOpen {
    session: DatabaseNodeSession
    handle: i64
}

micro node_bool_flag(value: bool) -> i64 {
    if value { 1 } else { 0 }
}

# 打开内存参考会话。
# storage target = Memory（核心参考实现）；execution mode = 单次同步调用。
# 真实调用 database_memory_open；核心打开失败 → CoreFault 透传核心码。
micro node_session_open_memory() -> Result<NodeSessionOpen, NodeBindingFault> {
    let opened: Result<DatabaseEngine, DatabaseFault> = database_memory_open()
    match opened {
        case Fine(engine):
            let table: NodeHandleTable = node_handle_table_new()
            let alloc: Result<NodeHandleAlloc, NodeBindingFault> = node_handle_table_allocate(table)
            match alloc {
                case Fine(allocation):
                    return Fine(NodeSessionOpen {
                        session: DatabaseNodeSession { engine: Some(engine) },
                        handle: allocation.handle
                    })
                case Fail(fault):
                    return Fail(fault)
            }
        case Fail(fault):
            return Fail(CoreFault { code: fault.code })
    }
}

# 关闭会话。已关闭 / 无引擎 → InvalidHandle；不静默重建。
micro node_session_close(session: mut DatabaseNodeSession) -> Result<unit, NodeBindingFault> {
    match session.engine {
        case Some(engine):
            let mut owned: DatabaseEngine = engine
            owned.close()
            session.engine = None
            return Fine(unit)
        case None:
            return Fail(InvalidHandle { handle: 0 })
    }
}

micro node_session_is_open(session: DatabaseNodeSession) -> bool {
    match session.engine {
        case Some(engine): engine.is_open()
        case None: false
    }
}

# 能力投影：固定八槽位，顺序对应 §9.4 DatabaseCapabilities 字段：
# transactions / snapshots / reverse_cursor / batch_atomic / wal / durable /
# ordered_index / hash_index。能力只取自核心 database_engine_capabilities，
# 绑定层不补默认位。
micro node_session_capabilities(session: DatabaseNodeSession) -> Result<[i64], NodeBindingFault> {
    match session.engine {
        case Some(engine):
            let caps: DatabaseCapabilities = database_engine_capabilities(engine)
            let mut flags: [i64] = []
            flags = push(flags, node_bool_flag(caps.transactions))
            flags = push(flags, node_bool_flag(caps.snapshots))
            flags = push(flags, node_bool_flag(caps.reverse_cursor))
            flags = push(flags, node_bool_flag(caps.batch_atomic))
            flags = push(flags, node_bool_flag(caps.wal))
            flags = push(flags, node_bool_flag(caps.durable))
            flags = push(flags, node_bool_flag(caps.ordered_index))
            flags = push(flags, node_bool_flag(caps.hash_index))
            return Fine(flags)
        case None:
            return Fail(InvalidHandle { handle: 0 })
    }
}
