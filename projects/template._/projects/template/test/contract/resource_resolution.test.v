namespace template;

using std.data.text.template::{Call, CallNode, ExtendsNode, IncludeNode, TemplateExpression, TemplateNode};

# T06 macro / include / inheritance 的资源解析与缺失资源诊断（§9.4 TemplateSymbolId /
# TemplateResourceId / TemplateOperationId；§9.6.1 名字只作查找输入）。
#
# 独立 expected 来自合同：
#   - 宏/过滤器/函数/测试注册项经 TemplateSymbolId 登记；资源经 TemplateResourceId 归因；
#   - 未解析宏 → `template.render.unknown_macro`；目录未命中资源 →
#     `template.loader.template_not_found`；未装配 import/extends 各有独立诊断码；
#   - 名字与路径文本只是查找输入，不得作为实体键或语义分支依据。
# 本轮盲改：未构建、未装载，运行证据 blocked。

[test]
micro test_contract_t06_symbol_id_round_trip() -> unit {
    let symbol: TemplateSymbolId = TemplateSymbolId { value: 5 }
    if symbol.value != 5 {
        panic("symbol identity must round-trip")
    }
    let resource: TemplateResourceId = TemplateResourceId { value: 9 }
    if resource.value != 9 {
        panic("resource identity must round-trip")
    }
}

[test]
micro test_contract_t06_unknown_macro_fails_closed() -> unit {
    let body: [TemplateNode] = [
        CallNode { callee: 0, caller_parameters: [], body: [] }
    ]
    let expressions: [TemplateExpression] = [
        Call { callee: 1, arguments: [] },
        identifier("nope")
    ]
    if first_render_error(body, expressions, template_object([])) != "template.render.unknown_macro" {
        panic("unknown_macro diagnostic expected")
    }
}

[test]
micro test_contract_t06_missing_include_fails_closed() -> unit {
    let body: [TemplateNode] = [IncludeNode { path: 0, with_expression: null, only: false }]
    let expressions: [TemplateExpression] = [literal_string("anywhere")]
    if first_render_error(body, expressions, template_object([])) != "template.loader.template_not_found" {
        panic("template_not_found diagnostic expected for unresolved include")
    }
}

[test]
micro test_contract_t06_unassembled_extends_fails_closed() -> unit {
    let body: [TemplateNode] = [ExtendsNode { parent: 0 }]
    let expressions: [TemplateExpression] = [literal_string("base")]
    if first_render_error(body, expressions, template_object([])) != "template.render.unassembled_extends" {
        panic("unassembled_extends diagnostic expected")
    }
}
