namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.types::{Option};
using std.data.text.{
    TokenStream, SyntaxBuilder, SyntaxBuilderCheckpoint, SyntaxTree, TextSource, new_syntax_tree_for
};

# Valkyrie 递归下降解析器。
# 语法树使用模块级索引数组（表达式/语句/块）；解析失败立即停止并携带位置。
# 顶层文档解析（`parse_valkyrie_document`）保存检查点，失败声明回滚为污染区间并
# 在下一个顶层声明边界继续，产出全部语法诊断；`parse_module` 本身按单声明严格模式工作。

structure ValkyrieParserCheckpoint {
    cursor: usize
    namespace_text: utf8
    root_namespace: utf8
    primary_namespace: bool
    namespace_stack: [utf8]
    namespace_depth: i32
    imports_length: usize
    functions_length: usize
    structures_length: usize
    unites_length: usize
    enums_length: usize
    flags_length: usize
    traits_length: usize
    trait_impls_length: usize
    constants_length: usize
    attributes_length: usize
    expressions_length: usize
    statements_length: usize
    blocks_length: usize
    patterns_length: usize
    match_arms_length: usize
    type_syntaxes_length: usize
    file_attributes: [ValkyrieAttribute]
    lambda_owner_type: utf8
    lambda_type_parameters: [utf8]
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
    _imports: ArrayList<ValkyrieImport>
    _functions: ArrayList<ValkyrieFunction>
    _structures: ArrayList<ValkyrieStructure>
    _unites: ArrayList<ValkyrieUnite>
    _enums: ArrayList<ValkyrieEnum>
    _flags: ArrayList<ValkyrieFlags>
    _traits: ArrayList<ValkyrieTrait>
    _trait_impls: ArrayList<ValkyrieTraitImpl>
    _constants: ArrayList<ValkyrieConstant>
    _attributes: ArrayList<ValkyrieAttribute>
    _expressions: ArrayList<ValkyrieExpression>
    _statements: ArrayList<ValkyrieStatement>
    _blocks: ArrayList<ValkyrieBlock>
    _patterns: ArrayList<ValkyriePattern>
    _match_arms: ArrayList<ValkyrieMatchArm>
    _type_syntaxes: ArrayList<ValkyrieTypeSyntax>
    _lambda_owner_type: utf8
    _lambda_type_parameters: [utf8]
    _diagnostics: ArrayList<ValkyrieDiagnostic>
    _file_attributes: [ValkyrieAttribute]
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
            _imports: ArrayList::new(0),
            _functions: ArrayList::new(0),
            _structures: ArrayList::new(0),
            _unites: ArrayList::new(0),
            _enums: ArrayList::new(0),
            _flags: ArrayList::new(0),
            _traits: ArrayList::new(0),
            _trait_impls: ArrayList::new(0),
            _constants: ArrayList::new(0),
            _attributes: ArrayList::new(0),
            _expressions: ArrayList::new(0),
            _statements: ArrayList::new(0),
            _blocks: ArrayList::new(0),
            _patterns: ArrayList::new(0),
            _match_arms: ArrayList::new(0),
            _type_syntaxes: ArrayList::new(0),
            _lambda_owner_type: "",
            _lambda_type_parameters: [],
            _diagnostics: ArrayList::new(0),
            _file_attributes: [],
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

    micro open_node(mut self, kind: ValkyrieSyntaxKind) -> unit {
        self._builder.begin_node(kind)
    }

    # 把当前父帧的最后一个已挂节点收进新容器帧（调用 / 二元）；父帧无子项时回退为普通开帧。
    micro wrap_node(mut self, kind: ValkyrieSyntaxKind) -> unit {
        if !self._builder.begin_node_from_last(kind) {
            self._builder.begin_node(kind)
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
                return Some(new_syntax_tree_for::<ValkyrieTokenKind, ValkyrieSyntaxKind>(tree.root, self._source))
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
        return valkyrie_token_is_symbol(tok) && valkyrie_token_text(tok) == text
    }

    # 命名空间路径与选择导入共用同一分隔符规则：`.` 与 `::` 等价。
    micro is_path_separator(self) -> bool {
        return self.is_symbol(".") || self.is_symbol("::")
    }

    micro is_word(self, text: utf8) -> bool {
        let tok: ValkyrieToken = self.current()
        return valkyrie_token_is_identifier(tok) && valkyrie_token_text(tok) == text
    }

    micro peek_is_block_or_if(self) -> bool {
        let next: ValkyrieToken = self.peek_at(1)
        if valkyrie_token_is_symbol(next) && valkyrie_token_text(next) == "\{" {
            return true
        }
        return valkyrie_token_is_identifier(next) && valkyrie_token_text(next) == "if"
    }

    micro is_symbol_at(self, offset: usize, text: utf8) -> bool {
        let tok: ValkyrieToken = self.peek_at(offset)
        return valkyrie_token_is_symbol(tok) && valkyrie_token_text(tok) == text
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

    micro push_expression(mut self, kind: ValkyrieExprKind, span: ValkyrieSpan) -> i32 {
        return self.push_expression_form(kind, span, Ordinary)
    }

    micro push_expression_form(mut self, kind: ValkyrieExprKind, span: ValkyrieSpan, form: ValkyrieFunctionForm) -> i32 {
        let id: i32 = self._expressions.length() as i32
        self._expressions.push(ValkyrieExpression { kind: kind, span: span, form: form })
        return id
    }

    micro push_statement(mut self, kind: ValkyrieStmtKind, span: ValkyrieSpan) -> i32 {
        let id: i32 = self._statements.length() as i32
        self._statements.push(ValkyrieStatement { kind: kind, span: span })
        return id
    }

    micro push_block(mut self, block: ValkyrieBlock) -> i32 {
        let id: i32 = self._blocks.length() as i32
        self._blocks.push(block)
        return id
    }

    micro push_pattern(mut self, pattern: ValkyriePattern) -> i32 {
        let id: i32 = self._patterns.length() as i32
        self._patterns.push(pattern)
        return id
    }

    micro expression_span(self, id: i32) -> ValkyrieSpan {
        if id < 0 || id as usize >= self._expressions.length() {
            return empty_span()
        }
        return self._expressions⁅id as usize⁆.span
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
            imports_length: self._imports.length(),
            functions_length: self._functions.length(),
            structures_length: self._structures.length(),
            unites_length: self._unites.length(),
            enums_length: self._enums.length(),
            flags_length: self._flags.length(),
            traits_length: self._traits.length(),
            trait_impls_length: self._trait_impls.length(),
            constants_length: self._constants.length(),
            attributes_length: self._attributes.length(),
            expressions_length: self._expressions.length(),
            statements_length: self._statements.length(),
            blocks_length: self._blocks.length(),
            patterns_length: self._patterns.length(),
            match_arms_length: self._match_arms.length(),
            type_syntaxes_length: self._type_syntaxes.length(),
            file_attributes: self._file_attributes,
            lambda_owner_type: self._lambda_owner_type,
            lambda_type_parameters: self._lambda_type_parameters,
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
        self._imports.truncate(checkpoint.imports_length)
        self._functions.truncate(checkpoint.functions_length)
        self._structures.truncate(checkpoint.structures_length)
        self._unites.truncate(checkpoint.unites_length)
        self._enums.truncate(checkpoint.enums_length)
        self._flags.truncate(checkpoint.flags_length)
        self._traits.truncate(checkpoint.traits_length)
        self._trait_impls.truncate(checkpoint.trait_impls_length)
        self._constants.truncate(checkpoint.constants_length)
        self._attributes.truncate(checkpoint.attributes_length)
        self._expressions.truncate(checkpoint.expressions_length)
        self._statements.truncate(checkpoint.statements_length)
        self._blocks.truncate(checkpoint.blocks_length)
        self._patterns.truncate(checkpoint.patterns_length)
        self._match_arms.truncate(checkpoint.match_arms_length)
        self._type_syntaxes.truncate(checkpoint.type_syntaxes_length)
        self._file_attributes = checkpoint.file_attributes
        self._lambda_owner_type = checkpoint.lambda_owner_type
        self._lambda_type_parameters = checkpoint.lambda_type_parameters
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
        self._builder.begin_node(MacroInsertionPoint)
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
        let attrs: [ValkyrieAttribute] = self.parse_attributes()
        if self._failed {
            return
        }

        let mut is_private: bool = false
        while !self._failed && (self.is_word("private") || self.is_word("public") || self.is_word("internal")) {
            if self.is_word("private") {
                is_private = true
            }
            self.advance()
        }

        if self.at_end() {
            if attrs.length() > 0 {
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
            if attrs.length() > 0 && !self._failed {
                if !at_header || self._namespace_depth != 0 {
                    self.fail_with_arguments(tok, "valkyrie.parse.unsupported_decl", [
                        DiagnosticArgument { name: "word", value: word }
                    ])
                    return
                }
                self._file_attributes = attrs
            }
            return
        }
        if word == "using" {
            self.parse_using_declaration()
            return
        }
        if word == "micro" || word == "mezzo" || word == "macro" {
            self.parse_function_declaration(attrs, is_private, "", true)
            return
        }
        if word == "structure" {
            self.parse_structure_declaration(attrs, false, is_private)
            return
        }
        if word == "class" {
            self.parse_structure_declaration(attrs, true, is_private)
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
            self.parse_type_alias_declaration(is_private)
            return
        }
        if word == "imply" {
            self.parse_imply_declaration()
            return
        }
        if word == "trait" {
            self.parse_trait_declaration(attrs)
            return
        }
        if word == "let" {
            self.parse_constant_declaration()
            return
        }
        if word == "attribute" {
            self.advance()
            let attr_name: ValkyrieToken = self.current()
            if !valkyrie_token_is_identifier(attr_name) {
                self.fail_with_arguments(attr_name, "valkyrie.parse.attribute_decl", [])
                return
            }
            self.advance()
            self.consume_symbol(";")
            return
        }

        self.fail_with_arguments(tok, "valkyrie.parse.unsupported_decl", [
            DiagnosticArgument { name: "word", value: word }
        ])
    }

    micro parse_module(mut self) -> ValkyrieModule {
        self._builder.begin_node(File)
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
            let at_header: bool = self._cursor == 0
            self._builder.begin_node(Declaration)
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

        return ValkyrieModule {
            path: self._path,
            namespace_path: self._root_namespace,
            is_primary_namespace: self._primary_namespace,
            imports: self._imports.to_array(),
            functions: self._functions.to_array(),
            structures: self._structures.to_array(),
            unites: self._unites.to_array(),
            enum_declarations: self._enums.to_array(),
            flag_declarations: self._flags.to_array(),
            traits: self._traits.to_array(),
            trait_impls: self._trait_impls.to_array(),
            constants: self._constants.to_array(),
            file_attributes: self._file_attributes,
            attributes: self._attributes.to_array(),
            expressions: self._expressions.to_array(),
            statements: self._statements.to_array(),
            blocks: self._blocks.to_array(),
            patterns: self._patterns.to_array(),
            match_arms: self._match_arms.to_array(),
            type_syntaxes: self._type_syntaxes.to_array()
        }
    }

    micro parse_attributes(mut self) -> [ValkyrieAttribute] {
        let mut attrs: [ValkyrieAttribute] = []
        while !self._failed && self.is_symbol("[") {
            let open_tok: ValkyrieToken = self.current()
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
                    return attrs
                }
                self.advance()
                let mut args: ArrayList<ValkyrieAttributeArgument> = ArrayList::new(0)
                if self.consume_symbol("(") {
                    let mut close_found: bool = false
                    while !self._failed && !self.at_end() && !close_found {
                        if self.consume_symbol(")") {
                            close_found = true
                            break
                        }
                        let start: usize = self.current().span.start
                        let mut label: utf8 = ""
                        if valkyrie_token_is_identifier(self.current()) && (self.is_symbol_at(1, ":") || self.is_symbol_at(1, "=")) {
                            label = valkyrie_token_text(self.current())
                            self.advance()
                            self.advance()
                        }
                        let expression: i32 = self.parse_expression(0)
                        if self._failed { return attrs }
                        if expression < 0 {
                            self.fail_with_arguments(self.current(), "valkyrie.parse.attribute_arg", [])
                            return attrs
                        }
                        args.push(ValkyrieAttributeArgument {
                            label: label, expression: expression,
                            span: ValkyrieSpan { start: start, stop: self.previous_stop() }
                        })
                        if !self.consume_symbol(",") {
                            if self.is_symbol(")") {
                                self.advance()
                                close_found = true
                            }
                            else {
                                self.fail_with_arguments(self.current(), "valkyrie.parse.attribute_arg_separator", [])
                                return attrs
                            }
                        }
                    }
                    if !close_found && !self._failed {
                        self.fail_with_arguments(self.current(), "valkyrie.parse.attribute_close_paren", [])
                        return attrs
                    }
                }
                let attribute: ValkyrieAttribute = ValkyrieAttribute {
                    name: valkyrie_token_text(name_tok),
                    arguments: args.to_array(),
                    span: ValkyrieSpan { start: name_tok.span.start, stop: self.previous_stop() }
                }
                self._attributes.push(attribute)
                attrs = valkyrie_push(attrs, attribute)
                if self.consume_symbol(",") {
                    continue
                }
                if self.consume_symbol("]") {
                    running = false
                    continue
                }
                self.fail_with_arguments(self.current(), "valkyrie.parse.attribute_close_bracket", [])
                return attrs
            }
            if attrs.length() == 0 && open_tok.span.start == 0 {
                return attrs
            }
        }
        return attrs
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
        self.advance()
        let primary: bool = self.consume_symbol("!")
        let path: utf8 = self.parse_path_text()
        if self._failed {
            return
        }
        let mut bindings: [utf8] = []
        let mut glob: bool = false
        if self.is_path_separator() && self.is_symbol_at(1, "\{") {
            self.advance()
            self.advance()
            let before: usize = self._cursor
            # 绑定内容由专用循环采集
            let mut running: bool = true
            while running && !self._failed && !self.at_end() {
                if self.is_symbol("\}") {
                    self.advance()
                    running = false
                    continue
                }
                if self.is_symbol("*") {
                    glob = true
                    self.advance()
                }
                else {
                    let tok: ValkyrieToken = self.current()
                    if !valkyrie_token_is_identifier(tok) {
                        self.fail_with_arguments(tok, "valkyrie.parse.using_binding", [])
                        return
                    }
                    bindings = valkyrie_push(bindings, valkyrie_token_text(tok))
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

        let mut alias: utf8 = ""
        if self.is_word("as") {
            self.advance()
            let alias_tok: ValkyrieToken = self.current()
            if !valkyrie_token_is_identifier(alias_tok) {
                self.fail_with_arguments(alias_tok, "valkyrie.parse.using_alias", [])
                return
            }
            alias = valkyrie_token_text(alias_tok)
            self.advance()
        }
        self.consume_symbol(";")
        self._imports.push(ValkyrieImport {
            path: path,
            bindings: bindings,
            glob: glob,
            alias: alias,
            is_primary: primary,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

}
