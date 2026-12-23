namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;

# 语言侧导出资格合同：哪些 Valkyrie 类型与函数可以交给宿主导出。

micro valkyrie_export_is_integer(ty: utf8) -> bool {
    if ty == "i8" || ty == "i16" || ty == "i32" || ty == "i64" {
        return true
    }
    if ty == "u8" || ty == "u16" || ty == "u32" || ty == "u64" {
        return true
    }
    if ty == "isize" || ty == "usize" {
        return true
    }
    return false
}

micro valkyrie_export_param_supported(param_ty: utf8) -> bool {
    if param_ty == "bool" || param_ty == "[i64]" || param_ty == "utf8" {
        return true
    }
    return valkyrie_export_is_integer(param_ty)
}

micro valkyrie_export_supported(function: MirFunction) -> bool {
    let mut param_index: usize = 0
    while param_index < function.params.length() {
        if !valkyrie_export_param_supported(function.params⁅param_index⁆.ty) {
            return false
        }
        param_index = param_index + 1
    }
    if function.return_type == "bool" || function.return_type == "[i64]" || function.return_type == "utf8" || function.return_type == "unit" {
        return true
    }
    return valkyrie_export_is_integer(function.return_type)
}

# 导出公开名风格属性：语言侧只返回声明的命名风格，不决定宿主大小写投影。
micro valkyrie_export_case(function: MirFunction) -> utf8 {
    let mut attribute_index: usize = 0
    while attribute_index < function.attributes.length() {
        let attribute = function.attributes⁅attribute_index⁆
        if attribute.name == "export" && attribute.arguments.length() > 0 {
            return attribute.arguments⁅attribute.arguments.length() - 1⁆
        }
        attribute_index = attribute_index + 1
    }
    return ""
}