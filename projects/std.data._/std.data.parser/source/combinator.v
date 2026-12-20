namespace std.data.parser;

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

# 组合子节点：以稳定 tag 字符串分派，避免框架自身依赖具体语言的枚举或闭包。
structure ParserNode {
    tag: utf8
    kind: utf8
    items: [i32]
    inner: i32
    separator: i32
    allow_trailing: bool
    message: utf8
}

micro pn_base(tag: utf8) -> ParserNode {
    return ParserNode {
        tag: tag,
        kind: "",
        items: [],
        inner: -1,
        separator: -1,
        allow_trailing: false,
        message: ""
    }
}

micro pn_literal(text: utf8) -> ParserNode {
    let mut node: ParserNode = pn_base("literal")
    node.kind = text
    return node
}

micro pn_keyword(text: utf8) -> ParserNode {
    let mut node: ParserNode = pn_base("keyword")
    node.kind = text
    return node
}

micro pn_symbol(text: utf8) -> ParserNode {
    let mut node: ParserNode = pn_base("symbol")
    node.kind = text
    return node
}

micro pn_token_kind(kind: utf8) -> ParserNode {
    let mut node: ParserNode = pn_base("token_kind")
    node.kind = kind
    return node
}

micro pn_sequence(items: [i32]) -> ParserNode {
    let mut node: ParserNode = pn_base("sequence")
    node.items = items
    return node
}

micro pn_choice(alternatives: [i32]) -> ParserNode {
    let mut node: ParserNode = pn_base("choice")
    node.items = alternatives
    return node
}

micro pn_optional(inner: i32) -> ParserNode {
    let mut node: ParserNode = pn_base("optional")
    node.inner = inner
    return node
}

micro pn_many(inner: i32) -> ParserNode {
    let mut node: ParserNode = pn_base("many")
    node.inner = inner
    return node
}

micro pn_some(inner: i32) -> ParserNode {
    let mut node: ParserNode = pn_base("some")
    node.inner = inner
    return node
}

micro pn_separated_by(inner: i32, separator: i32, allow_trailing: bool) -> ParserNode {
    let mut node: ParserNode = pn_base("separated_by")
    node.inner = inner
    node.separator = separator
    node.allow_trailing = allow_trailing
    return node
}

micro pn_delimited_by(inner: i32, open: i32, close: i32) -> ParserNode {
    let mut node: ParserNode = pn_base("delimited_by")
    node.inner = inner
    node.items = [inner, open, close]
    return node
}

micro pn_lookahead(inner: i32) -> ParserNode {
    let mut node: ParserNode = pn_base("lookahead")
    node.inner = inner
    return node
}

micro pn_not_followed_by(inner: i32) -> ParserNode {
    let mut node: ParserNode = pn_base("not_followed_by")
    node.inner = inner
    return node
}

micro pn_reference(name: utf8) -> ParserNode {
    let mut node: ParserNode = pn_base("reference")
    node.kind = name
    return node
}

micro pn_node(kind: utf8, inner: i32) -> ParserNode {
    let mut node: ParserNode = pn_base("node")
    node.kind = kind
    node.inner = inner
    return node
}

micro pn_commit(inner: i32) -> ParserNode {
    let mut node: ParserNode = pn_base("commit")
    node.inner = inner
    return node
}

micro pn_attempt(inner: i32) -> ParserNode {
    let mut node: ParserNode = pn_base("attempt")
    node.inner = inner
    return node
}

micro pn_expected(inner: i32, message: utf8) -> ParserNode {
    let mut node: ParserNode = pn_base("expected")
    node.inner = inner
    node.message = message
    return node
}

micro pn_eof() -> ParserNode {
    return pn_base("eof")
}

structure ParserRule {
    name: utf8
    node: i32
}

# 已冻结的语法：节点表 + 具名规则表。
class Grammar {
    nodes: [ParserNode]
    rules: [ParserRule]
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
}

imply GrammarBuilder {
    micro new() -> Self {
        return GrammarBuilder {
            _nodes: ArrayList::new(64),
            _rules: ArrayList::new(16)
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
            rules: self._rules.to_array()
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
                kind: "eof",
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
            return false
        }
        let node: ParserNode = self._grammar.nodes⁅index as usize⁆
        if node.tag == "literal" {
            let token: ParseToken = self.current_token()
            self.mark_examined()
            if token.kind == "eof" || token.text != node.kind {
                return false
            }
            self.consume_matched(token)
            return true
        }
        if node.tag == "keyword" {
            let token: ParseToken = self.current_token()
            self.mark_examined()
            if token.kind != "identifier" || token.text != node.kind {
                return false
            }
            self.consume_matched(token)
            return true
        }
        if node.tag == "symbol" {
            let token: ParseToken = self.current_token()
            self.mark_examined()
            if token.kind != "symbol" || token.text != node.kind {
                return false
            }
            self.consume_matched(token)
            return true
        }
        if node.tag == "token_kind" {
            let token: ParseToken = self.current_token()
            self.mark_examined()
            if token.kind != node.kind {
                return false
            }
            self.consume_matched(token)
            return true
        }
        if node.tag == "eof" {
            let token: ParseToken = self.current_token()
            self.mark_examined()
            return token.kind == "eof"
        }
        if node.tag == "sequence" {
            let cp: BuilderCheckpoint = self._builder.checkpoint()
            let saved_pos: usize = self._pos
            let mut item: usize = 0
            while item < node.items.length() {
                if !self.run_node(node.items⁅item⁆) {
                    self._builder.rollback(cp)
                    self._pos = saved_pos
                    return false
                }
                item = item + 1
            }
            return true
        }
        if node.tag == "choice" {
            let mut item: usize = 0
            while item < node.items.length() {
                let cp: BuilderCheckpoint = self._builder.checkpoint()
                let saved_pos: usize = self._pos
                let saved_committed: bool = self._committed
                self._committed = false
                if self.run_node(node.items⁅item⁆) {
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
        }
        if node.tag == "optional" {
            let cp: BuilderCheckpoint = self._builder.checkpoint()
            let saved_pos: usize = self._pos
            let saved_committed: bool = self._committed
            self._committed = false
            if self.run_node(node.inner) {
                self._committed = saved_committed
                return true
            }
            self._builder.rollback(cp)
            self._pos = saved_pos
            self._committed = saved_committed
            return true
        }
        if node.tag == "many" {
            let mut running: bool = true
            while running {
                let cp: BuilderCheckpoint = self._builder.checkpoint()
                let saved_pos: usize = self._pos
                if !self.run_node(node.inner) {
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
        }
        if node.tag == "some" {
            let cp_first: BuilderCheckpoint = self._builder.checkpoint()
            let saved_pos_first: usize = self._pos
            if !self.run_node(node.inner) {
                self._builder.rollback(cp_first)
                self._pos = saved_pos_first
                return false
            }
            let mut running: bool = true
            while running {
                let cp: BuilderCheckpoint = self._builder.checkpoint()
                let saved_pos: usize = self._pos
                if !self.run_node(node.inner) {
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
        }
        if node.tag == "separated_by" {
            let cp_all: BuilderCheckpoint = self._builder.checkpoint()
            let saved_pos_all: usize = self._pos
            if !self.run_node(node.inner) {
                self._builder.rollback(cp_all)
                self._pos = saved_pos_all
                return false
            }
            let mut running: bool = true
            while running {
                let cp: BuilderCheckpoint = self._builder.checkpoint()
                let saved_pos: usize = self._pos
                if !self.run_node(node.separator) {
                    self._builder.rollback(cp)
                    self._pos = saved_pos
                    running = false
                }
                else if self.run_node(node.inner) {
                    if self._pos == saved_pos {
                        running = false
                    }
                }
                else if node.allow_trailing {
                    running = false
                }
                else {
                    self._builder.rollback(cp)
                    self._pos = saved_pos
                    running = false
                }
            }
            return true
        }
        if node.tag == "delimited_by" {
            let cp: BuilderCheckpoint = self._builder.checkpoint()
            let saved_pos: usize = self._pos
            let open_index: i32 = node.items⁅1⁆
            let close_index: i32 = node.items⁅2⁆
            if !self.run_node(open_index) || !self.run_node(node.inner) || !self.run_node(close_index) {
                self._builder.rollback(cp)
                self._pos = saved_pos
                return false
            }
            return true
        }
        if node.tag == "lookahead" {
            let cp: BuilderCheckpoint = self._builder.checkpoint()
            let saved_pos: usize = self._pos
            let saved_committed: bool = self._committed
            self._committed = false
            let ok: bool = self.run_node(node.inner)
            self._builder.rollback(cp)
            self._pos = saved_pos
            self._committed = saved_committed
            return ok
        }
        if node.tag == "not_followed_by" {
            let cp: BuilderCheckpoint = self._builder.checkpoint()
            let saved_pos: usize = self._pos
            let saved_committed: bool = self._committed
            self._committed = false
            let ok: bool = self.run_node(node.inner)
            self._builder.rollback(cp)
            self._pos = saved_pos
            self._committed = saved_committed
            return !ok
        }
        if node.tag == "node" {
            let cp: BuilderCheckpoint = self._builder.checkpoint()
            let saved_pos: usize = self._pos
            self._builder.begin_node(node.kind)
            if !self.run_node(node.inner) {
                self._builder.rollback(cp)
                self._pos = saved_pos
                return false
            }
            self._builder.finish_node()
            return true
        }
        if node.tag == "commit" {
            let cp: BuilderCheckpoint = self._builder.checkpoint()
            let saved_pos: usize = self._pos
            if !self.run_node(node.inner) {
                self._builder.rollback(cp)
                self._pos = saved_pos
                return false
            }
            self._committed = true
            return true
        }
        if node.tag == "attempt" {
            let cp: BuilderCheckpoint = self._builder.checkpoint()
            let saved_pos: usize = self._pos
            let saved_committed: bool = self._committed
            self._committed = false
            if self.run_node(node.inner) {
                self._committed = saved_committed
                return true
            }
            self._builder.rollback(cp)
            self._pos = saved_pos
            self._committed = saved_committed
            return false
        }
        if node.tag == "expected" {
            let cp: BuilderCheckpoint = self._builder.checkpoint()
            let saved_pos: usize = self._pos
            if self.run_node(node.inner) {
                return true
            }
            self._builder.rollback(cp)
            self._pos = saved_pos
            self.record_diagnostic("PARSE_EXPECTED", node.message)
            return false
        }
        if node.tag == "reference" {
            return self.run_reference(node.kind)
        }
        return false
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
