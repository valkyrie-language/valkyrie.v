namespace database.node;

using database.node;

# database.node — Node-API 宿主绑定面（database 生态 sibling 包）。
#
# 边界职责（02 §9.1）：参数解码 → 调用 database 核心导出 → 结果编码 → 错误转换 →
# 取消 → 句柄释放。本包不拥有数据库语义：
# - 不写第二套计划 / 隔离级别 / 错误码表；核心失败分类只透传 DatabaseFault。
# - 不在绑定层推导能力或补默认行为；能力只来自 database 核心的引擎能力面。
# - Node 只是 host，不是存储目标（02 §9.2）；storage target 与 execution mode
#   由调用的核心会话决定，绑定层不把宿主文件存在或测试通过当作生产可用。
#
# 本轮为纯 V 骨架（盲改，未构建、未装载、未打包）。合同身份与 §9.4 错误字段已接通
# 核心 identity.v / fault.v；会话装载、取消钩子、native 打包与指纹证据仍待验收，
# 未接通部分以结构化 ExportMissing / CapabilityMissing 报错，不返回 Fine 空成功，
# 也不手写核心事实字面量。
#
# 导出 ABI 仅允许 bool / utf8 / i64 / [i64] / unit（见 export_contract）；
# 结构化错误先在 V 内生成 NodeBindingFault / NodeError，再由投影函数折成边界标量。
