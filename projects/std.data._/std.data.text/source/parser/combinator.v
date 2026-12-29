namespace std.data.text;

using std.data.text.{SyntaxNode, SyntaxTree, SyntaxBuilder, SyntaxBuilderCheckpoint, ParserCache, DisabledParserCache, ParserCachedRule, DataSettings, parser_rule_observations_still_valid, TokenSlotIndex, new_token_slot_index};
using std.collection.{ArrayList};
using std.types.{Option, Some, None};

# 试探不匹配、已提交失败、等待输入、取消与预算耗尽分别处理。
# - `Mismatch`：可回溯的普通不匹配，有序选择可尝试下一分支。
# - `Committed`：内部提交后失败，阻止选择回退到后续分支。
# - `NeedMoreInput`：输入尚未终结却需要更多单元，不能误判 EOF。
# - `Cancelled`：宿主取消，不发布未提交结果或负缓存。
# - `BudgetExhausted`：深度或步数预算耗尽，带位置与原因。
enums ParseFailureKind {
    Mismatch
    Committed
    NeedMoreInput
    Cancelled
    BudgetExhausted
}

structure ParseFailure {
    kind: ParseFailureKind
    position: usize
    message: utf8
    expected: [utf8]
}

structure ParseDiagnostic {
    code: utf8
    message: utf8
    position: usize
}

# 一条规则调用的结果：是否匹配、失败类别、消费与观察区间、EOF 事实与产出节点。
# 回溯只撤销游标、事件与试探诊断；读观察与预算消耗不回滚。
structure RuleResult<K, N> {
    matched: bool
    failure: Option<ParseFailure>
    start: usize
    next: usize
    examined_start: usize
    examined_end: usize
    observed_eof: bool
    node: Option<SyntaxNode<K, N>>
}

# 规则执行检查点：只包含可撤销项（游标、提交标记、深度、可变状态、构树器与试探诊断）。
# 步数与观察区间（已检查输入、EOF 观察）属于执行成本与增量失效依据，回溯时保留，不在此结构内。
structure RuleCheckpoint<K, N> {
    position: usize
    committed: bool
    depth: usize
    state: usize
    builder: SyntaxBuilderCheckpoint<K, N>
    diagnostics_length: usize
}

# 借用的词法单元视图；类别与拼写按需读取，不物化第二份 token 表。
# 词汇分类（关键字/符号/结束符）由调用方谓词给出，公共层不枚举具体语言。
structure ParserTokenView<Token, K> {
    tokens: [Token]
    token_kind: micro(Token) -> K
    spelling: micro(Token) -> utf8
    text_length: micro(Token) -> usize
    is_keyword: micro(Token) -> bool
    is_symbol: micro(Token) -> bool
    is_end: micro(Token) -> bool
    # 输入是否已经终结：未终结时越过当前已给单元是“等待更多输入”，
    # 不得误判为文末匹配失败，也不得登记 EOF 观察。
    input_complete: bool
}

micro parser_token_view<Token, K>(
    tokens: [Token],
    token_kind: micro(Token) -> K,
    spelling: micro(Token) -> utf8,
    text_length: micro(Token) -> usize,
    is_keyword: micro(Token) -> bool,
    is_symbol: micro(Token) -> bool,
    is_end: micro(Token) -> bool,
    input_complete: bool
) -> ParserTokenView<Token, K> {
    return ParserTokenView {
        tokens: tokens,
        token_kind: token_kind,
        spelling: spelling,
        text_length: text_length,
        is_keyword: is_keyword,
        is_symbol: is_symbol,
        is_end: is_end,
        input_complete: input_complete
    }
}

structure ParserRuleIdentity {
    index: usize
}

# 组合子/Pratt 结构身份：规则计划与 Pratt 规则携带的语法类别身份索引。
# 实际结构节点类别由格式经运行时的 N 绑定；本结构只保留稳定身份，不携带树节点。
structure ParserSyntaxKind {
    index: usize
}

micro parser_syntax_kind_identity(kind: ParserSyntaxKind) -> ParserSyntaxKind {
    return kind
}

# 紧凑规则计划。文法拥有规则与结构身份；token 仍留在格式自己的词法流中。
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

# 组合子构造器：文法作者只描述规则结构，不手动管理缓存或失效。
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

    # 注册具名规则：返回可复用的引用节点；规则体内部可以前向引用尚未注册的规则。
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

# 规则缓存派发经显式约束的泛型辅助函数，避免在类的 imply 方法里重复解析
# 同一组候选；外层 Cache 约束由 RuleRuntime 声明统一提供。
micro parser_cache_lookup<K, N, Cache>(
    cache: Cache,
    rule: ParserRuleIdentity,
    start: usize,
    revision_generation: usize,
    context_fingerprint: usize
) -> Option<ParserCachedRule<K, N>> where Cache: ParserCache<K, N> {
    return cache.lookup_parser_rule(rule, start, revision_generation, context_fingerprint)
}

micro parser_cache_store<K, N, Cache>(
    cache: Cache,
    entry: ParserCachedRule<K, N>
) -> unit where Cache: ParserCache<K, N> {
    return cache.store_parser_rule(entry)
}

micro parser_cache_disabled_lookup<K, N, Cache>(
    cache: Cache,
    rule: ParserRuleIdentity,
    start: usize,
    revision_generation: usize,
    context_fingerprint: usize
) -> Option<ParserCachedRule<K, N>> {
    return None
}

micro parser_cache_disabled_store<K, N, Cache>(
    cache: Cache,
    entry: ParserCachedRule<K, N>
) -> unit {
    return
}

class ParserCacheAdapter<K, N, Cache> {
    lookup_fn: micro(Cache, ParserRuleIdentity, usize, usize, usize) -> Option<ParserCachedRule<K, N>>
    store_fn: micro(Cache, ParserCachedRule<K, N>) -> unit
}

imply ParserCacheAdapter<K, N, Cache> {
    micro disabled() -> Self {
        let lookup: micro(Cache, ParserRuleIdentity, usize, usize, usize) -> Option<ParserCachedRule<K, N>> = parser_cache_disabled_lookup
        let store: micro(Cache, ParserCachedRule<K, N>) -> unit = parser_cache_disabled_store
        return ParserCacheAdapter {
            lookup_fn: lookup,
            store_fn: store
        }
    }

    micro bound() -> Self where Cache: ParserCache<K, N> {
        let lookup: micro(Cache, ParserRuleIdentity, usize, usize, usize) -> Option<ParserCachedRule<K, N>> = parser_cache_lookup
        let store: micro(Cache, ParserCachedRule<K, N>) -> unit = parser_cache_store
        return ParserCacheAdapter {
            lookup_fn: lookup,
            store_fn: store
        }
    }

    micro lookup(self, cache: Cache, rule: ParserRuleIdentity, start: usize, revision_generation: usize, context_fingerprint: usize) -> Option<ParserCachedRule<K, N>> {
        return self.lookup_fn(cache, rule, start, revision_generation, context_fingerprint)
    }

    micro store(self, cache: Cache, entry: ParserCachedRule<K, N>) -> unit {
        self.store_fn(cache, entry)
    }
}

# 唯一规则执行运行时：组合子计划、手写规则与 Pratt 共享同一游标、观察、
# 事件构树、预算、事务与错误路径。输入可以是字符视图或词法单元视图；
# 同一规则可直接产值、发已提交事件或产出结构节点。
class RuleRuntime<Token, K, N, Cache> {
    _grammar: Grammar
    _view: ParserTokenView<Token, K>
    _classify: micro(Token) -> usize
    _bind_kind: micro(ParserSyntaxKind) -> N
    _cache_adapter: ParserCacheAdapter<K, N, Cache>
    _settings: DataSettings
    _generation: usize
    _fingerprint: usize
    _max_steps: usize
    _position: usize
    _committed: bool
    _depth: usize
    _steps: usize
    _cancelled: bool
    _observed_start: usize
    _examined_end: usize
    _observed_eof: bool
    _state: usize
    _builder: SyntaxBuilder<K, N>
    _active_rules: ArrayList<usize>
    _active_positions: ArrayList<usize>
    _active_states: ArrayList<usize>
    _diagnostics: ArrayList<ParseDiagnostic>
    _rule_cache: Option<Cache>
}

imply RuleRuntime<Token, K, N, Cache> {
    micro new(
        grammar: Grammar,
        view: ParserTokenView<Token, K>,
        classify: micro(Token) -> usize,
        bind_kind: micro(ParserSyntaxKind) -> N,
        settings: DataSettings,
        generation: usize,
        fingerprint: usize,
        rule_cache: Option<Cache>,
        start: usize
    ) -> Self where Cache: ParserCache<K, N> {
        return RuleRuntime {
            _grammar: grammar,
            _view: view,
            _classify: classify,
            _bind_kind: bind_kind,
            _cache_adapter: ParserCacheAdapter::bound(),
            _settings: settings,
            _generation: generation,
            _fingerprint: fingerprint,
            _max_steps: 1 << 20,
            _position: start,
            _committed: false,
            _depth: 0,
            _steps: 0,
            _cancelled: false,
            _observed_start: start,
            _examined_end: start,
            _observed_eof: false,
            _state: 0,
            _builder: SyntaxBuilder::new(),
            _active_rules: ArrayList::new(16),
            _active_positions: ArrayList::new(16),
            _active_states: ArrayList::new(16),
            _diagnostics: ArrayList::new(8),
            _rule_cache: rule_cache
        }
    }

    micro new_without_cache(
        grammar: Grammar,
        view: ParserTokenView<Token, K>,
        classify: micro(Token) -> usize,
        bind_kind: micro(ParserSyntaxKind) -> N,
        settings: DataSettings,
        generation: usize,
        fingerprint: usize,
        start: usize
    ) -> Self {
        let rule_cache: Option<Cache> = None
        return RuleRuntime {
            _grammar: grammar,
            _view: view,
            _classify: classify,
            _bind_kind: bind_kind,
            _cache_adapter: ParserCacheAdapter::disabled(),
            _settings: settings,
            _generation: generation,
            _fingerprint: fingerprint,
            _max_steps: 1 << 20,
            _position: start,
            _committed: false,
            _depth: 0,
            _steps: 0,
            _cancelled: false,
            _observed_start: start,
            _examined_end: start,
            _observed_eof: false,
            _state: 0,
            _builder: SyntaxBuilder::new(),
            _active_rules: ArrayList::new(16),
            _active_positions: ArrayList::new(16),
            _active_states: ArrayList::new(16),
            _diagnostics: ArrayList::new(8),
            _rule_cache: rule_cache
        }
    }

    micro position(self) -> usize {
        return self._position
    }

    micro view(self) -> ParserTokenView<Token, K> {
        return self._view
    }

    micro consume_current(mut self) -> unit {
        match self.current() {
            case Some(token):
                self.consume_matched(token)
            case None:
                ()
        }
    }

    micro examined_start(self) -> usize {
        return self._observed_start
    }

    micro examined_end(self) -> usize {
        return self._examined_end
    }

    micro observed_eof(self) -> bool {
        return self._observed_eof
    }

    micro diagnostics(self) -> [ParseDiagnostic] {
        return self._diagnostics.to_array()
    }

    micro tree(mut self) -> Option<SyntaxTree<K, N>> {
        return self._builder.build()
    }

    micro state(self) -> usize {
        return self._state
    }

    micro set_state(mut self, state: usize) -> unit {
        self._state = state
    }

    micro cancel(mut self) -> unit {
        self._cancelled = true
    }

    private micro observe(mut self, index: usize) -> unit {
        if index < self._observed_start {
            self._observed_start = index
        }
        if index > self._examined_end {
            self._examined_end = index
        }
    }

    private micro observe_eof(mut self) -> unit {
        self._observed_eof = true
    }

    micro current(mut self) -> Option<Token> {
        self.observe(self._position)
        if self._position >= self._view.tokens.length() {
            if self._view.input_complete {
                self.observe_eof()
            }
            return None
        }
        let token: Token = self._view.tokens⁅self._position⁆
        if self._view.is_end(token) {
            self.observe_eof()
        }
        return Some(token)
    }

    micro lookahead(mut self, distance: usize) -> Option<Token> {
        let index: usize = self._position + distance
        self.observe(index)
        if index >= self._view.tokens.length() {
            if self._view.input_complete {
                self.observe_eof()
            }
            return None
        }
        return Some(self._view.tokens⁅index⁆)
    }

    micro at_end(mut self) -> bool {
        match self.current() {
            case None:
                return true
            case Some(token):
                return self._view.is_end(token)
        }
    }

    micro checkpoint(self) -> RuleCheckpoint<K, N> {
        return RuleCheckpoint {
            position: self._position,
            committed: self._committed,
            depth: self._depth,
            state: self._state,
            builder: self._builder.checkpoint(),
            diagnostics_length: self._diagnostics.length()
        }
    }

    micro restore(mut self, checkpoint: RuleCheckpoint<K, N>) -> unit {
        self._position = checkpoint.position
        self._committed = checkpoint.committed
        self._depth = checkpoint.depth
        self._state = checkpoint.state
        self._builder.rollback(checkpoint.builder)
        while self._diagnostics.length() > checkpoint.diagnostics_length {
            self._diagnostics.pop()
        }
    }

    private micro plain_mismatch(self, result: RuleResult<K, N>) -> bool {
        if result.matched {
            return false
        }
        match result.failure {
            case Some(failure):
                match failure.kind {
                    case Mismatch:
                        return true
                    else:
                        return false
                }
            case None:
                return false
        }
    }

    private micro propagate_failure(self, child: RuleResult<K, N>) -> RuleResult<K, N> {
        match child.failure {
            case Some(failure):
                return self.failure(failure.kind, failure.message, failure.expected)
            case None:
                return self.failure(Mismatch, "rule did not match", [])
        }
    }

    micro record_diagnostic(mut self, code: utf8, message: utf8) -> unit {
        self._diagnostics.push(ParseDiagnostic {
            code: code,
            message: message,
            position: self._position
        })
    }

    private micro failure(self, kind: ParseFailureKind, message: utf8, expected: [utf8]) -> RuleResult<K, N> {
        return RuleResult {
            matched: false,
            failure: Some(ParseFailure { kind: kind, position: self._position, message: message, expected: expected }),
            start: self._position,
            next: self._position,
            examined_start: self._observed_start,
            examined_end: self._examined_end,
            observed_eof: self._observed_eof,
            node: None
        }
    }

    private micro success(self, start: usize, node: Option<SyntaxNode<K, N>>) -> RuleResult<K, N> {
        return RuleResult {
            matched: true,
            failure: None,
            start: start,
            next: self._position,
            examined_start: self._observed_start,
            examined_end: self._examined_end,
            observed_eof: self._observed_eof,
            node: node
        }
    }

    private micro missing_input(self, expected: [utf8]) -> RuleResult<K, N> {
        if self._view.input_complete {
            return self.failure(Mismatch, "unexpected end of input", expected)
        }
        return self.failure(NeedMoreInput, "more input required", expected)
    }

    private micro budget_exhausted(self) -> RuleResult<K, N> {
        return self.failure(BudgetExhausted, "Parse budget exhausted", [])
    }

    private micro check_budget(mut self) -> Option<RuleResult<K, N>> {
        if self._cancelled {
            return Some(self.failure(Cancelled, "Parse cancelled", []))
        }
        if self._steps > self._max_steps {
            return Some(self.budget_exhausted())
        }
        if self._depth > self._settings.max_depth {
            return Some(self.budget_exhausted())
        }
        return None
    }

    private micro consume_matched(mut self, token: Token) -> unit {
        self._builder.token_leaf(self._view.token_kind(token), self._view.text_length(token))
        self._position = self._position + 1
    }

    private micro credit_observation(mut self, examined_start: usize, examined_end: usize, observed_eof: bool) -> unit {
        if examined_start < self._observed_start {
            self._observed_start = examined_start
        }
        if examined_end > self._examined_end {
            self._examined_end = examined_end
        }
        if observed_eof {
            self._observed_eof = true
        }
    }

    micro run_reference(mut self, rule: ParserRuleIdentity) -> RuleResult<K, N> {
        let rule_index: usize = rule.index
        if rule_index >= self._grammar.rules.length() {
            self.record_diagnostic("PARSE_RULE", "Undefined grammar rule")
            return self.failure(Mismatch, "undefined rule", [])
        }
        # 同一规则只有在相同位置且没有状态进展时再次进入才是无进展左递归。
        let mut active: usize = 0
        while active < self._active_rules.length() {
            if self._active_rules⁅active⁆ == rule_index && self._active_positions⁅active⁆ == self._position && self._active_states⁅active⁆ == self._state {
                self.record_diagnostic("PARSE_LEFT_RECURSION", "Left-recursive rule call without progress")
                return self.failure(Committed, "left recursion", [])
            }
            active = active + 1
        }
        let definition: ParserRule = self._grammar.rules⁅rule_index⁆
        let start: usize = self._position
        let rule_entry_state: usize = self._state
        if self._rule_cache.is_some() {
            match self._cache_adapter.lookup(self._rule_cache.unwrap(), rule, start, self._generation, self._fingerprint) {
                case Some(entry):
                    if parser_rule_observations_still_valid(
                        entry,
                        new_token_slot_index(start),
                        self._state,
                        self._fingerprint,
                        self._view.tokens.length(),
                        self._view.input_complete
                    ) {
                        self.credit_observation(entry.examined_start, entry.examined_end, entry.observed_eof)
                        self._builder.attach(entry.subtree)
                        self._position = start + entry.consumed
                        return self.success(start, Some(entry.subtree))
                    }
                case None:
                    ()
            }
        }
        let checkpoint: RuleCheckpoint<K, N> = self.checkpoint()
        let outer_observed_start: usize = self._observed_start
        let outer_examined_end: usize = self._examined_end
        let outer_observed_eof: bool = self._observed_eof
        let diagnostics_before: usize = self._diagnostics.length()
        let committed_before: bool = self._committed
        self._active_rules.push(rule_index)
        self._active_positions.push(start)
        self._active_states.push(self._state)
        # 为当前规则建立独立观察区间：不复用外层累计 _examined_end / 粘性 _observed_eof。
        self._observed_start = start
        self._examined_end = start
        self._observed_eof = false
        self._depth = self._depth + 1
        let matched: RuleResult<K, N> = self.run_node(definition.node)
        self._depth = self._depth - 1
        self._active_rules.pop()
        self._active_positions.pop()
        self._active_states.pop()
        let rule_min_slot: usize = self._observed_start
        let rule_max_slot: usize = self._examined_end
        let rule_observed_eof: bool = self._observed_eof
        # 合并回外层时先还原外层基线，再对规则实际观察区间取并集，双向不丢事实。
        self._observed_start = outer_observed_start
        self._examined_end = outer_examined_end
        self._observed_eof = outer_observed_eof
        self.credit_observation(rule_min_slot, rule_max_slot, rule_observed_eof)
        if !matched.matched {
            self.restore(checkpoint)
            self._observed_start = outer_observed_start
            self._examined_end = outer_examined_end
            self._observed_eof = outer_observed_eof
            self.credit_observation(rule_min_slot, rule_max_slot, rule_observed_eof)
            if self._diagnostics.length() == diagnostics_before {
                self.record_diagnostic("PARSE_UNEXPECTED", "Rule did not match: " ++ definition.name)
            }
            return matched
        }
        if self._rule_cache.is_some() && !committed_before && !self._committed && self._diagnostics.length() == diagnostics_before && matched.node.is_some() {
            let entry: ParserCachedRule<K, N> = ParserCachedRule {
                rule: rule,
                start: start,
                consumed: self._position - start,
                examined_start: rule_min_slot,
                examined_end: rule_max_slot,
                observed_eof: rule_observed_eof,
                revision_generation: self._generation,
                context_fingerprint: self._fingerprint,
                entry_state: rule_entry_state,
                subtree: matched.node.unwrap()
            }
            self._cache_adapter.store(self._rule_cache.unwrap(), entry)
        }
        return matched
    }

    micro run_node(mut self, index: i32) -> RuleResult<K, N> {
        match self.check_budget() {
            case Some(early):
                return early
            case None:
                ()
        }
        self._steps = self._steps + 1
        if index < 0 || index as usize >= self._grammar.nodes.length() {
            self.record_diagnostic("PARSE_INVALID_NODE", "组合子节点索引越界")
            return self.failure(Mismatch, "invalid node index", [])
        }
        let node: ParserNode = self._grammar.nodes⁅index as usize⁆
        match node {
            case Literal { text }:
                match self.current() {
                    case None:
                        return self.missing_input([text])
                    case Some(token):
                        if self._view.is_end(token) || self._view.spelling(token) != text {
                            return self.failure(Mismatch, "literal mismatch", [text])
                        }
                        self.consume_matched(token)
                        return self.success(self._position - 1, None)
                }
            case Keyword { text }:
                match self.current() {
                    case None:
                        return self.missing_input([text])
                    case Some(token):
                        if !self._view.is_keyword(token) || self._view.spelling(token) != text {
                            return self.failure(Mismatch, "keyword mismatch", [text])
                        }
                        self.consume_matched(token)
                        return self.success(self._position - 1, None)
                }
            case Symbol { text }:
                match self.current() {
                    case None:
                        return self.missing_input([text])
                    case Some(token):
                        if !self._view.is_symbol(token) || self._view.spelling(token) != text {
                            return self.failure(Mismatch, "symbol mismatch", [text])
                        }
                        self.consume_matched(token)
                        return self.success(self._position - 1, None)
                }
            case TokenKind { kind }:
                match self.current() {
                    case None:
                        return self.missing_input([])
                    case Some(token):
                        if self._classify(token) != kind || self._view.is_end(token) {
                            return self.failure(Mismatch, "token kind mismatch", [])
                        }
                        self.consume_matched(token)
                        return self.success(self._position - 1, None)
                }
            case EndOfFile:
                match self.current() {
                    case None:
                        if !self._view.input_complete {
                            return self.failure(NeedMoreInput, "more input required", [])
                        }
                        return self.success(self._position, None)
                    case Some(token):
                        if self._view.is_end(token) {
                            return self.success(self._position, None)
                        }
                        return self.failure(Mismatch, "expected end of input", [])
                }
            case Sequence { items }:
                let cp: RuleCheckpoint<K, N> = self.checkpoint()
                let saved_pos: usize = self._position
                let mut item: usize = 0
                while item < items.length() {
                    let child: RuleResult<K, N> = self.run_node(items⁅item⁆)
                    if !child.matched {
                        self.restore(cp)
                        return child
                    }
                    item = item + 1
                }
                return self.success(saved_pos, None)
            case Choice { alternatives }:
                let mut item: usize = 0
                while item < alternatives.length() {
                    let cp: RuleCheckpoint<K, N> = self.checkpoint()
                    let saved_committed: bool = self._committed
                    self._committed = false
                    let child: RuleResult<K, N> = self.run_node(alternatives⁅item⁆)
                    if child.matched {
                        self._committed = saved_committed
                        return child
                    }
                    let failed_committed: bool = self._committed
                    self.restore(cp)
                    self._committed = saved_committed
                    match child.failure {
                        case Some(failure):
                            match failure.kind {
                                case Committed:
                                    self._committed = true
                                    return child
                                case NeedMoreInput:
                                    return child
                                case Cancelled:
                                    return child
                                case BudgetExhausted:
                                    return child
                                case Mismatch:
                                    ()
                            }
                        case None:
                            ()
                    }
                    if failed_committed {
                        self._committed = true
                        return child
                    }
                    item = item + 1
                }
                return self.failure(Mismatch, "no alternative matched", [])
            case Optional { inner }:
                let cp: RuleCheckpoint<K, N> = self.checkpoint()
                let saved_committed: bool = self._committed
                self._committed = false
                let child: RuleResult<K, N> = self.run_node(inner)
                if child.matched {
                    self._committed = saved_committed
                    return child
                }
                self.restore(cp)
                self._committed = saved_committed
                if !self.plain_mismatch(child) {
                    return self.propagate_failure(child)
                }
                return self.success(self._position, None)
            case Many { inner }:
                let mut running: bool = true
                while running {
                    let cp: RuleCheckpoint<K, N> = self.checkpoint()
                    let saved_pos: usize = self._position
                    let child: RuleResult<K, N> = self.run_node(inner)
                    if !child.matched {
                        self.restore(cp)
                        if !self.plain_mismatch(child) {
                            return self.propagate_failure(child)
                        }
                        running = false
                    }
                    else if self._position == saved_pos {
                        self.restore(cp)
                        self.record_diagnostic("PARSE_REPETITION", "重复规则未消费输入，已阻止无限循环")
                        running = false
                    }
                }
                return self.success(self._position, None)
            case Some { inner }:
                let cp_first: RuleCheckpoint<K, N> = self.checkpoint()
                let saved_pos_first: usize = self._position
                let first: RuleResult<K, N> = self.run_node(inner)
                if !first.matched {
                    self.restore(cp_first)
                    if !self.plain_mismatch(first) {
                        return self.propagate_failure(first)
                    }
                    return first
                }
                let mut running: bool = true
                while running {
                    let cp: RuleCheckpoint<K, N> = self.checkpoint()
                    let saved_pos: usize = self._position
                    let child: RuleResult<K, N> = self.run_node(inner)
                    if !child.matched {
                        self.restore(cp)
                        if !self.plain_mismatch(child) {
                            return self.propagate_failure(child)
                        }
                        running = false
                    }
                    else if self._position == saved_pos {
                        self.restore(cp)
                        self.record_diagnostic("PARSE_REPETITION", "重复规则未消费输入，已阻止无限循环")
                        running = false
                    }
                }
                return self.success(saved_pos_first, first.node)
            case SeparatedBy { inner, separator, allow_trailing }:
                let cp_all: RuleCheckpoint<K, N> = self.checkpoint()
                let saved_pos_all: usize = self._position
                let first: RuleResult<K, N> = self.run_node(inner)
                if !first.matched {
                    self.restore(cp_all)
                    if !self.plain_mismatch(first) {
                        return self.propagate_failure(first)
                    }
                    return first
                }
                let mut running: bool = true
                while running {
                    let cp: RuleCheckpoint<K, N> = self.checkpoint()
                    let saved_pos: usize = self._position
                    let sep: RuleResult<K, N> = self.run_node(separator)
                    if !sep.matched {
                        self.restore(cp)
                        if !self.plain_mismatch(sep) {
                            return self.propagate_failure(sep)
                        }
                        running = false
                    }
                    else {
                        let next: RuleResult<K, N> = self.run_node(inner)
                        if next.matched {
                            if self._position == saved_pos {
                                running = false
                            }
                        }
                        else if !self.plain_mismatch(next) {
                            self.restore(cp)
                            return self.propagate_failure(next)
                        }
                        else if allow_trailing {
                            running = false
                        }
                        else {
                            self.restore(cp)
                            running = false
                        }
                    }
                }
                return self.success(saved_pos_all, None)
            case DelimitedBy { inner, open, close }:
                let cp: RuleCheckpoint<K, N> = self.checkpoint()
                let saved_pos: usize = self._position
                let open_result: RuleResult<K, N> = self.run_node(open)
                if !open_result.matched {
                    self.restore(cp)
                    return open_result
                }
                let inner_result: RuleResult<K, N> = self.run_node(inner)
                if !inner_result.matched {
                    self.restore(cp)
                    return inner_result
                }
                let close_result: RuleResult<K, N> = self.run_node(close)
                if !close_result.matched {
                    self.restore(cp)
                    return close_result
                }
                return self.success(saved_pos, None)
            case Lookahead { inner }:
                let cp: RuleCheckpoint<K, N> = self.checkpoint()
                let saved_committed: bool = self._committed
                self._committed = false
                let child: RuleResult<K, N> = self.run_node(inner)
                self.restore(cp)
                self._committed = saved_committed
                if child.matched {
                    return self.success(self._position, None)
                }
                return self.propagate_failure(child)
            case NotFollowedBy { inner }:
                let cp: RuleCheckpoint<K, N> = self.checkpoint()
                let saved_committed: bool = self._committed
                self._committed = false
                let child: RuleResult<K, N> = self.run_node(inner)
                self.restore(cp)
                self._committed = saved_committed
                if child.matched {
                    return self.failure(Mismatch, "not followed by", [])
                }
                if !self.plain_mismatch(child) {
                    return self.propagate_failure(child)
                }
                return self.success(self._position, None)
            case Named { kind, inner }:
                let cp: RuleCheckpoint<K, N> = self.checkpoint()
                let saved_pos: usize = self._position
                self._builder.begin_node(self._bind_kind(kind))
                let child: RuleResult<K, N> = self.run_node(inner)
                if !child.matched {
                    self.restore(cp)
                    return child
                }
                let node: SyntaxNode<K, N> = self._builder.finish_node()
                return self.success(saved_pos, Some(node))
            case Commit { inner }:
                let cp: RuleCheckpoint<K, N> = self.checkpoint()
                let saved_pos: usize = self._position
                let child: RuleResult<K, N> = self.run_node(inner)
                if !child.matched {
                    self.restore(cp)
                    return child
                }
                self._committed = true
                return self.success(saved_pos, child.node)
            case Attempt { inner }:
                let cp: RuleCheckpoint<K, N> = self.checkpoint()
                let saved_committed: bool = self._committed
                self._committed = false
                let child: RuleResult<K, N> = self.run_node(inner)
                if child.matched {
                    self._committed = saved_committed
                    return child
                }
                self.restore(cp)
                self._committed = saved_committed
                return child
            case Expected { inner, message }:
                let cp: RuleCheckpoint<K, N> = self.checkpoint()
                let child: RuleResult<K, N> = self.run_node(inner)
                if child.matched {
                    return child
                }
                self.restore(cp)
                self.record_diagnostic("PARSE_EXPECTED", message)
                return child
            case Reference { rule }:
                return self.run_reference(rule)
        }
    }
}

structure ParseRunResult<K, N> {
    ok: bool
    tree: Option<SyntaxTree<K, N>>
    next: usize
    examined_start: usize
    examined_end: usize
    observed_eof: bool
    diagnostics: [ParseDiagnostic]
    failure: Option<ParseFailure>
}

private micro run_parser_with<Token, K, N, Cache>(
    grammar: Grammar,
    view: ParserTokenView<Token, K>,
    classify: micro(Token) -> usize,
    bind_kind: micro(ParserSyntaxKind) -> N,
    rule: ParserRuleIdentity,
    settings: DataSettings,
    generation: usize,
    fingerprint: usize,
    rule_cache: Option<Cache>,
    start: usize
) -> ParseRunResult<K, N>
    where Cache: ParserCache<K, N>
{
    let mut runtime: RuleRuntime<Token, K, N, Cache> = RuleRuntime::new(grammar, view, classify, bind_kind, settings, generation, fingerprint, rule_cache, start)
    let matched: RuleResult<K, N> = runtime.run_reference(rule)
    let tree: Option<SyntaxTree<K, N>> = runtime.tree()
    return ParseRunResult {
        ok: matched.matched,
        tree: tree,
        next: runtime.position(),
        examined_start: runtime.examined_start(),
        examined_end: runtime.examined_end(),
        observed_eof: runtime.observed_eof(),
        diagnostics: runtime.diagnostics(),
        failure: matched.failure
    }
}

micro run_parser_from<Token, K>(
    grammar: Grammar,
    view: ParserTokenView<Token, K>,
    classify: micro(Token) -> usize,
    rule: ParserRuleIdentity,
    settings: DataSettings,
    generation: usize,
    fingerprint: usize,
    start: usize
) -> ParseRunResult<K, ParserSyntaxKind> {
    let cache: Option<DisabledParserCache<K, ParserSyntaxKind>> = None
    let mut runtime: RuleRuntime<Token, K, ParserSyntaxKind, DisabledParserCache<K, ParserSyntaxKind>> = RuleRuntime::new_without_cache(grammar, view, classify, parser_syntax_kind_identity, settings, generation, fingerprint, start)
    let matched: RuleResult<K, ParserSyntaxKind> = runtime.run_reference(rule)
    let tree: Option<SyntaxTree<K, ParserSyntaxKind>> = runtime.tree()
    return ParseRunResult {
        ok: matched.matched,
        tree: tree,
        next: runtime.position(),
        examined_start: runtime.examined_start(),
        examined_end: runtime.examined_end(),
        observed_eof: runtime.observed_eof(),
        diagnostics: runtime.diagnostics(),
        failure: matched.failure
    }
}

micro run_parser_incremental_from<Token, K, Cache>(
    grammar: Grammar,
    view: ParserTokenView<Token, K>,
    classify: micro(Token) -> usize,
    rule: ParserRuleIdentity,
    rule_cache: Cache,
    settings: DataSettings,
    generation: usize,
    fingerprint: usize,
    start: usize
) -> ParseRunResult<K, ParserSyntaxKind>
    where Cache: ParserCache<K, ParserSyntaxKind>
{
    let cache: Option<Cache> = Some(rule_cache)
    return run_parser_with::<Token, K, ParserSyntaxKind, Cache>(grammar, view, classify, parser_syntax_kind_identity, rule, settings, generation, fingerprint, cache, start)
}
