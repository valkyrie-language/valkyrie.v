namespace template;

# 合同身份与实体身份 newtype（全部由 template 包拥有；合同 §9.3 / §9.4）。
#
# - 合同身份：对外合同命名空间 `/v0/template`；revision / serialization_version
#   为结构化事实。核心不内嵌指纹字面量，fingerprint 由构建/绑定 provenance 层
#   按合同导出名集合与码表派生。
# - 实体身份：资源 / 符号 / 操作各用独立 newtype。名字与路径文本只是查找输入，
#   不得作为实体键或语义分支依据；不跨 owner 复用同一套 ID。

# 合同身份结构（冻结名称与字段）。
structure TemplateContractIdentity {
    namespace: utf8
    contract_revision: i64
    serialization_version: i64
}

# 对外合同命名空间（`/v0/template`）。
micro template_contract_namespace() -> utf8 {
    return "/v0/template"
}

# 合同修订号：公共类型名/字段、诊断码含义、能力键、序列化布局任一变化递增。
micro template_contract_revision() -> i64 {
    return 1
}

# 序列化版本号：仅 wire/编码布局变化递增。
micro template_serialization_version() -> i64 {
    return 1
}

micro template_contract_identity() -> TemplateContractIdentity {
    return TemplateContractIdentity {
        namespace: template_contract_namespace(),
        contract_revision: template_contract_revision(),
        serialization_version: template_serialization_version()
    }
}

# 模板源资源身份：由 source/loader 目录分配（见 loader.v 的探测解析）。
# 路径文本只作查找输入；诊断与运行时记录经 TemplateResourceId 携带资源身份。
structure TemplateResourceId {
    value: i64
}

# 宏 / 过滤器 / 函数 / 测试注册项身份：由注册表登记（见 filter.v 符号表）。
structure TemplateSymbolId {
    value: i64
}

# 操作归因身份：render / assemble / include / macro / filter 等操作，
# 进诊断记录与 writer 失败归因。
structure TemplateOperationId {
    value: i64
}
