namespace std.data.text.valkyrie;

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
    _tokens: [ValToken]
    _cursor: usize
    _failed: bool
    _diagnostic: ValkyrieDiagnostic
    _namespace: utf8
    _root_namespace: utf8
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
    _parse_tokens: [ParseToken]
    _pattern_grammar: Grammar
    _lambda_owner_type: utf8
    _lambda_type_parameters: [utf8]
}

imply ValkyrieParser {
    micro new(path: utf8, source: utf8, tokens: [ValToken]) -> Self {
        return ValkyrieParser {
            _path: path,
            _source: source,
            _tokens: tokens,
            _cursor: 0,
            _failed: false,
            _diagnostic: empty_valkyrie_diagnostic(),
            _namespace: "",
            _root_namespace: "",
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
            _parse_tokens: val_parse_tokens(tokens),
            _pattern_grammar: build_valkyrie_pattern_grammar(),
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
            let stop: usize = self._source.length()
            return eof_val_token(stop, 1, 1)
        }
        return self._tokens⁅self._cursor⁆
    }

    micro peek_at(self, offset: usize) -> ValToken {
        let index: usize = self._cursor + offset
        if index >= self._tokens.length() {
            let stop: usize = self._source.length()
            return eof_val_token(stop, 1, 1)
        }
        return self._tokens⁅index⁆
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
                self.fail_with_arguments(self.current(), "VAL_PARSE_EXTRA_CLOSING_BRACE", [])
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
                    self.fail_with_arguments(self.current(), "VAL_PARSE_ATTRIBUTE_MISSING_DECL", [])
                }
                break
            }

            let tok: ValToken = self.current()
            if !val_token_is_identifier(tok) {
                self.fail_with_arguments(tok, "VAL_PARSE_DECL_KEYWORD", [])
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
                self.parse_function_declaration(attrs, is_private, "", val_has_attribute(attrs, "host_contract") || val_has_attribute(attrs, "c"))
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
                    self.fail_with_arguments(attr_name, "VAL_PARSE_ATTRIBUTE_DECL", [])
                    break
                }
                self.advance()
                self.consume_symbol(";")
                continue
            }

            self.fail_with_arguments(tok, "VAL_UNSUPPORTED_DECL", [
                DiagnosticArgument { name: "word", value: word }
            ])
            break
        }

        if !self._failed && self._namespace_depth > 0 {
            self.fail_with_arguments(self.current(), "VAL_PARSE_NAMESPACE_CLOSE", [])
        }

        return ValkyrieModule {
            path: self._path,
            namespace_path: self._root_namespace,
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
            match_arms: self._match_arms.to_array()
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
                    self.fail_with_arguments(name_tok, "VAL_PARSE_ATTRIBUTE_NAME", [])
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
                                    self.fail_with_arguments(value_tok, "VAL_PARSE_ATTRIBUTE_ARG", [])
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
                            self.fail_with_arguments(arg_tok, "VAL_PARSE_ATTRIBUTE_ARG", [])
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
                                self.fail_with_arguments(self.current(), "VAL_PARSE_ATTRIBUTE_ARG_SEPARATOR", [])
                                return attrs
                            }
                        }
                    }
                    if !close_found && !self._failed {
                        self.fail_with_arguments(self.current(), "VAL_PARSE_ATTRIBUTE_CLOSE_PAREN", [])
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
                self.fail_with_arguments(self.current(), "VAL_PARSE_ATTRIBUTE_CLOSE_BRACKET", [])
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
            self.fail_with_arguments(first, "VAL_PARSE_PATH", [])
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
        self.advance()
        self.consume_symbol("!")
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
                    self.fail_with_arguments(tok, "VAL_PARSE_USING_BINDING", [])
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
                    self.fail_with_arguments(self.current(), "VAL_PARSE_USING_SEPARATOR_BRACE", [])
                    return
                }
            }
        }
    }

    micro parse_using_declaration(mut self) -> unit {
        let kw: ValToken = self.current()
        self.advance()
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
                        self.fail_with_arguments(tok, "VAL_PARSE_USING_BINDING", [])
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
                        self.fail_with_arguments(self.current(), "VAL_PARSE_USING_SEPARATOR_BRACE", [])
                        return
                    }
                }
            }
            if before == self._cursor && !self._failed {
                self.fail_with_arguments(self.current(), "VAL_PARSE_USING_EMPTY", [])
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
                        self.fail_with_arguments(tok, "VAL_PARSE_USING_BINDING", [])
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
                        self.fail_with_arguments(self.current(), "VAL_PARSE_USING_SEPARATOR_PAREN", [])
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
                self.fail_with_arguments(alias_tok, "VAL_PARSE_USING_ALIAS", [])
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
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    # ── 类型与声明辅助 ──────────────────────────────────────────

    micro parse_type_parameters(mut self) -> [utf8] {
        let mut params: [utf8] = []
        if !self.is_symbol("<") && !self.is_symbol("⟨") {
            return params
        }
        let open_text: utf8 = self.current().text
        let close_text: utf8 = if open_text == "<" { ">" } else { "⟩" }
        self.advance()
        while !self._failed && !self.at_end() {
            if self.is_symbol(close_text) {
                self.advance()
                return params
            }
            let tok: ValToken = self.current()
            if !val_token_is_identifier(tok) {
                self.fail_with_arguments(tok, "VAL_PARSE_GENERIC_PARAM", [])
                return params
            }
            params = val_push(params, tok.text)
            self.advance()
            # 跳过约束 `T: Trait` 的原始 token，直到分隔符
            if self.consume_symbol(":") {
                while !self._failed && !self.at_end() && !self.is_symbol(",") && !self.is_symbol(close_text) {
                    self.advance()
                }
            }
            if self.consume_symbol(",") {
                continue
            }
            if self.consume_symbol(close_text) {
                return params
            }
            self.fail_with_arguments(self.current(), "VAL_PARSE_GENERIC_SEPARATOR", [])
            return params
        }
        return params
    }

    # 从当前位置收集类型原文，遇到顶层分隔符、换行（可选）或停止词结束。
    micro collect_type_text(mut self, stop_on_newline: bool) -> utf8 {
        if self.at_end() {
            return ""
        }
        let first: ValToken = self.current()
        let mut collected: utf8 = ""
        let mut last_line: usize = first.line
        let mut depth: i32 = 0
        let mut consumed_any: bool = false
        while !self.at_end() && !self._failed {
            let tok: ValToken = self.current()
            if stop_on_newline && depth == 0 && consumed_any && tok.line > last_line {
                break
            }
            if val_token_is_symbol(tok) && !consumed_any && (tok.text == "&" || tok.text == "*") {
                collected = collected ++ tok.text
                last_line = tok.line
                consumed_any = true
                self.advance()
                continue
            }
            if val_token_is_symbol(tok) {
                let symbol_text: utf8 = tok.text
                if symbol_text == "(" || symbol_text == "[" || symbol_text == "<" || symbol_text == "⟨" {
                    depth = depth + 1
                }
                else if symbol_text == ")" || symbol_text == "]" || symbol_text == ">" || symbol_text == "⟩" {
                    if depth > 0 {
                        depth = depth - 1
                    }
                    else {
                        break
                    }
                }
                else if depth == 0 && val_type_text_delimiter(symbol_text) {
                    let is_function_type_arrow: bool = symbol_text == "->"
                        && (collected.starts_with("micro(") || collected.starts_with("mezzo(")
                            || collected.starts_with("macro(") || collected.starts_with("fn("))
                    if !is_function_type_arrow {
                        break
                    }
                }
            }
            if val_token_is_identifier(tok) && depth == 0 && consumed_any {
                if tok.text == "where" || tok.text == "else" || tok.text == "case"
                    || tok.text == "as" || tok.text == "is" {
                    break
                }
            }
            collected = collected ++ tok.text
            last_line = tok.line
            consumed_any = true
            self.advance()
        }
        if !consumed_any {
            return ""
        }
        let type_text: utf8 = collected.trim()
        if type_text == "()" {
            return "unit"
        }
        return type_text
    }

    # 收集平衡尖括号内的泛型实参原文（含首尾括号），用于表达式中的 turbofish。
    micro collect_generic_arguments(mut self) -> utf8 {
        if !self.is_symbol("<") && !self.is_symbol("⟨") {
            return ""
        }
        let mut depth: i32 = 0
        let mut collected: utf8 = ""
        while !self._failed && !self.at_end() {
            let tok: ValToken = self.current()
            if val_token_is_symbol(tok) {
                if tok.text == "<" || tok.text == "⟨" {
                    depth = depth + 1
                }
                else if tok.text == ">" || tok.text == "⟩" {
                    depth = depth - 1
                }
            }
            collected = collected ++ tok.text
            self.advance()
            if depth <= 0 {
                break
            }
        }
        return collected
    }


    micro parse_function_declaration(mut self, attrs: [ValkyrieAttribute], is_private: bool, owner_type: utf8, allow_bodyless: bool) -> unit {
        let kw: ValToken = self.current()
        let mut keyword: utf8 = kw.text
        let mut name_tok: ValToken = kw
        let bare_method: bool = val_token_is_identifier(kw) && val_token_is_symbol(self.peek_at(1)) && self.peek_at(1).text == "("
        if bare_method {
            keyword = "micro"
        }
        else {
            self.advance()
            name_tok = self.current()
        }
        if !val_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "VAL_PARSE_FUNCTION_NAME", [])
            return
        }
        self.advance()
        let type_params: [utf8] = self.parse_type_parameters()
        if self._failed {
            return
        }
        if !self.expect_symbol("(", "VAL_PARSE_FUNCTION_PARAM_OPEN") {
            return
        }

        let mut params: [ValkyrieParameter] = []
        if !self.is_symbol(")") {
            let mut running: bool = true
            while running && !self._failed && !self.at_end() {
                if self.is_symbol(")") {
                    break
                }
                let mut is_mut: bool = false
                if self.is_word("mut") {
                    is_mut = true
                    self.advance()
                }
                let p_name: ValToken = self.current()
                if !val_token_is_identifier(p_name) {
                    self.fail_with_arguments(p_name, "VAL_PARSE_FUNCTION_PARAM", [])
                    return
                }
                let p_start: usize = p_name.span.start
                self.advance()
                let is_self: bool = p_name.text == "self"
                let mut p_ty: utf8 = ""
                if self.consume_symbol(":") {
                    p_ty = self.collect_type_text(true)
                }
                let mut default_text: utf8 = ""
                if self.consume_symbol("=") {
                    let before_cursor: usize = self._cursor
                    let default_expr: i32 = self.parse_expression(0)
                    if self._failed {
                        return
                    }
                    let dspan: ValkyrieSpan = self.expression_span(default_expr)
                    default_text = if dspan.stop > dspan.start {
                        self._source.slice(dspan.start, dspan.stop - dspan.start)
                    }
                    else {
                        ""
                    }
                    if self._cursor == before_cursor {
                        self.fail_with_arguments(self.current(), "VAL_PARSE_FUNCTION_DEFAULT_EXPR", [])
                        return
                    }
                }
                params = val_push(params, ValkyrieParameter {
                    name: IdentifierNode { name: p_name.text, span: p_name.span },
                    ty: p_ty,
                    is_mutable: is_mut,
                    is_self: is_self,
                    default_text: default_text,
                    span: ValkyrieSpan { start: p_start, stop: self.previous_stop() }
                })
                if self.consume_symbol(",") {
                    continue
                }
                if self.is_symbol(")") {
                    running = false
                    continue
                }
                self.fail_with_arguments(self.current(), "VAL_PARSE_FUNCTION_PARAM_SEPARATOR", [])
                return
            }
        }
        if !self.expect_symbol(")", "VAL_PARSE_FUNCTION_PARAM_CLOSE") {
            return
        }

        let mut return_type: utf8 = "unit"
        if self.consume_symbol("->") || self.consume_symbol(":") {
            return_type = self.collect_type_text(true)
            if return_type.length() == 0 && !self._failed {
                self.fail_with_arguments(self.current(), "VAL_PARSE_FUNCTION_RETURN_TYPE", [])
                return
            }
        }
        if self._failed {
            return
        }
        let mut bounds: [ValkyrieTypeBound] = []
        if self.is_word("where") {
            self.advance()
            while !self._failed && !self.at_end() && !self.is_symbol("\{") {
                let param_tok: ValToken = self.current()
                if !val_token_is_identifier(param_tok) {
                    break
                }
                self.advance()
                if !self.consume_symbol(":") {
                    break
                }
                let mut trait_text: utf8 = ""
                let mut bound_depth: i32 = 0
                while !self._failed && !self.at_end() && !self.is_symbol("\{") {
                    if bound_depth == 0 && self.is_symbol(",") {
                        break
                    }
                    let tok: ValToken = self.current()
                    if val_token_is_symbol(tok) {
                        if tok.text == "<" || tok.text == "⟨" {
                            bound_depth = bound_depth + 1
                        }
                        else if tok.text == ">" || tok.text == "⟩" {
                            if bound_depth > 0 {
                                bound_depth = bound_depth - 1
                            }
                        }
                    }
                    trait_text = trait_text ++ tok.text
                    self.advance()
                }
                if trait_text.length() > 0 {
                    bounds = val_push(bounds, ValkyrieTypeBound {
                        parameter: param_tok.text,
                        trait_name: trait_text
                    })
                }
                if !self.consume_symbol(",") {
                    break
                }
            }
        }
        let mut has_body: bool = true
        let mut body_block: i32 = -1
        if allow_bodyless && !self.is_symbol("\{") {
            has_body = false
            self.consume_symbol(";")
        }
        else {
            if !self.expect_symbol("\{", "VAL_PARSE_FUNCTION_BODY_OPEN") {
                return
            }
            let saved_owner_type: utf8 = self._lambda_owner_type
            let saved_type_parameters: [utf8] = self._lambda_type_parameters
            self._lambda_owner_type = owner_type
            self._lambda_type_parameters = type_params
            body_block = self.parse_block_after_open()
            self._lambda_owner_type = saved_owner_type
            self._lambda_type_parameters = saved_type_parameters
            if self._failed {
                return
            }
        }
        self._functions.push(ValkyrieFunction {
            name: IdentifierNode { name: name_tok.text, span: name_tok.span },
            keyword: keyword,
            owner_type: owner_type,
            namespace_path: self._namespace,
            type_parameters: type_params,
            parameters: params,
            return_type: return_type,
            bounds: bounds,
            has_body: has_body,
            body_block: body_block,
            attributes: attrs,
            is_private: is_private,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    micro parse_structure_declaration(mut self, attrs: [ValkyrieAttribute], is_class: bool) -> unit {
        let kw: ValToken = self.current()
        self.advance()
        let name_tok: ValToken = self.current()
        if !val_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "VAL_PARSE_STRUCTURE_NAME", [])
            return
        }
        self.advance()
        let type_params: [utf8] = self.parse_type_parameters()
        if self._failed {
            return
        }
        let mut fields: [ValkyrieField] = []
        if self.consume_symbol("(") {
            let mut index: usize = 0
            while !self._failed && !self.at_end() && !self.is_symbol(")") {
                let field_start: usize = self.current().span.start
                let ty: utf8 = self.collect_type_text(false)
                if ty.length() == 0 && !self._failed {
                    self.fail_with_arguments(self.current(), "VAL_PARSE_STRUCTURE_POSITIONAL_TYPE", [])
                    return
                }
                fields = val_push(fields, ValkyrieField {
                    name: "_{index}",
                    ty: ty,
                    is_mutable: false,
                    span: ValkyrieSpan { start: field_start, stop: self.previous_stop() }
                })
                index = index + 1
                if !self.consume_symbol(",") {
                    break
                }
            }
            if !self.expect_symbol(")", "VAL_PARSE_POSITIONAL_STRUCT_CLOSE") {
                return
            }
        }
        else if self.consume_symbol("\{") {
            let mut running: bool = true
            while running && !self._failed && !self.at_end() {
                if self.is_symbol("\}") {
                    self.advance()
                    running = false
                    continue
                }
                let member_attrs: [ValkyrieAttribute] = self.parse_attributes()
                if self._failed {
                    return
                }
                if self.is_word("private") || self.is_word("public") || self.is_word("internal") {
                    while !self._failed && (self.is_word("private") || self.is_word("public") || self.is_word("internal")) {
                        self.advance()
                    }
                }
                let mut owner_text: utf8 = name_tok.text
                if type_params.length() > 0 {
                    let mut params_text: utf8 = ""
                    let mut tp_index: usize = 0
                    while tp_index < type_params.length() {
                        if tp_index > 0 {
                            params_text = params_text ++ ","
                        }
                        params_text = params_text ++ type_params⁅tp_index⁆
                        tp_index = tp_index + 1
                    }
                    owner_text = owner_text ++ "<" ++ params_text ++ ">"
                }
                if self.is_word("micro") || self.is_word("mezzo") || self.is_word("macro")
                    || self.is_word("infix") || self.is_word("prefix") || self.is_word("postfix") || self.is_word("suffix") {
                    self.parse_function_declaration(member_attrs, false, owner_text, val_has_attribute(member_attrs, "host_contract"))
                    continue
                }
                if val_token_is_identifier(self.current()) && val_token_is_symbol(self.peek_at(1)) && self.peek_at(1).text == "(" {
                    self.parse_function_declaration(member_attrs, false, owner_text, false)
                    continue
                }
                let f_name: ValToken = self.current()
                if !val_token_is_identifier(f_name) {
                    self.fail_with_arguments(f_name, "VAL_PARSE_STRUCTURE_MEMBER", [])
                    return
                }
                self.advance()
                let mut f_ty: utf8 = ""
                if self.consume_symbol(":") {
                    f_ty = self.collect_type_text(true)
                }
                if self.consume_symbol("=") {
                    let ignored: i32 = self.parse_expression(0)
                    if self._failed {
                        return
                    }
                }
                self.consume_symbol(",")
                self.consume_symbol(";")
                fields = val_push(fields, ValkyrieField {
                    name: f_name.text,
                    ty: f_ty,
                    is_mutable: false,
                    span: ValkyrieSpan { start: f_name.span.start, stop: self.previous_stop() }
                })
            }
            if !self._failed && running {
                self.fail_with_arguments(self.current(), "VAL_PARSE_STRUCTURE_CLOSE", [])
                return
            }
        }
        else {
            self.fail_with_arguments(self.current(), "VAL_PARSE_STRUCTURE_BODY", [])
            return
        }
        self._structures.push(ValkyrieStructure {
            name: IdentifierNode { name: name_tok.text, span: name_tok.span },
            namespace_path: self._namespace,
            type_parameters: type_params,
            fields: fields,
            is_class: is_class,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }
}
