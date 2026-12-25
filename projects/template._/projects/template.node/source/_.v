namespace template.node;

using template.node;

# template.node — Node-API 宿主绑定面（template 生态 sibling 包）。
#
# 边界职责（02 §9.1）：参数解码 → 调用 template 核心导出 → 结果编码 → 错误转换 →
# 取消 → 句柄释放。本包不拥有模板语义：
# - 不解析方言文本、不读宿主文件系统、不复制过滤器 / 函数 / 测试注册表。
# - 诊断码、资源身份、操作身份由 template 核心拥有；绑定面只投影扁平标量。
# - 能力只来自核心 TemplateResourceCapabilities；缺能力 → CapabilityMissing，
#   不以文件存在或测试通过顶替。
#
# 本轮为纯 V 骨架（盲改，未构建、未装载、未打包）。合同身份与 §9.4 外层包装
# （TemplateDiagnosticRecord / TemplateWriteFailure）已接通核心 identity.v /
# diagnostic.v / writer.v；渲染 / 装配 ABI 解码、取消钩子、native 打包与指纹证据
# 仍待验收，未接通部分以结构化 ExportMissing 报错，不返回 Fine 空成功。
#
# 导出 ABI 仅允许 bool / utf8 / i64 / [i64] / unit（见 export_contract）。
