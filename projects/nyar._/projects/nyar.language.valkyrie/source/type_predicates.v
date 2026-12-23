namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;

# 语言类型引用/根追踪资格：目标 lowering 不解释类型文本或引用规则。

micro valkyrie_type_is_reference(ty: utf8) -> bool {
    return mir_type_is_reference(ty)
}

# 根槽保守判定：类型未知（空串）时按引用追踪，避免遗漏对象根。
micro valkyrie_type_may_track(ty: utf8) -> bool {
    let text: utf8 = ty.trim()
    if text.length() == 0 {
        return true
    }
    return mir_type_is_reference(text)
}