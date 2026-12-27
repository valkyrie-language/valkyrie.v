namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;

# 导出公开名风格属性：语言侧只返回声明的命名风格，不决定宿主大小写投影。
micro valkyrie_export_case(function: MirFunction) -> utf8 {
    return function.export_case
}
