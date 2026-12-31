namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.types::{Option};
using std.data.text.{
    TokenStream, SyntaxBuilder, SyntaxBuilderCheckpoint, SyntaxTree, TextSource, new_syntax_tree_for
};

# Valkyrie 递归下降解析器（只产事件与无损 CST）。
# Parser 不持有、不构造任何 AST 池；声明/表达式/语句/类型/模式的边界全部经
# SyntaxBuilder 事件落成 CST 节点，类型化 AST 由独立 Builder 从 CST 提取。
# 顶层文档解析保存检查点，失败声明回滚为污染区间并在下一个顶层声明边界继续。

structure ValkyrieParserCheckpoint {
    cursor: usize
    namespace_text: utf8
    root_namespace: utf8
    primary_namespace: bool
    namespace_stack: [utf8]
    namespace_depth: i32
    builder_cp: Option<SyntaxBuilderCheckpoint<ValkyrieTokenKind, ValkyrieSyntaxKind>>
    emitted_rich: i32
}

micro valkyrie_push<T>(items: [T], value: T) -> [T] {
    return items ++ [value]
}

micro valkyrie_is_top_level_boundary_word(word: utf8) -> bool {
    return word == "namespace" || word == "using"
        || word == "micro" || word == "mezzo" || word == "macro"
        || word == "structure" || word == "class"
        || word == "unite" || word == "union"
        || word == "enums" || word == "eidos" || word == "flags"
        || word == "type" || word == "imply" || word == "trait"
        || word == "let" || word == "attribute"
        || word == "private" || word == "public" || word == "internal"
}

micro valkyrie_drop_last_text(items: [utf8]) -> [utf8] {
    if items.length() == 0 {
        return []
    }
    let mut result: ArrayList<utf8> = ArrayList::new(items.length())
    let mut index: usize = 0
    while index + 1 < items.length() {
        result.push(items⁅index⁆)
        index = index + 1
    }
    return result.to_array()
}

class ValkyrieParser {
    _path: utf8
    _source: utf8
    # 源文本码点长度只计算一次；EOF 前瞻不再重复整源计数。
    _source_length: usize
    # 行首码点索引：首次位置查询时建立，后续按二分定位。
    _line_starts: [usize]
    _line_starts_ready: bool
    _stream: TokenStream<ValkyrieTokenKind>
    _rich_tokens: [ValkyrieToken]
    _cursor: usize
    _failed: bool
    _diagnostic: ValkyrieDiagnostic
    _namespace: utf8
    _root_namespace: utf8
    _primary_namespace: bool
    _namespace_stack: [utf8]
    _namespace_depth: i32
    _diagnostics: ArrayList<ValkyrieDiagnostic>
    _builder: SyntaxBuilder<ValkyrieTokenKind, ValkyrieSyntaxKind>
    _emitted_rich: i32
    _snapshot: Option<TextSource>
}

imply ValkyrieParser {
    micro new(path: utf8, source: utf8, lexed: ValkyrieLexResult) -> Self {
        return ValkyrieParser {
            _path: path,
            _source: source,
            _source_length: source.length(),
            _line_starts: [],
            _line_starts_ready: false,
            _stream: lexed.stream,
            _rich_tokens: lexed.tokens,
            _cursor: 0,
            _failed: false,
            _diagnostic: empty_valkyrie_diagnostic(),
            _namespace: "",
            _root_namespace: "",
            _primary_namespace: false,
            _namespace_stack: [],
            _namespace_depth: 0,
            _diagnostics: ArrayList::new(0),
            _builder: SyntaxBuilder::new(),
            _emitted_rich: -1,
            _snapshot: None
        }
    }

    micro new_with_source(path: utf8, source: TextSource, lexed: ValkyrieLexResult) -> Self {
        let mut parser: ValkyrieParser = ValkyrieParser::new(path, source.text, lexed)
        parser._snapshot = Some(source)
        return parser
    }

    micro failed(self) -> bool {
        return self._failed
    }

    micro diagnostic(self) -> ValkyrieDiagnostic {
        if self._diagnostics.length() > 0 {
            return self._diagnostics⁅0⁆
        }
        return self._diagnostic
    }

    micro diagnostics(self) -> [ValkyrieDiagnostic] {
        return self._diagnostics.to_array()
    }

    micro significant_length(self) -> usize {
        return self._stream.significant_slots.length()
    }

    # 语法位置按有效通道索引，底层仍由 TokenStream 的 significant_slots 定位；
    # trivia 槽位继续完整保留在流与 rich token 表中。
    micro syntax_token(self, index: usize) -> ValkyrieToken {
        if index >= self._stream.significant_slots.length() {
            return eof_valkyrie_token(self._source, self._source_length, self._source.byte_length(), 1, 1)
        }
        let slot: usize = self._stream.significant_slots⁅index⁆
        if slot >= self._rich_tokens.length() {
            return eof_valkyrie_token(self._source, self._source_length, self._source.byte_length(), 1, 1)
        }
        return self._rich_tokens⁅slot⁆
    }

    micro significant_tokens(self) -> [ValkyrieToken] {
        let mut tokens: ArrayList<ValkyrieToken> = ArrayList::new(self._stream.significant_slots.length())
        let mut index: usize = 0
        while index < self._stream.significant_slots.length() {
            let slot: usize = self._stream.significant_slots⁅index⁆
            if slot < self._rich_tokens.length() {
                tokens.push(self._rich_tokens⁅slot⁆)
            }
            index = index + 1
        }
        return tokens.to_array()
    }

    micro token_stream(self) -> TokenStream<ValkyrieTokenKind> {
        return self._stream
    }

    micro rich_token_count(self) -> usize {
        return self._rich_tokens.length()
    }

    micro trivia_tokens(self) -> [ValkyrieToken] {
        let mut tokens: ArrayList<ValkyrieToken> = ArrayList::new(self._stream.trivia_slots.length())
        let mut index: usize = 0
        while index < self._stream.trivia_slots.length() {
            let slot: usize = self._stream.trivia_slots⁅index⁆
            if slot < self._rich_tokens.length() {
                tokens.push(self._rich_tokens⁅slot⁆)
            }
            index = index + 1
        }
        return tokens.to_array()
    }

    micro current(self) -> ValkyrieToken {
        return self.syntax_token(self._cursor)
    }

    micro peek_at(self, offset: usize) -> ValkyrieToken {
        return self.syntax_token(self._cursor + offset)
    }

    # 源位置查询：复用行首索引，避免每次位置计算都重扫整源前缀。
    micro position_at(mut self, offset: usize) -> TextPosition {
        if !self._line_starts_ready {
            self._line_starts = valkyrie_line_starts(self._source)
            self._line_starts_ready = true
        }
        let clamped: usize = if offset > self._source_length { self._source_length } else { offset }
        return valkyrie_position_from_line_starts(self._line_starts, clamped)
    }

    micro at_end(self) -> bool {
        return valkyrie_token_is_eof(self.current())
    }

    micro advance(mut self) -> unit {
        if self._cursor < self.significant_length() {
            let consumed: ValkyrieToken = self.current()
            let slot: usize = self.rich_slot(self._cursor)
            self._cursor = self._cursor + 1
            self.emit_consumed(consumed, slot)
        }
    }

    # ── 事件构树辅助 ────────────────────────────────────────────

    micro rich_slot(self, index: usize) -> usize {
        if index >= self._stream.significant_slots.length() {
            return self._rich_tokens.length()
        }
        return self._stream.significant_slots⁅index⁆
    }

    # 消费一个有效 token：先把其前尚未落树的 trivia 叶补齐，再挂当前叶。
    micro emit_consumed(mut self, token: ValkyrieToken, slot: usize) -> unit {
        let mut r: usize = if self._emitted_rich < 0 { 0 as usize } else { self._emitted_rich as usize + 1 }
        while r < slot {
            let intervening: ValkyrieToken = self._rich_tokens⁅r⁆
            self._builder.token_leaf(intervening.kind, intervening.byte_stop - intervening.byte_start)
            r = r + 1
        }
        self._builder.token_leaf(token.kind, token.byte_stop - token.byte_start)
        self._emitted_rich = slot as i32
    }

    # 解析结束后补齐尾部 trivia 与 EOF 叶，保证 File 节点覆盖整源。
    micro flush_trailing_tokens(mut self) -> unit {
        let mut r: usize = if self._emitted_rich < 0 { 0 as usize } else { self._emitted_rich as usize + 1 }
        while r < self._rich_tokens.length() {
            let trailing: ValkyrieToken = self._rich_tokens⁅r⁆
            self._builder.token_leaf(trailing.kind, trailing.byte_stop - trailing.byte_start)
            r = r + 1
        }
        self._emitted_rich = self._rich_tokens.length() as i32 - 1
    }

    # 把当前游标前尚未落树的前导 trivia 归属父帧，避免被新节点的 begin_node 吞入。
    micro flush_leading_trivia(mut self) -> unit {
        if self._cursor >= self.significant_length() {
            return
        }
        let slot: usize = self.rich_slot(self._cursor)
        let mut r: usize = if self._emitted_rich < 0 { 0 as usize } else { self._emitted_rich as usize + 1 }
        while r < slot {
            let intervening: ValkyrieToken = self._rich_tokens⁅r⁆
            self._builder.token_leaf(intervening.kind, intervening.byte_stop - intervening.byte_start)
            r = r + 1
        }
        self._emitted_rich = slot as i32 - 1
    }

    micro open_node(mut self, kind: ValkyrieSyntaxKind) -> unit {
        match kind {
            case File:
                self._builder.begin_node(kind)
            else:
                self.flush_leading_trivia()
                self._builder.begin_node(kind)
        }
    }

    # 把当前父帧的最后一个已挂节点收进新容器帧（调用 / 二元）；父帧无子项时回退为普通开帧。
    micro wrap_node(mut self, kind: ValkyrieSyntaxKind) -> unit {
        if !self._builder.begin_node_from_last(kind) {
            self.open_node(kind)
        }
    }

    micro close_node(mut self) -> unit {
        self._builder.finish_node()
    }

    micro missing_leaf(mut self, reason: utf8) -> unit {
        self._builder.missing_leaf(reason)
    }

    micro builder_tree(mut self) -> Option<SyntaxTree<ValkyrieTokenKind, ValkyrieSyntaxKind>> {
        match self._builder.build() {
            case Some(tree):
                match self._snapshot {
                    case Some(source):
                        return Some(new_syntax_tree_for::<ValkyrieTokenKind, ValkyrieSyntaxKind>(tree.root, source))
                    case None:
                        return None
                }
            case None:
                return None
        }
    }

    micro previous_stop(self) -> usize {
        if self._cursor == 0 || self.significant_length() == 0 {
            return 0
        }
        return self.syntax_token(self._cursor - 1).span.stop
    }

    micro previous_line(self) -> usize {
        if self._cursor == 0 || self.significant_length() == 0 {
            return 1
        }
        return self.syntax_token(self._cursor - 1).line
    }

    micro fail_with_arguments(mut self, token: ValkyrieToken, code: utf8, arguments: [DiagnosticArgument]) -> unit {
        if self._failed {
            return
        }
        self._failed = true
        self._diagnostic = new_valkyrie_diagnostic_with_arguments(
            self._path, code, arguments, token.span.start, token.span.stop, token.line, token.column)
    }

    micro is_symbol(self, text: utf8) -> bool {
        let tok: ValkyrieToken = self.current()
        return valkyrie_token_is_symbol(tok) && valkyrie_token_has_spelling(tok, text)
    }

    # 命名空间路径与选择导入共用同一分隔符规则：`.` 与 `::` 等价。
    micro is_path_separator(self) -> bool {
        return self.is_symbol(".") || self.is_symbol("::")
    }

    micro is_word(self, text: utf8) -> bool {
        let tok: ValkyrieToken = self.current()
        return valkyrie_token_is_identifier(tok) && valkyrie_token_has_spelling(tok, text)
    }

    micro peek_is_block_or_if(self) -> bool {
        let next: ValkyrieToken = self.peek_at(1)
        if valkyrie_token_is_symbol(next) && valkyrie_token_has_spelling(next, "\{") {
            return true
        }
        return valkyrie_token_is_identifier(next) && valkyrie_token_has_spelling(next, "if")
    }

    micro is_symbol_at(self, offset: usize, text: utf8) -> bool {
        let tok: ValkyrieToken = self.peek_at(offset)
        return valkyrie_token_is_symbol(tok) && valkyrie_token_has_spelling(tok, text)
    }

    micro consume_symbol(mut self, text: utf8) -> bool {
        if self.is_symbol(text) {
            self.advance()
            return true
        }
        return false
    }

    micro expect_symbol(mut self, text: utf8, code: utf8) -> bool {
        if self.consume_symbol(text) {
            return true
        }
        self.fail_with_arguments(self.current(), code, [])
        self._builder.missing_leaf(code)
        return false
    }

    # ── 顶层 ────────────────────────────────────────────────────

    micro parser_checkpoint(self) -> ValkyrieParserCheckpoint {
        return ValkyrieParserCheckpoint {
            cursor: self._cursor,
            namespace_text: self._namespace,
            root_namespace: self._root_namespace,
            primary_namespace: self._primary_namespace,
            namespace_stack: self._namespace_stack,
            namespace_depth: self._namespace_depth,
            builder_cp: Some(self._builder.checkpoint()),
            emitted_rich: self._emitted_rich
        }
    }

    micro restore_checkpoint(mut self, checkpoint: ValkyrieParserCheckpoint) -> unit {
        self._cursor = checkpoint.cursor
        self._namespace = checkpoint.namespace_text
        self._root_namespace = checkpoint.root_namespace
        self._primary_namespace = checkpoint.primary_namespace
        self._namespace_stack = checkpoint.namespace_stack
        self._namespace_depth = checkpoint.namespace_depth
        if checkpoint.builder_cp.is_some() {
            self._builder.rollback(checkpoint.builder_cp.unwrap())
        }
        self._emitted_rich = checkpoint.emitted_rich
        self._failed = false
        self._diagnostic = empty_valkyrie_diagnostic()
    }

    # 失败声明之后寻找下一个顶层声明边界：保持 namespace 深度，跳过括号平衡内的
    # 内部关键字，遇到同层的 `}` 交还模块循环处理（闭合 namespace 或报告多余括号）。
    micro find_recovery_boundary(self, start_index: usize) -> usize {
        let length: usize = self.significant_length()
        if start_index >= length {
            return length
        }
        let baseline: i32 = self._namespace_depth
        let mut depth: i32 = baseline
        let mut index: usize = start_index + 1
        while index < length {
            let tok: ValkyrieToken = self.syntax_token(index)
            if valkyrie_token_is_eof(tok) {
                return index
            }
            let text: utf8 = valkyrie_token_text(tok)
            if depth == baseline {
                if text == "\}" {
                    return index
                }
                let prev_tok: ValkyrieToken = self.syntax_token(index - 1)
                let prev_text: utf8 = valkyrie_token_text(prev_tok)
                let at_line_boundary: bool = tok.line > prev_tok.line || prev_text == ";" || prev_text == "\}"
                if at_line_boundary && (valkyrie_token_is_identifier(tok) && valkyrie_is_top_level_boundary_word(text) || text == "[") {
                    return index
                }
            }
            if text == "\{" {
                depth = depth + 1
            }
            else if text == "\}" && depth > baseline {
                depth = depth - 1
            }
            index = index + 1
        }
        return length
    }

    micro recover_top_level(mut self, checkpoint: ValkyrieParserCheckpoint) -> unit {
        let diagnostic: ValkyrieDiagnostic = self._diagnostic
        let start_index: usize = checkpoint.cursor
        self.restore_checkpoint(checkpoint)
        let end_index: usize = self.find_recovery_boundary(start_index)
        let mut final_end: usize = end_index
        if final_end <= start_index && start_index < self.significant_length() {
            final_end = start_index + 1
        }
        # 失败声明的事件已随 checkpoint 回滚；被跳过的真实材料包进 Poison 外壳，
        # 外壳内叶保持原始范围与拼写，缺失项不再另造区间回填。
        self._builder.begin_poison(diagnostic.code)
        let mut sig: usize = start_index
        while sig < final_end {
            let skipped: ValkyrieToken = self.syntax_token(sig)
            let slot: usize = self.rich_slot(sig)
            self.emit_consumed(skipped, slot)
            sig = sig + 1
        }
        self._builder.finish_node()
        self._cursor = final_end
        self._diagnostics.push(diagnostic)
    }

    micro parse_macro_insertion_point(mut self) -> unit {
        let open_tok: ValkyrieToken = self.current()
        self.open_node(MacroInsertionPoint)
        self.advance()
        let mut closed: bool = false
        while !self.at_end() {
            if self.is_symbol("%>") {
                self.advance()
                closed = true
                break
            }
            self.advance()
        }
        if !closed {
            self.fail_with_arguments(open_tok, "valkyrie.parse.macro_insertion", [])
            return
        }
        self._builder.finish_node()
    }

    micro parse_top_level_step(mut self, at_header: bool) -> unit {
        if self.is_symbol("<%") {
            self.parse_macro_insertion_point()
            return
        }
        let attrs: i32 = self.parse_attributes()
        if self._failed {
            return
        }

        while !self._failed && (self.is_word("private") || self.is_word("public") || self.is_word("internal")) {
            self.advance()
        }

        if self.at_end() {
            if attrs > 0 {
                self.fail_with_arguments(self.current(), "valkyrie.parse.attribute_missing_decl", [])
            }
            return
        }

        let tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(tok) {
            self.fail_with_arguments(tok, "valkyrie.parse.decl_keyword", [])
            return
        }

        let word: utf8 = valkyrie_token_text(tok)
        if word == "namespace" {
            self.parse_namespace_declaration()
            if attrs > 0 && !self._failed {
                if !at_header || self._namespace_depth != 0 {
                    self.fail_with_arguments(tok, "valkyrie.parse.unsupported_decl", [
                        DiagnosticArgument { name: "word", value: word }
                    ])
                    return
                }
            }
            return
        }
        if word == "using" {
            self.parse_using_declaration()
            return
        }
        if word == "micro" || word == "mezzo" || word == "macro" {
            self.parse_function_declaration(true)
            return
        }
        if word == "structure" {
            self.parse_structure_declaration(false)
            return
        }
        if word == "class" {
            self.parse_structure_declaration(true)
            return
        }
        if word == "unite" || word == "union" {
            self.parse_unite_declaration()
            return
        }
        if word == "enums" || word == "eidos" {
            self.parse_enum_declaration()
            return
        }
        if word == "flags" {
            self.parse_flags_declaration()
            return
        }
        if word == "type" {
            self.parse_type_alias_declaration()
            return
        }
        if word == "imply" {
            self.parse_imply_declaration()
            return
        }
        if word == "trait" {
            self.parse_trait_declaration()
            return
        }
        if word == "let" {
            self.parse_constant_declaration()
            return
        }
        if word == "attribute" {
            self.open_node(AttributeDeclaration)
            self.advance()
            let attr_name: ValkyrieToken = self.current()
            if !valkyrie_token_is_identifier(attr_name) {
                self.fail_with_arguments(attr_name, "valkyrie.parse.attribute_decl", [])
                return
            }
            self.advance()
            self.consume_symbol(";")
            self._builder.finish_node()
            return
        }

        self.fail_with_arguments(tok, "valkyrie.parse.unsupported_decl", [
            DiagnosticArgument { name: "word", value: word }
        ])
    }

    micro parse_module(mut self) -> unit {
        self.open_node(File)
        while !self.at_end() {
            if self.is_symbol("\}") {
                if self._namespace_depth > 0 {
                    self.advance()
                    self._namespace_depth = self._namespace_depth - 1
                    if self._namespace_stack.length() > 0 {
                        self._namespace = self._namespace_stack⁅self._namespace_stack.length() - 1⁆
                        self._namespace_stack = valkyrie_drop_last_text(self._namespace_stack)
                    }
                    continue
                }
                let checkpoint: ValkyrieParserCheckpoint = self.parser_checkpoint()
                self.fail_with_arguments(self.current(), "valkyrie.parse.extra_closing_brace", [])
                self.recover_top_level(checkpoint)
                continue
            }

            let checkpoint: ValkyrieParserCheckpoint = self.parser_checkpoint()
            if self.is_symbol("<%") {
                self.parse_macro_insertion_point()
                if self._failed {
                    self.recover_top_level(checkpoint)
                }
                continue
            }
            let at_header: bool = self._cursor == 0
            self.open_node(Declaration)
            self.parse_top_level_step(at_header)
            if self._failed {
                # 失败声明的半成品帧随 checkpoint 回滚，跳过区间由 recover_top_level 包 Poison。
                self.recover_top_level(checkpoint)
                continue
            }
            self._builder.finish_node()
        }

        if self._namespace_depth > 0 {
            let eof_tok: ValkyrieToken = self.current()
            self._failed = false
            self.fail_with_arguments(eof_tok, "valkyrie.parse.namespace_close", [])
            self._builder.missing_leaf("valkyrie.parse.namespace_close")
            self._diagnostics.push(self._diagnostic)
            self._failed = false
        }

        self.flush_trailing_tokens()
        self._builder.finish_node()
    }

    # 属性列表：每条属性落成一个 Attribute 节点（参数为 AttributeArgument 节点）。
    # 返回解析到的属性条数，供调用方做位置约束诊断。
    micro parse_attributes(mut self) -> i32 {
        let mut count: i32 = 0
        while !self._failed && self.is_symbol("[") {
            self.advance()
            let mut running: bool = true
            while running && !self._failed {
                if self.is_symbol("]") {
                    self.advance()
                    running = false
                    continue
                }
                let name_tok: ValkyrieToken = self.current()
                if !valkyrie_token_is_identifier(name_tok) {
                    self.fail_with_arguments(name_tok, "valkyrie.parse.attribute_name", [])
                    return count
                }
                self.open_node(Attribute)
                self.advance()
                if self.consume_symbol("(") {
                    let mut close_found: bool = false
                    while !self._failed && !self.at_end() && !close_found {
                        if self.consume_symbol(")") {
                            close_found = true
                            break
                        }
                        let label_tok: ValkyrieToken = self.current()
                        let labeled: bool = valkyrie_token_is_identifier(label_tok) && (self.is_symbol_at(1, ":") || self.is_symbol_at(1, "="))
                        self.open_node(AttributeArgument)
                        if labeled {
                            self.advance()
                            self.advance()
                        }
                        self.parse_expression(0)
                        if self._failed {
                            return count
                        }
                        self._builder.finish_node()
                        if !self.consume_symbol(",") {
                            if self.is_symbol(")") {
                                self.advance()
                                close_found = true
                            }
                            else {
                                self.fail_with_arguments(self.current(), "valkyrie.parse.attribute_arg_separator", [])
                                return count
                            }
                        }
                    }
                    if !close_found && !self._failed {
                        self.fail_with_arguments(self.current(), "valkyrie.parse.attribute_close_paren", [])
                        return count
                    }
                }
                self._builder.finish_node()
                count = count + 1
                if self.consume_symbol(",") {
                    continue
                }
                if self.consume_symbol("]") {
                    running = false
                    continue
                }
                self.fail_with_arguments(self.current(), "valkyrie.parse.attribute_close_bracket", [])
                return count
            }
        }
        return count
    }

    micro parse_path_text(mut self) -> utf8 {
        let first: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(first) {
            self.fail_with_arguments(first, "valkyrie.parse.path", [])
            return ""
        }
        self.advance()
        let mut text: utf8 = valkyrie_token_text(first)
        while !self._failed && self.is_path_separator() && valkyrie_token_is_identifier(self.peek_at(1)) {
            self.advance()
            let seg: ValkyrieToken = self.current()
            self.advance()
            text = text ++ "." ++ valkyrie_token_text(seg)
        }
        return text
    }

    micro parse_namespace_declaration(mut self) -> unit {
        let kw: ValkyrieToken = self.current()
        self.open_node(NamespaceDeclaration)
        self.advance()
        let primary: bool = self.consume_symbol("!")
        if primary {
            if self._primary_namespace {
                self.fail_with_arguments(kw, "valkyrie.parse.namespace_primary_duplicate", [])
                return
            }
            self._primary_namespace = true
        }
        let path: utf8 = self.parse_path_text()
        if self._failed {
            return
        }
        self.consume_symbol(";")
        if self.consume_symbol("\{") {
            self._namespace_stack = valkyrie_push(self._namespace_stack, self._namespace)
            self._namespace = path
            self._namespace_depth = self._namespace_depth + 1
        }
        else {
            self._namespace = path
        }
        if self._root_namespace.length() == 0 {
            self._root_namespace = path
        }
        self._builder.finish_node()
    }

    micro parse_using_bindings(mut self) -> unit {
        let mut running: bool = true
        while running && !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                self.advance()
                running = false
                continue
            }
            if self.is_symbol("*") {
                self.advance()
            }
            else {
                let tok: ValkyrieToken = self.current()
                if !valkyrie_token_is_identifier(tok) {
                    self.fail_with_arguments(tok, "valkyrie.parse.using_binding", [])
                    return
                }
                self.advance()
            }
            if !self.consume_symbol(",") {
                if self.is_symbol("\}") {
                    self.advance()
                    running = false
                }
                else {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.using_separator_brace", [])
                    return
                }
            }
        }
    }

    micro parse_using_declaration(mut self) -> unit {
        let kw: ValkyrieToken = self.current()
        self.open_node(UsingDeclaration)
        self.advance()
        self.consume_symbol("!")
        self.parse_path_text()
        if self._failed {
            return
        }
        if self.is_path_separator() && self.is_symbol_at(1, "\{") {
            self.advance()
            self.advance()
            let before: usize = self._cursor
            let mut running: bool = true
            while running && !self._failed && !self.at_end() {
                if self.is_symbol("\}") {
                    self.advance()
                    running = false
                    continue
                }
                if self.is_symbol("*") {
                    self.advance()
                }
                else {
                    let tok: ValkyrieToken = self.current()
                    if !valkyrie_token_is_identifier(tok) {
                        self.fail_with_arguments(tok, "valkyrie.parse.using_binding", [])
                        return
                    }
                    self.advance()
                }
                if !self.consume_symbol(",") {
                    if self.is_symbol("\}") {
                        self.advance()
                        running = false
                    }
                    else {
                        self.fail_with_arguments(self.current(), "valkyrie.parse.using_separator_brace", [])
                        return
                    }
                }
            }
            if before == self._cursor && !self._failed {
                self.fail_with_arguments(self.current(), "valkyrie.parse.using_empty", [])
                return
            }
        }

        if self.is_word("as") {
            self.advance()
            let alias_tok: ValkyrieToken = self.current()
            if !valkyrie_token_is_identifier(alias_tok) {
                self.fail_with_arguments(alias_tok, "valkyrie.parse.using_alias", [])
                return
            }
            self.advance()
        }
        self.consume_symbol(";")
        self._builder.finish_node()
    }

}
