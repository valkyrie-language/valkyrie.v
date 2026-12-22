namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.data.parser::{Grammar, MemoTable, ParseRunResult, ParseToken, run_parser_from};

# Valkyrie 递归下降解析器。
# 语法树使用模块级索引数组（表达式/语句/块）；解析失败立即停止并携带位置，
# 不产生“带错误但看起来成功”的树。

micro val_push<T>(items: [T], value: T) -> [T] {
    return items ++ [value]
}

micro val_has_attribute(attrs: [ValkyrieAttribute], name: utf8) -> bool {
    let mut index: usize = 0
    while index < attrs.length() {
        if attrs⁅index⁆.name == name {
            return true
        }
        index = index + 1
    }
    return false
}

# 允许无函数体的声明属性：宿主合同、C 绑定、x86-64 算子与平台调用绑定。
micro val_attributes_allow_bodyless(attrs: [ValkyrieAttribute]) -> bool {
    if val_has_attribute(attrs, "host_contract") {
        return true
    }
    if val_has_attribute(attrs, "c") {
        return true
    }
    if val_has_attribute(attrs, "x86_64_operator") {
        return true
    }
    if val_has_attribute(attrs, "com") {
        return true
    }
    if val_has_attribute(attrs, "syscall") {
        return true
    }
    if val_has_attribute(attrs, "wasm") {
        return true
    }
    return false
}

micro val_drop_last_text(items: [utf8]) -> [utf8] {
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
    _tokens: [ValToken]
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
    _expressions: ArrayList<ValkyrieExpression>
    _statements: ArrayList<ValkyrieStatement>
    _blocks: ArrayList<ValkyrieBlock>
    _patterns: ArrayList<ValkyriePattern>
    _match_arms: ArrayList<ValkyrieMatchArm>
    _type_syntaxes: ArrayList<ValkyrieTypeSyntax>
    _parse_tokens: [ParseToken]
    _parse_tokens_ready: bool
    _pattern_grammar: Grammar
    _pattern_ready: bool
    _lambda_owner_type: utf8
    _lambda_type_parameters: [utf8]
}

imply ValkyrieParser {
    micro new(path: utf8, source: utf8, tokens: [ValToken]) -> Self {
        return ValkyrieParser {
            _path: path,
            _source: source,
            _source_length: source.length(),
            _line_starts: [],
            _line_starts_ready: false,
            _tokens: tokens,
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
            _expressions: ArrayList::new(0),
            _statements: ArrayList::new(0),
            _blocks: ArrayList::new(0),
            _patterns: ArrayList::new(0),
            _match_arms: ArrayList::new(0),
            _type_syntaxes: ArrayList::new(0),
            _parse_tokens: [],
            _parse_tokens_ready: false,
            _pattern_grammar: empty_valkyrie_pattern_grammar(),
            _pattern_ready: false,
            _lambda_owner_type: "",
            _lambda_type_parameters: []
        }
    }

    micro failed(self) -> bool {
        return self._failed
    }

    micro diagnostic(self) -> ValkyrieDiagnostic {
        return self._diagnostic
    }

    micro current(self) -> ValToken {
        if self._cursor >= self._tokens.length() {
            return eof_val_token(self._source_length, 1, 1)
        }
        return self._tokens⁅self._cursor⁆
    }

    micro peek_at(self, offset: usize) -> ValToken {
        let index: usize = self._cursor + offset
        if index >= self._tokens.length() {
            return eof_val_token(self._source_length, 1, 1)
        }
        return self._tokens⁅index⁆
    }

    # 惰性建立模式解析所需的 ParseToken 视图与组合子语法：
    # 只有真正解析 match 模式的文件才付出该成本。
    micro ensure_pattern_parser(mut self) -> unit {
        if !self._parse_tokens_ready {
            self._parse_tokens = val_parse_tokens(self._tokens)
            self._parse_tokens_ready = true
        }
        if !self._pattern_ready {
            self._pattern_grammar = build_valkyrie_pattern_grammar()
            self._pattern_ready = true
        }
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
        return val_token_is_eof(self.current())
    }

    micro advance(mut self) -> unit {
        if self._cursor < self._tokens.length() {
            self._cursor = self._cursor + 1
        }
    }

    micro previous_stop(self) -> usize {
        if self._cursor == 0 || self._tokens.length() == 0 {
            return 0
        }
        return self._tokens⁅self._cursor - 1⁆.span.stop
    }

    micro previous_line(self) -> usize {
        if self._cursor == 0 || self._tokens.length() == 0 {
            return 1
        }
        return self._tokens⁅self._cursor - 1⁆.line
    }

    micro fail_with_arguments(mut self, token: ValToken, code: utf8, arguments: [DiagnosticArgument]) -> unit {
        if self._failed {
            return
        }
        self._failed = true
        self._diagnostic = new_valkyrie_diagnostic_with_arguments(
            self._path, code, arguments, token.span.start, token.span.stop, token.line, token.column)
    }

    micro is_symbol(self, text: utf8) -> bool {
        let tok: ValToken = self.current()
        return val_token_is_symbol(tok) && tok.text == text
    }

    # 命名空间路径与选择导入共用同一分隔符规则：`.` 与 `::` 等价。
    micro is_path_separator(self) -> bool {
        return self.is_symbol(".") || self.is_symbol("::")
    }

    micro is_word(self, text: utf8) -> bool {
        let tok: ValToken = self.current()
        return val_token_is_identifier(tok) && tok.text == text
    }

    micro peek_is_block_or_if(self) -> bool {
        let next: ValToken = self.peek_at(1)
        if val_token_is_symbol(next) && next.text == "\{" {
            return true
        }
        return val_token_is_identifier(next) && next.text == "if"
    }

    micro is_symbol_at(self, offset: usize, text: utf8) -> bool {
        let tok: ValToken = self.peek_at(offset)
        return val_token_is_symbol(tok) && tok.text == text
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
        return false
    }

    micro push_expression(mut self, kind: ValkyrieExprKind, span: ValkyrieSpan) -> i32 {
        let id: i32 = self._expressions.length() as i32
        self._expressions.push(ValkyrieExpression { kind: kind, span: span })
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

    micro parse_module(mut self) -> ValkyrieModule {
        while !self.at_end() && !self._failed {
            if self.is_symbol("\}") {
                if self._namespace_depth > 0 {
                    self.advance()
                    self._namespace_depth = self._namespace_depth - 1
                    if self._namespace_stack.length() > 0 {
                        self._namespace = self._namespace_stack⁅self._namespace_stack.length() - 1⁆
                        self._namespace_stack = val_drop_last_text(self._namespace_stack)
                    }
                    continue
                }
                self.fail_with_arguments(self.current(), "valkyrie.parse.extra_closing_brace", [])
                break
            }

            let attrs: [ValkyrieAttribute] = self.parse_attributes()
            if self._failed {
                break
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
                break
            }

            let tok: ValToken = self.current()
            if !val_token_is_identifier(tok) {
                self.fail_with_arguments(tok, "valkyrie.parse.decl_keyword", [])
                break
            }

            let word: utf8 = tok.text
            if word == "namespace" {
                self.parse_namespace_declaration()
                continue
            }
            if word == "using" {
                self.parse_using_declaration()
                continue
            }
            if word == "micro" || word == "mezzo" || word == "macro" {
                self.parse_function_declaration(attrs, is_private, "", val_attributes_allow_bodyless(attrs))
                continue
            }
            if word == "structure" {
                self.parse_structure_declaration(attrs, false)
                continue
            }
            if word == "class" {
                self.parse_structure_declaration(attrs, true)
                continue
            }
            if word == "unite" || word == "union" {
                self.parse_unite_declaration()
                continue
            }
            if word == "enums" || word == "eidos" {
                self.parse_enum_declaration()
                continue
            }
            if word == "flags" {
                self.parse_flags_declaration()
                continue
            }
            if word == "type" {
                self.parse_type_alias_declaration()
                continue
            }
            if word == "imply" {
                self.parse_imply_declaration()
                continue
            }
            if word == "trait" {
                self.parse_trait_declaration(attrs)
                continue
            }
            if word == "let" {
                self.parse_constant_declaration()
                continue
            }
            if word == "attribute" {
                self.advance()
                let attr_name: ValToken = self.current()
                if !val_token_is_identifier(attr_name) {
                    self.fail_with_arguments(attr_name, "valkyrie.parse.attribute_decl", [])
                    break
                }
                self.advance()
                self.consume_symbol(";")
                continue
            }

            self.fail_with_arguments(tok, "valkyrie.parse.unsupported_decl", [
                DiagnosticArgument { name: "word", value: word }
            ])
            break
        }

        if !self._failed && self._namespace_depth > 0 {
            self.fail_with_arguments(self.current(), "valkyrie.parse.namespace_close", [])
        }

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
            let open_tok: ValToken = self.current()
            self.advance()
            let mut running: bool = true
            while running && !self._failed {
                if self.is_symbol("]") {
                    self.advance()
                    running = false
                    continue
                }
                let name_tok: ValToken = self.current()
                if !val_token_is_identifier(name_tok) {
                    self.fail_with_arguments(name_tok, "valkyrie.parse.attribute_name", [])
                    return attrs
                }
                self.advance()
                let mut args: [utf8] = []
                if self.consume_symbol("(") {
                    let mut close_found: bool = false
                    while !self._failed && !self.at_end() && !close_found {
                        if self.is_symbol(")") {
                            self.advance()
                            close_found = true
                            continue
                        }
                        let arg_tok: ValToken = self.current()
                        if val_token_is_identifier(arg_tok) {
                            let path_arg: utf8 = self.parse_path_text()
                            if self._failed {
                                return attrs
                            }
                            if self.consume_symbol(":") {
                                let value_tok: ValToken = self.current()
                                if val_token_is_identifier(value_tok) {
                                    let value_text: utf8 = self.parse_path_text()
                                    if self._failed {
                                        return attrs
                                    }
                                    args = val_push(args, value_text)
                                }
                                else if val_token_is_symbol(value_tok) && value_tok.text != "-" {
                                    self.fail_with_arguments(value_tok, "valkyrie.parse.attribute_arg", [])
                                    return attrs
                                }
                                else {
                                    let mut value_text: utf8 = value_tok.text
                                    if val_token_is_text(value_tok) {
                                        match val_decode_quoted_token(value_tok.text, value_tok.span.start) {
                                            case Fine(decoded):
                                                value_text = decoded
                                            case Fail(diagnostic):
                                                self.fail_parse_diagnostic(diagnostic)
                                                return attrs
                                        }
                                    }
                                    args = val_push(args, value_text)
                                    self.advance()
                                }
                            }
                            else {
                                args = val_push(args, path_arg)
                            }
                        }
                        else if val_token_is_symbol(arg_tok) && arg_tok.text != "-" {
                            self.fail_with_arguments(arg_tok, "valkyrie.parse.attribute_arg", [])
                            return attrs
                        }
                        else {
                            let mut arg_text: utf8 = arg_tok.text
                            if val_token_is_text(arg_tok) {
                                match val_decode_quoted_token(arg_tok.text, arg_tok.span.start) {
                                    case Fine(decoded):
                                        arg_text = decoded
                                    case Fail(diagnostic):
                                        self.fail_parse_diagnostic(diagnostic)
                                        return attrs
                                }
                            }
                            args = val_push(args, arg_text)
                            self.advance()
                        }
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
                attrs = val_push(attrs, ValkyrieAttribute {
                    name: name_tok.text,
                    arguments: args,
                    span: ValkyrieSpan { start: name_tok.span.start, stop: self.previous_stop() }
                })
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
        let first: ValToken = self.current()
        if !val_token_is_identifier(first) {
            self.fail_with_arguments(first, "valkyrie.parse.path", [])
            return ""
        }
        self.advance()
        let mut text: utf8 = first.text
        while !self._failed && self.is_path_separator() && val_token_is_identifier(self.peek_at(1)) {
            self.advance()
            let seg: ValToken = self.current()
            self.advance()
            text = text ++ "." ++ seg.text
        }
        return text
    }

    micro parse_namespace_declaration(mut self) -> unit {
        let kw: ValToken = self.current()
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
            self._namespace_stack = val_push(self._namespace_stack, self._namespace)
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
                let tok: ValToken = self.current()
                if !val_token_is_identifier(tok) {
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
        let kw: ValToken = self.current()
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
                    let tok: ValToken = self.current()
                    if !val_token_is_identifier(tok) {
                        self.fail_with_arguments(tok, "valkyrie.parse.using_binding", [])
                        return
                    }
                    bindings = val_push(bindings, tok.text)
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
        else if self.consume_symbol("(") {
            # 兼容 `using pkg.(A, B)` 形式
            let mut running: bool = true
            while running && !self._failed && !self.at_end() {
                if self.is_symbol(")") {
                    self.advance()
                    running = false
                    continue
                }
                if self.is_symbol("*") {
                    glob = true
                    self.advance()
                }
                else {
                    let tok: ValToken = self.current()
                    if !val_token_is_identifier(tok) {
                        self.fail_with_arguments(tok, "valkyrie.parse.using_binding", [])
                        return
                    }
                    bindings = val_push(bindings, tok.text)
                    self.advance()
                }
                if !self.consume_symbol(",") {
                    if self.is_symbol(")") {
                        self.advance()
                        running = false
                    }
                    else {
                        self.fail_with_arguments(self.current(), "valkyrie.parse.using_separator_paren", [])
                        return
                    }
                }
            }
        }

        let mut alias: utf8 = ""
        if self.is_word("as") {
            self.advance()
            let alias_tok: ValToken = self.current()
            if !val_token_is_identifier(alias_tok) {
                self.fail_with_arguments(alias_tok, "valkyrie.parse.using_alias", [])
                return
            }
            alias = alias_tok.text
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
