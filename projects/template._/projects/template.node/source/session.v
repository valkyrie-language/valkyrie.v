namespace template.node;

using template.node;
using template;

# ──────────────────────────────────────────────────────────────────────────
# 垂直切片骨架：注册表成员查询；渲染 / 装配入口本轮标 blocked。
#
# 只调用 template 核心真实存在的导出。模板 AST / 目录 / 上下文值（TemplateDocument /
# TemplateCatalog / TemplateValue）不能由 N-API 标量解码，核心渲染入口
# （template_render / template_assemble）本轮不接通，以 ExportMissing 显式报错。
# ──────────────────────────────────────────────────────────────────────────

# 过滤器注册表成员查询。真实调用 template_is_known_filter。
micro node_registry_has_filter(name: utf8) -> bool {
    return template_is_known_filter(name)
}

# 函数注册表成员查询。真实调用 template_is_known_function。
micro node_registry_has_function(name: utf8) -> bool {
    return template_is_known_function(name)
}

# 测试注册表成员查询。真实调用 template_is_known_test。
micro node_registry_has_test(name: utf8) -> bool {
    return template_is_known_test(name)
}

# 渲染入口未接通：返回结构化 ExportMissing，不伪造空文本或空成功。
# blocked 原因：输入 AST / 目录 / 上下文值无法经 ABI 标量解码；待核心装配面与
# 宿主资源通道落地后，经 template_render / template_render_catalog 接通。
micro node_render_export_missing() -> NodeBindingFault {
    return ExportMissing { export: RenderStatus }
}

# 装配入口未接通：返回结构化 ExportMissing。
micro node_assemble_export_missing() -> NodeBindingFault {
    return ExportMissing { export: AssembleStatus }
}
