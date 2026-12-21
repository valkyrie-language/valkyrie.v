namespace std.data.parser;

using std.data.parser;

using std.collection::{ArrayList};
using std.types::{Option};

# 中性 token：只含类别、文本与码点区间，不携带任何具体语言的语义。
structure ParseToken {
    kind: utf8
    text: utf8
    start: usize
    stop: usize
}

micro parse_token(kind: utf8, text: utf8, start: usize, stop: usize) -> ParseToken {
    return ParseToken {
        kind: kind,
        text: text,
        start: start,
        stop: stop
    }
}

# 组合子节点：自身封闭的组合子指令以带载荷的联合类型表达，
# 未知指令无法伪装为普通不匹配；用户 token 类别与规则名由调用方以文本参数化。
unite ParserNode {
    [constructor]
    Literal { text: utf8 }
    [constructor]
    Keyword { text: utf8 }
    [constructor]
    Symbol { text: utf8 }
    [constructor]
    TokenKind { kind: utf8 }
    EndOfFile
    [constructor]
    Sequence { items: [i32] }
    [constructor]
    Choice { alternatives: [i32] }
    [constructor]
    Optional { inner: i32 }
    [constructor]
    Many { inner: i32 }
    [constructor]
    Some { inner: i32 }
    [constructor]
    SeparatedBy { inner: i32, separator: i32, allow_trailing: bool }
    [constructor]
    DelimitedBy { inner: i32, open: i32, close: i32 }
    [constructor]
    Lookahead { inner: i32 }
    [constructor]
    NotFollowedBy { inner: i32 }
    [constructor]
    Named { kind: utf8, inner: i32 }
    [constructor]
    Commit { inner: i32 }
    [constructor]
    Attempt { inner: i32 }
    [constructor]
    Expected { inner: i32, message: utf8 }
    [constructor]
    Reference { name: utf8 }
}

micro pn_literal(text: utf8) -> ParserNode {
    return Literal { text: text }
}

micro pn_keyword(text: utf8) -> ParserNode {
    return Keyword { text: text }
}

micro pn_symbol(text: utf8) -> ParserNode {
    return Symbol { text: text }
}

micro pn_token_kind(kind: utf8) -> ParserNode {
    return TokenKind { kind: kind }
}

micro pn_sequence(items: [i32]) -> ParserNode {
    return Sequence { items: items }
}

micro pn_choice(alternatives: [i32]) -> ParserNode {
    return Choice { alternatives: alternatives }
}

micro pn_optional(inner: i32) -> ParserNode {
    return Optional { inner: inner }
}

micro pn_many(inner: i32) -> ParserNode {
    return Many { inner: inner }
}

micro pn_some(inner: i32) -> ParserNode {
    return Some { inner: inner }
}

micro pn_separated_by(inner: i32, separator: i32, allow_trailing: bool) -> ParserNode {
    return SeparatedBy { inner: inner, separator: separator, allow_trailing: allow_trailing }
}

micro pn_delimited_by(inner: i32, open: i32, close: i32) -> ParserNode {
    return DelimitedBy { inner: inner, open: open, close: close }
}

micro pn_lookahead(inner: i32) -> ParserNode {
    return Lookahead { inner: inner }
}

micro pn_not_followed_by(inner: i32) -> ParserNode {
    return NotFollowedBy { inner: inner }
}

micro pn_reference(name: utf8) -> ParserNode {
    return Reference { name: name }
}

micro pn_node(kind: utf8, inner: i32) -> ParserNode {
    return Named { kind: kind, inner: inner }
}

micro pn_commit(inner: i32) -> ParserNode {
    return Commit { inner: inner }
}

micro pn_attempt(inner: i32) -> ParserNode {
    return Attempt { inner: inner }
}

micro pn_expected(inner: i32, message: utf8) -> ParserNode {
    return Expected { inner: inner, message: message }
}

micro pn_eof() -> ParserNode {
    return EndOfFile
}

structure ParserRule {
    name: utf8
    node: i32
}

# 调用方定义 token 类别名：组合子不预设任何具体语言的词法分类。
structure ParseVocabulary {
    eof_kind: utf8
    keyword_kind: utf8
    symbol_kind: utf8
}

# 已冻结的语法：节点表 + 具名规则表 + 调用方词法词汇。
class Grammar {
    nodes: [ParserNode]
    rules: [ParserRule]
    vocabulary: ParseVocabulary
}

imply Grammar {
    micro rule_node(self, name: utf8) -> i32 {
        let mut index: usize = 0
        while index < self.rules.length() {
            let rule: ParserRule = self.rules⁅index⁆
            if rule.name == name {
                return rule.node
            }
            index = index + 1
        }
        return -1
    }
}

# 组合子构造器：语法作者只描述规则结构，不手动管理缓存或失效。
class GrammarBuilder {
    _nodes: ArrayList<ParserNode>
    _rules: ArrayList<ParserRule>
    _vocabulary: ParseVocabulary
}

imply GrammarBuilder {
    micro new(vocabulary: ParseVocabulary) -> Self {
        return GrammarBuilder {
            _nodes: ArrayList::new(64),
            _rules: ArrayList::new(16),
            _vocabulary: vocabulary
        }
    }

    micro push(mut self, node: ParserNode) -> i32 {
        let index: i32 = self._nodes.length() as i32
        self._nodes.push(node)
        return index
    }

    micro literal(mut self, text: utf8) -> i32 {
        return self.push(pn_literal(text))
    }

    micro keyword(mut self, text: utf8) -> i32 {
        return self.push(pn_keyword(text))
    }

    micro symbol(mut self, text: utf8) -> i32 {
        return self.push(pn_symbol(text))
    }

    micro token_kind(mut self, kind: utf8) -> i32 {
        return self.push(pn_token_kind(kind))
    }

    micro sequence(mut self, items: [i32]) -> i32 {
        return self.push(pn_sequence(items))
    }

    micro choose(mut self, alternatives: [i32]) -> i32 {
        return self.push(pn_choice(alternatives))
    }

    micro optional(mut self, inner: i32) -> i32 {
        return self.push(pn_optional(inner))
    }

    micro many(mut self, inner: i32) -> i32 {
        return self.push(pn_many(inner))
    }

    micro some(mut self, inner: i32) -> i32 {
        return self.push(pn_some(inner))
    }

    micro separated_by(mut self, inner: i32, separator: i32, allow_trailing: bool) -> i32 {
        return self.push(pn_separated_by(inner, separator, allow_trailing))
    }

    micro delimited_by(mut self, inner: i32, open: i32, close: i32) -> i32 {
        return self.push(pn_delimited_by(inner, open, close))
    }

    micro lookahead(mut self, inner: i32) -> i32 {
        return self.push(pn_lookahead(inner))
    }

    micro not_followed_by(mut self, inner: i32) -> i32 {
        return self.push(pn_not_followed_by(inner))
    }

    micro reference(mut self, name: utf8) -> i32 {
        return self.push(pn_reference(name))
    }

    micro named(mut self, kind: utf8, inner: i32) -> i32 {
        return self.push(pn_node(kind, inner))
    }

    micro commit(mut self, inner: i32) -> i32 {
        return self.push(pn_commit(inner))
    }

    micro attempt(mut self, inner: i32) -> i32 {
        return self.push(pn_attempt(inner))
    }

    micro expected(mut self, inner: i32, message: utf8) -> i32 {
        return self.push(pn_expected(inner, message))
    }

    micro eof(mut self) -> i32 {
        return self.push(pn_eof())
    }

    # 注册具名规则：规则体统一包一层同名 Green 节点，保证缓存条目有唯一根。
    # 返回可复用的引用节点；规则体内部可以前向引用尚未注册的规则名。
    micro rule(mut self, name: utf8, inner: i32) -> i32 {
        let named_index: i32 = self.push(pn_node(name, inner))
        self._rules.push(ParserRule {
            name: name,
            node: named_index
        })
        return self.push(pn_reference(name))
    }

    micro build(self) -> Grammar {
        return Grammar {
            nodes: self._nodes.to_array(),
            rules: self._rules.to_array(),
            vocabulary: self._vocabulary
        }
    }
}

structure ParseDiagnostic {
    code: utf8
    message: utf8
    token_index: usize
}

structure ParseRunResult {
    ok: bool
    root: i32
    tree: GreenTree
    next: usize
    examined_end: usize
    diagnostics: [ParseDiagnostic]
}

class ParserRuntime {
    _grammar: Grammar
    _tokens: [ParseToken]
    _pos: usize
    _furthest: usize
    _committed: bool
    _builder: GreenBuilder
    _memo: MemoTable
    _memo_enabled: bool
    _diagnostics: ArrayList<ParseDiagnostic>
}

imply ParserRuntime {
    micro new(grammar: Grammar, tokens: [ParseToken], memo: MemoTable, memo_enabled: bool, start: usize) -> Self {
        return ParserRuntime {
            _grammar: grammar,
            _tokens: tokens,
            _pos: start,
            _furthest: start,
            _committed: false,
            _builder: GreenBuilder::new(),
            _memo: memo,
            _memo_enabled: memo_enabled,
            _diagnostics: ArrayList::new(8)
        }
    }

    micro last_stop(self) -> usize {
        if self._tokens.length() == 0 {
            return 0
        }
        return self._tokens⁅self._tokens.length() - 1⁆.stop
    }

    micro current_token(self) -> ParseToken {
        if self._pos >= self._tokens.length() {
            let stop: usize = self.last_stop()
            return ParseToken {
                kind: self._grammar.vocabulary.eof_kind,
                text: "",
                start: stop,
                stop: stop
            }
        }
        return self._tokens⁅self._pos⁆
    }

    micro mark_examined(mut self) -> unit {
        let next: usize = self._pos + 1
        if next > self._furthest {
            self._furthest = next
        }
    }

    micro record_diagnostic(mut self, code: utf8, message: utf8) -> unit {
        let mut token_index: usize = 0
        if self._furthest > 0 {
            token_index = self._furthest - 1
        }
        self._diagnostics.push(ParseDiagnostic {
            code: code,
            message: message,
            token_index: token_index
        })
    }

    micro consume_matched(mut self, token: ParseToken) -> unit {
        self._builder.leaf(token.kind, token.text.length(), self._pos as i32)
        self._pos = self._pos + 1
    }

    micro run_node(mut self, index: i32) -> bool {
        if index < 0 || index as usize >= self._grammar.nodes.length() {
            self.record_diagnostic("PARSE_INVALID_NODE", "组合子节点索引越界")
            return false
        }
        let node: ParserNode = self._grammar.nodes⁅index as usize⁆
        match node {
            case Literal { text }:
                let token: ParseToken = self.current_token()
                self.mark_examined()
                if token.kind == self._grammar.vocabulary.eof_kind || token.text != text {
                    return false
                }
                self.consume_matched(token)
                return true
            case Keyword { text }:
                let token: ParseToken = self.current_token()
                self.mark_examined()
                if token.kind != self._grammar.vocabulary.keyword_kind || token.text != text {
                    return false
                }
                self.consume_matched(token)
                return true
            case Symbol { text }:
                let token: ParseToken = self.current_token()
                self.mark_examined()
                if token.kind != self._grammar.vocabulary.symbol_kind || token.text != text {
                    return false
                }
                self.consume_matched(token)
                return true
            case TokenKind { kind }:
                let token: ParseToken = self.current_token()
                self.mark_examined()
                if token.kind != kind {
                    return false
                }
                self.consume_matched(token)
                return true
            case EndOfFile:
                let token: ParseToken = self.current_token()
                self.mark_examined()
                return token.kind == self._grammar.vocabulary.eof_kind
            case Sequence { items }:
                let cp: BuilderCheckpoint = self._builder.checkpoint()
                let saved_pos: usize = self._pos
                let mut item: usize = 0
                while item < items.length() {
                    if !self.run_node(items⁅item⁆) {
                        self._builder.rollback(cp)
                        self._pos = saved_pos
                        return false
                    }
                    item = item + 1
                }
                return true
            case Choice { alternatives }:
                let mut item: usize = 0
                while item < alternatives.length() {
                    let cp: BuilderCheckpoint = self._builder.checkpoint()
                    let saved_pos: usize = self._pos
                    let saved_committed: bool = self._committed
                    self._committed = false
                    if self.run_node(alternatives⁅item⁆) {
                        self._committed = saved_committed
                        return true
                    }
                    let failed_committed: bool = self._committed
                    self._builder.rollback(cp)
                    self._pos = saved_pos
                    self._committed = saved_committed
                    if failed_committed {
                        self._committed = true
                        return false
                    }
                    item = item + 1
                }
                return false
            case Optional { inner }:
                let cp: BuilderCheckpoint = self._builder.checkpoint()
                let saved_pos: usize = self._pos
                let saved_committed: bool = self._committed
                self._committed = false
                if self.run_node(inner) {
                    self._committed = saved_committed
                    return true
                }
                self._builder.rollback(cp)
                self._pos = saved_pos
                self._committed = saved_committed
                return true
            case Many { inner }:
                let mut running: bool = true
                while running {
                    let cp: BuilderCheckpoint = self._builder.checkpoint()
                    let saved_pos: usize = self._pos
                    if !self.run_node(inner) {
                        self._builder.rollback(cp)
                        self._pos = saved_pos
                        running = false
                    }
                    else if self._pos == saved_pos {
                        self._builder.rollback(cp)
                        self._pos = saved_pos
                        self.record_diagnostic("PARSE_REPETITION", "重复规则未消费输入，已阻止无限循环")
                        running = false
                    }
                }
                return true
            case Some { inner }:
                let cp_first: BuilderCheckpoint = self._builder.checkpoint()
                let saved_pos_first: usize = self._pos
                if !self.run_node(inner) {
                    self._builder.rollback(cp_first)
                    self._pos = saved_pos_first
                    return false
                }
                let mut running: bool = true
                while running {
                    let cp: BuilderCheckpoint = self._builder.checkpoint()
                    let saved_pos: usize = self._pos
                    if !self.run_node(inner) {
                        self._builder.rollback(cp)
                        self._pos = saved_pos
                        running = false
                    }
                    else if self._pos == saved_pos {
                        self._builder.rollback(cp)
                        self._pos = saved_pos
                        self.record_diagnostic("PARSE_REPETITION", "重复规则未消费输入，已阻止无限循环")
                        running = false
                    }
                }
                return true
            case SeparatedBy { inner, separator, allow_trailing }:
                let cp_all: BuilderCheckpoint = self._builder.checkpoint()
                let saved_pos_all: usize = self._pos
                if !self.run_node(inner) {
                    self._builder.rollback(cp_all)
                    self._pos = saved_pos_all
                    return false
                }
                let mut running: bool = true
                while running {
                    let cp: BuilderCheckpoint = self._builder.checkpoint()
                    let saved_pos: usize = self._pos
                    if !self.run_node(separator) {
                        self._builder.rollback(cp)
                        self._pos = saved_pos
                        running = false
                    }
                    else if self.run_node(inner) {
                        if self._pos == saved_pos {
                            running = false
                        }
                    }
                    else if allow_trailing {
                        running = false
                    }
                    else {
                        self._builder.rollback(cp)
                        self._pos = saved_pos
                        running = false
                    }
                }
                return true
            case DelimitedBy { inner, open, close }:
                let cp: BuilderCheckpoint = self._builder.checkpoint()
                let saved_pos: usize = self._pos
                if !self.run_node(open) || !self.run_node(inner) || !self.run_node(close) {
                    self._builder.rollback(cp)
                    self._pos = saved_pos
                    return false
                }
                return true
            case Lookahead { inner }:
                let cp: BuilderCheckpoint = self._builder.checkpoint()
                let saved_pos: usize = self._pos
                let saved_committed: bool = self._committed
                self._committed = false
                let ok: bool = self.run_node(inner)
                self._builder.rollback(cp)
                self._pos = saved_pos
                self._committed = saved_committed
                return ok
            case NotFollowedBy { inner }:
                let cp: BuilderCheckpoint = self._builder.checkpoint()
                let saved_pos: usize = self._pos
                let saved_committed: bool = self._committed
                self._committed = false
                let ok: bool = self.run_node(inner)
                self._builder.rollback(cp)
                self._pos = saved_pos
                self._committed = saved_committed
                return !ok
            case Named { kind, inner }:
                let cp: BuilderCheckpoint = self._builder.checkpoint()
                let saved_pos: usize = self._pos
                self._builder.begin_node(kind)
                if !self.run_node(inner) {
                    self._builder.rollback(cp)
                    self._pos = saved_pos
                    return false
                }
                self._builder.finish_node()
                return true
            case Commit { inner }:
                let cp: BuilderCheckpoint = self._builder.checkpoint()
                let saved_pos: usize = self._pos
                if !self.run_node(inner) {
                    self._builder.rollback(cp)
                    self._pos = saved_pos
                    return false
                }
                self._committed = true
                return true
            case Attempt { inner }:
                let cp: BuilderCheckpoint = self._builder.checkpoint()
                let saved_pos: usize = self._pos
                let saved_committed: bool = self._committed
                self._committed = false
                if self.run_node(inner) {
                    self._committed = saved_committed
                    return true
                }
                self._builder.rollback(cp)
                self._pos = saved_pos
                self._committed = saved_committed
                return false
            case Expected { inner, message }:
                let cp: BuilderCheckpoint = self._builder.checkpoint()
                let saved_pos: usize = self._pos
                if self.run_node(inner) {
                    return true
                }
                self._builder.rollback(cp)
                self._pos = saved_pos
                self.record_diagnostic("PARSE_EXPECTED", message)
                return false
            case Reference { name }:
                return self.run_reference(name)
        }
    }

    micro run_reference(mut self, name: utf8) -> bool {
        let rule_index: i32 = self._grammar.rule_node(name)
        if rule_index < 0 {
            self.record_diagnostic("PARSE_RULE", "引用了未定义的规则 `" ++ name ++ "`")
            return false
        }
        if self._memo_enabled {
            let hit: Option<MemoEntry> = self._memo.lookup(name, self._pos)
            if hit.is_some() {
                let entry: MemoEntry = hit.unwrap()
                if entry.examined_end > self._furthest {
                    self._furthest = entry.examined_end
                }
                if entry.ok {
                    self._builder.append_subtree(entry.sub_nodes, entry.root_offset)
                    self._pos = self._pos + entry.consumed
                    return true
                }
                if entry.message.length() > 0 {
                    self.record_diagnostic("PARSE_EXPECTED", entry.message)
                }
                return false
            }
        }
        let cp: BuilderCheckpoint = self._builder.checkpoint()
        let saved_pos: usize = self._pos
        let diagnostics_before: usize = self._diagnostics.length()
        let ok: bool = self.run_node(rule_index)
        if !ok && self._diagnostics.length() == diagnostics_before {
            self.record_diagnostic("PARSE_UNEXPECTED", "规则 `" ++ name ++ "` 无法在当前位置匹配")
        }
        if self._memo_enabled {
            let mut examined: usize = saved_pos
            if self._furthest > examined {
                examined = self._furthest
            }
            if ok {
                let base: usize = cp.nodes
                let total: usize = self._builder.node_count()
                let sub: [GreenNode] = self._builder.nodes_between(base, total)
                let root_rel: i32 = total as i32 - base as i32 - 1
                self._memo.store(MemoEntry {
                    rule: name,
                    start: saved_pos,
                    consumed: self._pos - saved_pos,
                    examined_end: examined,
                    ok: true,
                    root_offset: root_rel,
                    sub_nodes: sub,
                    message: ""
                })
            }
            else {
                self._memo.store(MemoEntry {
                    rule: name,
                    start: saved_pos,
                    consumed: 0,
                    examined_end: examined,
                    ok: false,
                    root_offset: -1,
                    sub_nodes: [],
                    message: self.last_message()
                })
            }
        }
        return ok
    }

    micro last_message(self) -> utf8 {
        let diagnostics: [ParseDiagnostic] = self._diagnostics.to_array()
        if diagnostics.length() == 0 {
            return ""
        }
        return diagnostics⁅diagnostics.length() - 1⁆.message
    }

    micro position(self) -> usize {
        return self._pos
    }

    micro examined_end(self) -> usize {
        return self._furthest
    }

    micro tree(self) -> GreenTree {
        return self._builder.build()
    }

    micro diagnostics(self) -> [ParseDiagnostic] {
        return self._diagnostics.to_array()
    }
}

# 全量解析入口：每次新建空缓存。
micro run_parser(grammar: Grammar, tokens: [ParseToken], rule: utf8) -> ParseRunResult {
    return run_parser_with(grammar, tokens, rule, MemoTable::new(), false, 0)
}

# 从指定 token 下标开始的全量解析入口（供语言层在既有 token 流中调用局部规则）。
micro run_parser_from(grammar: Grammar, tokens: [ParseToken], rule: utf8, start: usize) -> ParseRunResult {
    return run_parser_with(grammar, tokens, rule, MemoTable::new(), false, start)
}

# 增量解析入口：与全量共用同一执行器，仅复用调用方持有的缓存表。
# 调用方在文本编辑后必须先对缓存表执行 `invalidate_memo`。
micro run_parser_incremental(grammar: Grammar, tokens: [ParseToken], rule: utf8, memo: MemoTable) -> ParseRunResult {
    return run_parser_with(grammar, tokens, rule, memo, true, 0)
}

# 从指定 token 下标开始的增量解析入口。
micro run_parser_incremental_from(
    grammar: Grammar,
    tokens: [ParseToken],
    rule: utf8,
    memo: MemoTable,
    start: usize
) -> ParseRunResult {
    return run_parser_with(grammar, tokens, rule, memo, true, start)
}

micro run_parser_with(
    grammar: Grammar,
    tokens: [ParseToken],
    rule: utf8,
    memo: MemoTable,
    memo_enabled: bool,
    start: usize
) -> ParseRunResult {
    let runtime: ParserRuntime = ParserRuntime::new(grammar, tokens, memo, memo_enabled, start)
    let ok: bool = runtime.run_reference(rule)
    let tree: GreenTree = runtime.tree()
    let mut root: i32 = -1
    if tree.roots.length() > 0 {
        root = tree.roots⁅tree.roots.length() - 1⁆
    }
    return ParseRunResult {
        ok: ok,
        root: root,
        tree: tree,
        next: runtime.position(),
        examined_end: runtime.examined_end(),
        diagnostics: runtime.diagnostics()
    }
}

micro invalidate_memo(memo: MemoTable, edit_start: usize, old_length: usize, new_length: usize) -> unit {
    memo.invalidate(edit_start, old_length, new_length)
}
