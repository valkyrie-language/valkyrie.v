namespace std.data.text;

using std.data.text;

using std.collection::{ArrayList};
using std.types::{Option, Some, None};

# A borrowed lexical stream. Classification and spelling are read on demand;
# no parser token array is materialized.
structure ParserTokenView<Token> {
    tokens: [Token]
    spelling: micro(Token) -> utf8
    text_length: micro(Token) -> usize
    is_keyword: micro(Token) -> bool
    is_symbol: micro(Token) -> bool
    is_end: micro(Token) -> bool
}

micro parser_token_view<Token>(tokens: [Token], spelling: micro(Token) -> utf8, text_length: micro(Token) -> usize, is_keyword: micro(Token) -> bool, is_symbol: micro(Token) -> bool, is_end: micro(Token) -> bool) -> ParserTokenView<Token> {
    return ParserTokenView { tokens: tokens, spelling: spelling, text_length: text_length, is_keyword: is_keyword, is_symbol: is_symbol, is_end: is_end }
}

structure ParserRuleIdentity {
    index: usize
}

# Compact instructions. The grammar owns rule and syntax identities; tokens
# stay in the format's lexical stream.
unite ParserNode {
    [constructor]
    Literal { text: utf8 }
    [constructor]
    Keyword { text: utf8 }
    [constructor]
    Symbol { text: utf8 }
    [constructor]
    TokenKind { kind: usize }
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
    Named { kind: ParserSyntaxKind, inner: i32 }
    [constructor]
    Commit { inner: i32 }
    [constructor]
    Attempt { inner: i32 }
    [constructor]
    Expected { inner: i32, message: utf8 }
    [constructor]
    Reference { rule: ParserRuleIdentity }
}

micro parser_instruction_literal(text: utf8) -> ParserNode {
    return Literal { text: text }
}

micro parser_instruction_keyword(text: utf8) -> ParserNode {
    return Keyword { text: text }
}

micro parser_instruction_symbol(text: utf8) -> ParserNode {
    return Symbol { text: text }
}

micro parser_instruction_token_kind(kind: usize) -> ParserNode {
    return TokenKind { kind: kind }
}

micro parser_instruction_sequence(items: [i32]) -> ParserNode {
    return Sequence { items: items }
}

micro parser_instruction_choice(alternatives: [i32]) -> ParserNode {
    return Choice { alternatives: alternatives }
}

micro parser_instruction_optional(inner: i32) -> ParserNode {
    return Optional { inner: inner }
}

micro parser_instruction_many(inner: i32) -> ParserNode {
    return Many { inner: inner }
}

micro parser_instruction_some(inner: i32) -> ParserNode {
    return Some { inner: inner }
}

micro parser_instruction_separated_by(inner: i32, separator: i32, allow_trailing: bool) -> ParserNode {
    return SeparatedBy { inner: inner, separator: separator, allow_trailing: allow_trailing }
}

micro parser_instruction_delimited_by(inner: i32, open: i32, close: i32) -> ParserNode {
    return DelimitedBy { inner: inner, open: open, close: close }
}

micro parser_instruction_lookahead(inner: i32) -> ParserNode {
    return Lookahead { inner: inner }
}

micro parser_instruction_not_followed_by(inner: i32) -> ParserNode {
    return NotFollowedBy { inner: inner }
}

micro parser_instruction_reference(rule: ParserRuleIdentity) -> ParserNode {
    return Reference { rule: rule }
}

micro parser_instruction_node(kind: ParserSyntaxKind, inner: i32) -> ParserNode {
    return Named { kind: kind, inner: inner }
}

micro parser_instruction_commit(inner: i32) -> ParserNode {
    return Commit { inner: inner }
}

micro parser_instruction_attempt(inner: i32) -> ParserNode {
    return Attempt { inner: inner }
}

micro parser_instruction_expected(inner: i32, message: utf8) -> ParserNode {
    return Expected { inner: inner, message: message }
}

micro parser_instruction_eof() -> ParserNode {
    return EndOfFile
}

structure ParserRule {
    name: utf8
    node: i32
}

class Grammar {
    nodes: [ParserNode]
    rules: [ParserRule]
}

micro empty_parser_grammar() -> Grammar {
    return Grammar { nodes: [], rules: [] }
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
        return self.push(parser_instruction_literal(text))
    }

    micro keyword(mut self, text: utf8) -> i32 {
        return self.push(parser_instruction_keyword(text))
    }

    micro symbol(mut self, text: utf8) -> i32 {
        return self.push(parser_instruction_symbol(text))
    }

    micro token_kind(mut self, kind: usize) -> i32 {
        return self.push(parser_instruction_token_kind(kind))
    }

    micro sequence(mut self, items: [i32]) -> i32 {
        return self.push(parser_instruction_sequence(items))
    }

    micro choose(mut self, alternatives: [i32]) -> i32 {
        return self.push(parser_instruction_choice(alternatives))
    }

    micro optional(mut self, inner: i32) -> i32 {
        return self.push(parser_instruction_optional(inner))
    }

    micro many(mut self, inner: i32) -> i32 {
        return self.push(parser_instruction_many(inner))
    }

    micro some(mut self, inner: i32) -> i32 {
        return self.push(parser_instruction_some(inner))
    }

    micro separated_by(mut self, inner: i32, separator: i32, allow_trailing: bool) -> i32 {
        return self.push(parser_instruction_separated_by(inner, separator, allow_trailing))
    }

    micro delimited_by(mut self, inner: i32, open: i32, close: i32) -> i32 {
        return self.push(parser_instruction_delimited_by(inner, open, close))
    }

    micro lookahead(mut self, inner: i32) -> i32 {
        return self.push(parser_instruction_lookahead(inner))
    }

    micro not_followed_by(mut self, inner: i32) -> i32 {
        return self.push(parser_instruction_not_followed_by(inner))
    }

    micro reference(mut self, rule: ParserRuleIdentity) -> i32 {
        return self.push(parser_instruction_reference(rule))
    }

    micro named(mut self, kind: ParserSyntaxKind, inner: i32) -> i32 {
        return self.push(parser_instruction_node(kind, inner))
    }

    micro commit(mut self, inner: i32) -> i32 {
        return self.push(parser_instruction_commit(inner))
    }

    micro attempt(mut self, inner: i32) -> i32 {
        return self.push(parser_instruction_attempt(inner))
    }

    micro expected(mut self, inner: i32, message: utf8) -> i32 {
        return self.push(parser_instruction_expected(inner, message))
    }

    micro eof(mut self) -> i32 {
        return self.push(parser_instruction_eof())
    }

    # 注册具名规则：规则体统一包一层同名 Green 节点，保证缓存条目有唯一根。
    # 返回可复用的引用节点；规则体内部可以前向引用尚未注册的规则名。
    micro rule(mut self, name: utf8, inner: i32) -> ParserRuleIdentity {
        let identity: ParserRuleIdentity = ParserRuleIdentity { index: self._rules.length() }
        self._rules.push(ParserRule {
            name: name,
            node: inner
        })
        return identity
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
    root: Option<GreenNode>
    tree: GreenTree
    next: usize
    examined_end: usize
    diagnostics: [ParseDiagnostic]
}

class ParserRuntime<Token, Cache> {
    _grammar: Grammar
    _input: ParserTokenView<Token>
    _classify: micro(Token) -> usize
    _pos: usize
    _furthest: usize
    _committed: bool
    _builder: GreenBuilder
    _rule_cache: Option<Cache>
    _diagnostics: ArrayList<ParseDiagnostic>
}

imply ParserRuntime<Token, Cache> {
    micro new(grammar: Grammar, input: ParserTokenView<Token>, classify: micro(Token) -> usize, rule_cache: Option<Cache>, start: usize) -> Self {
        return ParserRuntime {
            _grammar: grammar,
            _input: input,
            _classify: classify,
            _pos: start,
            _furthest: start,
            _committed: false,
            _builder: GreenBuilder::new(),
            _rule_cache: rule_cache,
            _diagnostics: ArrayList::new(8)
        }
    }

    micro current_token(mut self) -> Option<Token> {
        self.mark_examined()
        if self._pos >= self._input.tokens.length() {
            return None
        }
        return Some(self._input.tokens⁅self._pos⁆)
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

    micro consume_matched(mut self, token: Token) -> unit {
        self._builder.leaf(self._input.text_length(token))
        self._pos = self._pos + 1
    }

    micro run_node(mut self, index: i32) -> bool
        where Cache: ParserCache
    {
        if index < 0 || index as usize >= self._grammar.nodes.length() {
            self.record_diagnostic("PARSE_INVALID_NODE", "组合子节点索引越界")
            return false
        }
        let node: ParserNode = self._grammar.nodes⁅index as usize⁆
        match node {
            case Literal { text }:
                let observed: Option<Token> = self.current_token()
                if observed.is_none() {
                    return false
                }
                let token: Token = observed.unwrap()
                if self._input.is_end(token) || self._input.spelling(token) != text {
                    return false
                }
                self.consume_matched(token)
                return true
            case Keyword { text }:
                let observed: Option<Token> = self.current_token()
                if observed.is_none() {
                    return false
                }
                let token: Token = observed.unwrap()
                if !self._input.is_keyword(token) || self._input.spelling(token) != text {
                    return false
                }
                self.consume_matched(token)
                return true
            case Symbol { text }:
                let observed: Option<Token> = self.current_token()
                if observed.is_none() {
                    return false
                }
                let token: Token = observed.unwrap()
                if !self._input.is_symbol(token) || self._input.spelling(token) != text {
                    return false
                }
                self.consume_matched(token)
                return true
            case TokenKind { kind }:
                let observed: Option<Token> = self.current_token()
                if observed.is_none() {
                    return false
                }
                let token: Token = observed.unwrap()
                if self._classify(token) != kind || self._input.is_end(token) {
                    return false
                }
                self.consume_matched(token)
                return true
            case EndOfFile:
                let observed: Option<Token> = self.current_token()
                return observed.is_none() || self._input.is_end(observed.unwrap())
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
            case Reference { rule }:
                return self.run_reference(rule)
        }
    }

    micro run_reference(mut self, rule: ParserRuleIdentity) -> bool
        where Cache: ParserCache
    {
        let rule_index: usize = rule.index
        if rule_index >= self._grammar.rules.length() {
            self.record_diagnostic("PARSE_RULE", "Undefined grammar rule")
            return false
        }
        let definition: ParserRule = self._grammar.rules⁅rule_index⁆
        let start: usize = self._pos
        if self._rule_cache.is_some() {
            match self._rule_cache.unwrap().lookup_parser_rule(rule, start) {
                case Some(entry):
                    if entry.examined_end > self._furthest {
                        self._furthest = entry.examined_end
                    }
                    self._builder.attach(entry.subtree)
                    self._pos = start + entry.consumed
                    return true
                case None:
                    ()
            }
        }
        let checkpoint: BuilderCheckpoint = self._builder.checkpoint()
        let outer_examined: usize = self._furthest
        let diagnostics_before: usize = self._diagnostics.length()
        let committed_before: bool = self._committed
        self._furthest = start
        self._builder.begin_rule(rule)
        let matched: bool = self.run_node(definition.node)
        let examined: usize = self._furthest
        if !matched {
            self._builder.rollback(checkpoint)
            self._pos = start
            if self._diagnostics.length() == diagnostics_before {
                self.record_diagnostic("PARSE_UNEXPECTED", "Rule did not match: " ++ definition.name)
            }
        }
        else {
            let subtree: GreenNode = self._builder.finish_node()
            if self._rule_cache.is_some() && !committed_before && !self._committed && self._diagnostics.length() == diagnostics_before {
                let mut cache: Cache = self._rule_cache.unwrap()
                cache.store_parser_rule(ParserCachedRule {
                    rule: rule,
                    start: start,
                    consumed: self._pos - start,
                    examined_end: examined,
                    subtree: subtree
                })
            }
        }
        if outer_examined > self._furthest {
            self._furthest = outer_examined
        }
        return matched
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

micro run_parser_from<Token>(grammar: Grammar, input: ParserTokenView<Token>, classify: micro(Token) -> usize, rule: ParserRuleIdentity, start: usize) -> ParseRunResult {
    let cache: Option<DisabledParserCache> = None
    return run_parser_with(grammar, input, classify, rule, cache, start)
}

micro run_parser_incremental_from<Token, Cache>(grammar: Grammar, input: ParserTokenView<Token>, classify: micro(Token) -> usize, rule: ParserRuleIdentity, rule_cache: Cache, start: usize) -> ParseRunResult
    where Cache: ParserCache
{
    let cache: Option<Cache> = Some(rule_cache)
    return run_parser_with(grammar, input, classify, rule, cache, start)
}

private micro run_parser_with<Token, Cache>(
    grammar: Grammar,
    input: ParserTokenView<Token>,
    classify: micro(Token) -> usize,
    rule: ParserRuleIdentity,
    rule_cache: Option<Cache>,
    start: usize
) -> ParseRunResult
    where Cache: ParserCache
{
    let runtime: ParserRuntime<Token, Cache> = ParserRuntime::new(grammar, input, classify, rule_cache, start)
    let ok: bool = runtime.run_reference(rule)
    let tree: GreenTree = runtime.tree()
    let mut root: Option<GreenNode> = None
    if tree.roots.is_some() {
        root = Some(tree.roots.unwrap().node)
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
