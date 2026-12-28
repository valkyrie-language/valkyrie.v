namespace std.data.text;

using std.data.text;
using std.types.{Option, Some, None};

# Pratt 优先级引擎的公共部分：运算符绑定力表与判定。
#
# - 语言把词法类别分类为运算符类别号（`usize`；0 表示不是运算符）。
#   类别号只在该语言自己的 `PrattTable` 内有意义，公共层不枚举任何具体语言。
# - 中缀：`left_power > 0` 且 `left_power >= min_binding` 时继续当前表达式，
#   其右操作数以 `right_power` 为最小绑定力解析。
#   左结合写 `right_power = left_power + 1`，右结合写 `right_power = left_power`。
# - 前缀：`prefix_power > 0` 时以该绑定力解析操作数。
# 规则声明保证：`kind != 0`，有中缀绑定时 `right_power > 0`。

structure PrattRule {
    kind: usize
    left_power: usize
    right_power: usize
    prefix_power: usize
}

structure PrattTable {
    rules: [PrattRule]
}

micro pratt_table(rules: [PrattRule]) -> PrattTable {
    return PrattTable {
        rules: rules
    }
}

micro pratt_rule(table: PrattTable, kind: usize) -> Option<PrattRule> {
    if kind == 0 {
        return None
    }
    let mut index: usize = 0
    while index < table.rules.length() {
        let rule: PrattRule = table.rules⁅index⁆
        if rule.kind == kind {
            return Some(rule)
        }
        index = index + 1
    }
    return None
}

# 中缀运算符在最小绑定力 `min_binding` 下是否继续当前表达式。
micro pratt_infix_continues(table: PrattTable, kind: usize, min_binding: usize) -> bool {
    match pratt_rule(table, kind) {
        case Some(rule):
            return rule.left_power > 0 && rule.left_power >= min_binding
        case None:
            return false
    }
}

# 中缀运算符右操作数的最小绑定力；不继续当前表达式时为 0。
micro pratt_infix_right_binding(table: PrattTable, kind: usize, min_binding: usize) -> usize {
    match pratt_rule(table, kind) {
        case Some(rule):
            if rule.left_power > 0 && rule.left_power >= min_binding {
                return rule.right_power
            }
            return 0
        case None:
            return 0
    }
}

# 前缀运算符右操作数的绑定力；不是前缀运算符时为 0。
micro pratt_prefix_binding(table: PrattTable, kind: usize) -> usize {
    match pratt_rule(table, kind) {
        case Some(rule):
            return rule.prefix_power
        case None:
            return 0
    }
}