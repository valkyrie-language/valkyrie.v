namespace std.data.text;

using std.data.text;
using std.types.{Option, Some, None};
using std.collection.{ArrayList};

# Pratt 优先级引擎的公共部分：运算符绑定力表、判定、执行循环与事件发射。
#
# - 语言把词法类别分类为运算符类别号（`usize`；0 表示不是运算符）。
#   类别号只在该语言自己的 `PrattTable` 内有意义，公共层不枚举任何具体语言。
# - 中缀：`left_power > 0` 且 `left_power >= min_binding` 时继续当前表达式，
#   其右操作数以 `right_power` 为最小绑定力解析。
#   左结合写 `right_power = left_power + 1`，右结合写 `right_power = left_power`。
# - 前缀：`prefix_power > 0` 时以该绑定力解析操作数。
# 规则声明保证：`kind != 0`，有中缀绑定时 `right_power > 0`。
# `syntax` 是该运算符应用后的语法节点类别，由格式包定义。

structure PrattRule {
    kind: usize
    left_power: usize
    right_power: usize
    prefix_power: usize
    syntax: ParserSyntaxKind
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

# 原子操作数的 token 区间（由格式包的原子解析器给出）。
# `stop` 是原子之后的首个 token 下标；`examined_end` 是原子解析读到的
# 最远 token 下标（含前瞻），供增量缓存记录读依赖。
structure PrattOperandSpan {
    stop: usize
    examined_end: usize
}

# 一次 Pratt 解析产出的表达式节点表。下标 0.. 顺序即规约顺序，
# `root` 指向整棵表达式根节点。
unite PrattExprNode {
    [constructor]
    PrattAtom {
        start: usize
        stop: usize
    }
    [constructor]
    PrattPrefix {
        syntax: ParserSyntaxKind
        operator: usize
        operand: i32
        start: usize
        stop: usize
    }
    [constructor]
    PrattInfix {
        syntax: ParserSyntaxKind
        operator: usize
        left: i32
        right: i32
        start: usize
        stop: usize
    }
}

structure PrattExpression {
    nodes: [PrattExprNode]
    root: i32
}

structure PrattTerm {
    node: i32
    start: usize
    stop: usize
}

structure PrattRunResult {
    ok: bool
    expression: Option<PrattExpression>
    next: usize
    examined_end: usize
}

# 格式包向 Pratt 引擎提供两个回调（与 `ParserTokenView` 同形）：
# - `parse_operand(context, input, position)`：解析一个原子占用哪些 token；
# - `emit_operand(context, builder, input, start, stop)`：把原子区间的 token
#   通过 `GreenBuilder` 追加为无损语法节点。
# `context` 由格式包拥有（可携带设置或计数状态），引擎不解释其内容。
class PrattRuntime<Token, Context> {
    _table: PrattTable
    _input: ParserTokenView<Token>
    _classify: micro(Token) -> usize
    _context: Context
    _parse_operand: micro(Context, ParserTokenView<Token>, usize) -> Option<PrattOperandSpan>
    _nodes: ArrayList<PrattExprNode>
    _position: usize
    _furthest: usize
}

imply PrattRuntime<Token, Context> {
    micro new(
        table: PrattTable,
        input: ParserTokenView<Token>,
        classify: micro(Token) -> usize,
        context: Context,
        parse_operand: micro(Context, ParserTokenView<Token>, usize) -> Option<PrattOperandSpan>,
        start: usize
    ) -> Self {
        return PrattRuntime {
            _table: table,
            _input: input,
            _classify: classify,
            _context: context,
            _parse_operand: parse_operand,
            _nodes: ArrayList::new(8),
            _position: start,
            _furthest: start
        }
    }

    micro current_token(mut self) -> Option<Token> {
        self.mark_examined(self._position + 1)
        if self._position >= self._input.tokens.length() {
            return None
        }
        return Some(self._input.tokens⁅self._position⁆)
    }

    micro mark_examined(mut self, next: usize) -> unit {
        if next > self._furthest {
            self._furthest = next
        }
    }

    micro push_node(mut self, node: PrattExprNode) -> i32 {
        let index: i32 = self._nodes.length() as i32
        self._nodes.push(node)
        return index
    }

    micro position(self) -> usize {
        return self._position
    }

    micro examined_end(self) -> usize {
        return self._furthest
    }

    micro nodes(self) -> [PrattExprNode] {
        return self._nodes.to_array()
    }

    # 表达式循环：先取一个前缀/原子操作数，再在 `min_binding` 约束下
    # 反复接住中缀运算符；中缀右侧以该规则的 `right_power` 递归。
    micro parse_expression(mut self, min_binding: usize) -> Option<PrattTerm> {
        let left_opt: Option<PrattTerm> = self.parse_operand()
        if !left_opt.is_some() {
            return None
        }
        let mut left: PrattTerm = left_opt.unwrap()
        let mut running: bool = true
        while running {
            let observed: Option<Token> = self.current_token()
            if !observed.is_some() {
                running = false
            }
            else {
                let token: Token = observed.unwrap()
                let kind: usize = self._classify(token)
                if kind == 0 || !pratt_infix_continues(self._table, kind, min_binding) {
                    running = false
                }
                else {
                    match pratt_rule(self._table, kind) {
                        case Some(rule):
                            let operator_index: usize = self._position
                            let right_binding: usize = pratt_infix_right_binding(self._table, kind, min_binding)
                            self._position = operator_index + 1
                            match self.parse_expression(right_binding) {
                                case Some(right):
                                    let node_index: i32 = self.push_node(PrattInfix {
                                        syntax: rule.syntax,
                                        operator: operator_index,
                                        left: left.node,
                                        right: right.node,
                                        start: left.start,
                                        stop: right.stop
                                    })
                                    left = PrattTerm {
                                        node: node_index,
                                        start: left.start,
                                        stop: right.stop
                                    }
                                case None:
                                    return None
                            }
                        case None:
                            running = false
                    }
                }
            }
        }
        return Some(left)
    }

    private micro parse_operand(mut self) -> Option<PrattTerm> {
        let start: usize = self._position
        let observed: Option<Token> = self.current_token()
        if !observed.is_some() {
            return None
        }
        let token: Token = observed.unwrap()
        let kind: usize = self._classify(token)
        if kind != 0 {
            match pratt_rule(self._table, kind) {
                case Some(rule):
                    if rule.prefix_power > 0 {
                        self._position = start + 1
                        match self.parse_expression(rule.prefix_power) {
                            case Some(operand):
                                let node_index: i32 = self.push_node(PrattPrefix {
                                    syntax: rule.syntax,
                                    operator: start,
                                    operand: operand.node,
                                    start: start,
                                    stop: operand.stop
                                })
                                return Some(PrattTerm {
                                    node: node_index,
                                    start: start,
                                    stop: operand.stop
                                })
                            case None:
                                return None
                        }
                    }
                case None:
                    ()
            }
        }
        match self._parse_operand(self._context, self._input, start) {
            case Some(span):
                let stop: usize = span.stop
                if stop <= start {
                    return None
                }
                self.mark_examined(span.examined_end)
                self._position = stop
                let node_index: i32 = self.push_node(PrattAtom {
                    start: start,
                    stop: stop
                })
                return Some(PrattTerm {
                    node: node_index,
                    start: start,
                    stop: stop
                })
            case None:
                return None
        }
    }
}

# 按 Pratt 绑定力表解析一个表达式，返回节点表（尚未写入树）。
micro run_pratt_expression<Token, Context>(
    table: PrattTable,
    input: ParserTokenView<Token>,
    classify: micro(Token) -> usize,
    context: Context,
    parse_operand: micro(Context, ParserTokenView<Token>, usize) -> Option<PrattOperandSpan>,
    min_binding: usize,
    start: usize
) -> PrattRunResult {
    let runtime: PrattRuntime<Token, Context> = PrattRuntime::new(table, input, classify, context, parse_operand, start)
    match runtime.parse_expression(min_binding) {
        case Some(term):
            let expression: PrattExpression = PrattExpression {
                nodes: runtime.nodes(),
                root: term.node
            }
            return PrattRunResult {
                ok: true,
                expression: Some(expression),
                next: term.stop,
                examined_end: runtime.examined_end()
            }
        case None:
            return PrattRunResult {
                ok: false,
                expression: None,
                next: start,
                examined_end: runtime.examined_end()
            }
    }
}

class PrattTreeEmitter<Token, Context> {
    _builder: GreenBuilder
    _expression: PrattExpression
    _input: ParserTokenView<Token>
    _context: Context
    _emit_operand: micro(Context, GreenBuilder, ParserTokenView<Token>, usize, usize) -> unit
}

imply PrattTreeEmitter<Token, Context> {
    micro emit(mut self, root: i32) -> unit {
        self.emit_node(root)
        return
    }

    private micro emit_node(mut self, node: i32) -> unit {
        if node < 0 || (node as usize) >= self._expression.nodes.length() {
            return
        }
        let current: PrattExprNode = self._expression.nodes⁅node as usize⁆
        match current {
            case PrattAtom { start, stop }:
                self._emit_operand(self._context, self._builder, self._input, start, stop)
            case PrattPrefix { syntax, operator, operand, start, stop }:
                self._builder.begin_node(syntax)
                self._builder.leaf(self._input.text_length(self._input.tokens⁅operator⁆))
                self.emit_node(operand)
                self._builder.finish_node()
            case PrattInfix { syntax, operator, left, right, start, stop }:
                self._builder.begin_node(syntax)
                self.emit_node(left)
                self._builder.leaf(self._input.text_length(self._input.tokens⁅operator⁆))
                self.emit_node(right)
                self._builder.finish_node()
        }
        return
    }

    micro build(self) -> GreenTree {
        return self._builder.build()
    }
}

micro pratt_emit_green<Token, Context>(
    builder: GreenBuilder,
    expression: PrattExpression,
    input: ParserTokenView<Token>,
    context: Context,
    emit_operand: micro(Context, GreenBuilder, ParserTokenView<Token>, usize, usize) -> unit,
    node_index: i32
) -> unit {
    let emitter: PrattTreeEmitter<Token, Context> = PrattTreeEmitter {
        _builder: builder,
        _expression: expression,
        _input: input,
        _context: context,
        _emit_operand: emit_operand
    }
    emitter.emit(node_index)
    return
}

micro pratt_green_tree<Token, Context>(
    expression: PrattExpression,
    input: ParserTokenView<Token>,
    context: Context,
    emit_operand: micro(Context, GreenBuilder, ParserTokenView<Token>, usize, usize) -> unit
) -> GreenTree {
    let builder: GreenBuilder = GreenBuilder::new()
    let emitter: PrattTreeEmitter<Token, Context> = PrattTreeEmitter {
        _builder: builder,
        _expression: expression,
        _input: input,
        _context: context,
        _emit_operand: emit_operand
    }
    emitter.emit(expression.root)
    return builder.build()
}