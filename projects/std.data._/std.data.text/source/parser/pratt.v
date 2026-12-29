namespace std.data.text;

using std.data.text.{RuleRuntime, ParserTokenView, ParserSyntaxKind, ParserCache, SyntaxBuilder, DataSettings, DisabledParserCache, empty_parser_grammar, parser_cache_disabled_lookup, parser_cache_disabled_store};
using std.types.{Option, Some, None};
using std.collection.{ArrayList};
using std.diagnostic.{Span};

# Pratt 优先级表：规则类别、左/右结合力、前缀结合力与结构身份。
# 结合力由格式经表提供，引擎不预认任何语言的运算符类别。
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
    return PrattTable { rules: rules }
}

micro pratt_rule(table: PrattTable, kind: usize) -> Option<PrattRule> {
    let mut index: usize = 0
    while index < table.rules.length() {
        let candidate: PrattRule = table.rules⁅index⁆
        if candidate.kind == kind {
            return Some(candidate)
        }
        index = index + 1
    }
    return None
}

micro pratt_infix_continues(table: PrattTable, kind: usize, min_binding: usize) -> bool {
    match pratt_rule(table, kind) {
        case Some(rule):
            return rule.right_power >= min_binding
        case None:
            return false
    }
}

micro pratt_infix_right_binding(table: PrattTable, kind: usize, min_binding: usize) -> usize {
    match pratt_rule(table, kind) {
        case Some(rule):
            if rule.right_power >= min_binding {
                return rule.right_power
            }
            return 0
        case None:
            return 0
    }
}

micro pratt_prefix_binding(table: PrattTable, kind: usize) -> usize {
    match pratt_rule(table, kind) {
        case Some(rule):
            return rule.prefix_power
        case None:
            return 0
    }
}

structure PrattOperandSpan {
    stop: usize
    examined_end: usize
}

unite PrattExprNode {
    [constructor]
    PrattAtom { start: usize, stop: usize }
    [constructor]
    PrattPrefix { syntax: ParserSyntaxKind, operator: usize, operand: i32, start: usize, stop: usize }
    [constructor]
    PrattInfix { syntax: ParserSyntaxKind, operator: usize, left: i32, right: i32, start: usize, stop: usize }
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

# Pratt 引擎复用同一规则运行时的游标、观察、检查点与诊断路径；
# 自身只维护优先级表达式节点表，事件构树经共享 `SyntaxBuilder` 产出。
class PrattEngine<Token, K, N, Context, Cache: ParserCache<K, N>> {
    _runtime: RuleRuntime<Token, K, N, Cache>
    _table: PrattTable
    _classify: micro(Token) -> usize
    _context: Context
    _parse_operand: micro(Context, ParserTokenView<Token, K>, usize) -> Option<PrattOperandSpan>
    _nodes: ArrayList<PrattExprNode>
}

imply PrattEngine<Token, K, N, Context, Cache> {
    micro new(
        runtime: RuleRuntime<Token, K, N, Cache>,
        table: PrattTable,
        classify: micro(Token) -> usize,
        context: Context,
        parse_operand: micro(Context, ParserTokenView<Token, K>, usize) -> Option<PrattOperandSpan>
    ) -> Self {
        return PrattEngine {
            _runtime: runtime,
            _table: table,
            _classify: classify,
            _context: context,
            _parse_operand: parse_operand,
            _nodes: ArrayList::new(16)
        }
    }

    private micro add_node(mut self, node: PrattExprNode) -> i32 {
        let index: i32 = self._nodes.length() as i32
        self._nodes.push(node)
        return index
    }

    private micro parse_operand_at(mut self, start: usize) -> Option<PrattTerm> {
        let view: ParserTokenView<Token, K> = self._view()
        match self._parse_operand(self._context, view, start) {
            case Some(span):
                let atom: PrattExprNode = PrattAtom { start: start, stop: span.stop }
                let node: i32 = self.add_node(atom)
                return Some(PrattTerm { node: node, start: start, stop: span.stop })
            case None:
                self._runtime.record_diagnostic("PRATT_OPERAND", "Expected expression operand")
                return None
        }
    }

    private micro _view(self) -> ParserTokenView<Token, K> {
        return self._runtime.view()
    }

    micro collect_nodes(self) -> [PrattExprNode] {
        return self._nodes.to_array()
    }

    micro runtime_position(self) -> usize {
        return self._runtime.position()
    }

    micro runtime_examined_end(self) -> usize {
        return self._runtime.examined_end()
    }

    micro parse_expression(mut self, min_binding: usize) -> Option<PrattTerm> {
        let start: usize = self._runtime.position()
        let mut left: PrattTerm;
        match self.parse_operand_at(start) {
            case Some(term):
                left = term
            case None:
                return None
        }
        while true {
            match self._runtime.current() {
                case None:
                    return Some(left)
                case Some(token):
                    let kind: usize = self._classify(token)
                    match pratt_rule(self._table, kind) {
                        case Some(rule):
                            if rule.right_power < min_binding {
                                return Some(left)
                            }
                            self._runtime.lookahead(0)
                            let operator_start: usize = self._runtime.position()
                            self._runtime.consume_current()
                            let right: Option<PrattTerm> = self.parse_expression(rule.right_power)
                            match right {
                                case Some(right_term):
                                    let node: PrattExprNode = PrattInfix {
                                        syntax: rule.syntax,
                                        operator: operator_start,
                                        left: left.node,
                                        right: right_term.node,
                                        start: left.start,
                                        stop: right_term.stop
                                    }
                                    let node_index: i32 = self.add_node(node)
                                    left = PrattTerm { node: node_index, start: left.start, stop: right_term.stop }
                                case None:
                                    return None
                            }
                        case None:
                            return Some(left)
                    }
            }
        }
        return Some(left)
    }
}

# 表达式节点表 -> 共享事件构树器；回调把单个表达式节点落成结构节点。
micro pratt_emit_expression<K, N, Context>(
    mut builder: SyntaxBuilder<K, N>,
    expression: PrattExpression,
    context: Context,
    emit_operand: micro(Context, SyntaxBuilder<K, N>, PrattExprNode, usize, usize) -> unit
) -> unit {
    let mut index: usize = 0
    while index < expression.nodes.length() {
        let node: PrattExprNode = expression.nodes⁅index⁆
        let mut start: usize = 0
        let mut stop: usize = 0
        match node {
            case PrattAtom { start: atom_start, stop: atom_stop }:
                start = atom_start
                stop = atom_stop
            case PrattPrefix { syntax: _, operator: _, operand: _, start: prefix_start, stop: prefix_stop }:
                start = prefix_start
                stop = prefix_stop
            case PrattInfix { syntax: _, operator: _, left: _, right: _, start: infix_start, stop: infix_stop }:
                start = infix_start
                stop = infix_stop
        }
        emit_operand(context, builder, node, start, stop)
        index = index + 1
    }
}

micro run_pratt_expression<Token, K, N, Context>(
    table: PrattTable,
    view: ParserTokenView<Token, K>,
    classify: micro(Token) -> usize,
    bind_kind: micro(ParserSyntaxKind) -> N,
    context: Context,
    parse_operand: micro(Context, ParserTokenView<Token, K>, usize) -> Option<PrattOperandSpan>,
    min_binding: usize,
    start: usize,
    settings: DataSettings
) -> PrattRunResult {
    let runtime: RuleRuntime<Token, K, N, DisabledParserCache<K, N>> = RuleRuntime::new_without_cache(
        empty_parser_grammar(),
        view,
        classify,
        bind_kind,
        settings,
        0,
        0,
        start
    )
    let mut engine: PrattEngine<Token, K, N, Context, DisabledParserCache<K, N>> = PrattEngine::new(
        runtime,
        table,
        classify,
        context,
        parse_operand
    )
    match engine.parse_expression(min_binding) {
        case Some(term):
            let expression: PrattExpression = PrattExpression {
                nodes: engine.collect_nodes(),
                root: term.node
            }
            return PrattRunResult {
                ok: true,
                expression: Some(expression),
                next: engine.runtime_position(),
                examined_end: engine.runtime_examined_end()
            }
        case None:
            return PrattRunResult {
                ok: false,
                expression: None,
                next: start,
                examined_end: engine.runtime_examined_end()
            }
    }
}
