namespace std.data.text.valkyrie;

using std.data.text.{
    SyntaxTree, SyntaxNode, TextSource,
    new_syntax_node, new_syntax_missing, new_syntax_tree, new_syntax_tree_for
};
using std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.types::{Option};

imply ValkyrieParser {
    # ── 表达式 ──────────────────────────────────────────────────

    micro current_binary_precedence(self) -> i32 {
        let tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_symbol(tok) {
            return 0
        }
        if (valkyrie_token_text(tok) == ">" || valkyrie_token_text(tok) == "<") {
            let next: ValkyrieToken = self.peek_at(1)
            if valkyrie_token_is_symbol(next) && valkyrie_token_text(next) == valkyrie_token_text(tok) && tok.span.stop == next.span.start {
                return self.binary_precedence(valkyrie_token_text(tok) ++ valkyrie_token_text(next))
            }
        }
        return self.binary_precedence(valkyrie_token_text(tok))
    }

    micro binary_precedence(self, text: utf8) -> i32 {
        if text == "||" || text == "∨" {
            return 1
        }
        if text == "&&" || text == "∧" {
            return 2
        }
        if text == ">>" || text == "<<" { return 8 }
        if text == "==" || text == "!=" || text == "===" || text == "=!=" || text == "!==" || text == "<=>" || text == "<" || text == "<=" || text == ">" || text == ">=" {
            return 3
        }
        if text == ".." || text == "..=" {
            return 4
        }
        if text == "|" {
            return 5
        }
        if text == "^" {
            return 6
        }
        if text == "&" {
            return 7
        }
        if text == "+" || text == "-" || text == "++" {
            return 9
        }
        if text == "*" || text == "/" || text == "%" || text == "×" {
            return 10
        }
        return 0
    }

    micro normalized_binary_operator(self, text: utf8) -> utf8 {
        if text == "∨" {
            return "||"
        }
        if text == "∧" {
            return "&&"
        }
        return text
    }

    micro parse_expression(mut self, min_prec: i32) -> unit {
        self.parse_unary_expression()
        if self._failed {
            return
        }
        while !self._failed && !self.at_end() {
            let prec: i32 = self.current_binary_precedence()
            if prec < min_prec || prec <= 0 {
                break
            }
            let op_tok: ValkyrieToken = self.current()
            self.wrap_node(BinaryExpression)
            let mut op_text: utf8 = self.normalized_binary_operator(valkyrie_token_text(op_tok))
            self.advance()
            if (op_text == ">" || op_text == "<") && self.is_symbol(op_text) && self.current().span.start == op_tok.span.stop {
                op_text = op_text ++ op_text
                self.advance()
            }
            self.parse_expression(prec + 1)
            if self._failed {
                return
            }
            self._builder.finish_node()
        }
    }

    micro prefix_spelling(self, text: utf8) -> bool {
        return text == "-" || text == "!" || text == "not"
    }

    micro member_syntax(self, token: ValkyrieToken) -> ValkyrieFunctionForm {
        if self.prefix_spelling(valkyrie_token_text(token)) { return OperatorMember }
        if !token.operator_name { return Ordinary }
        if self.binary_precedence(valkyrie_token_text(token)) > 0 || self.assignment_spelling(valkyrie_token_text(token)) { return Infix }
        if valkyrie_token_text(token) == "[ ]" || valkyrie_token_text(token) == "⁅ ⁆" || valkyrie_token_text(token) == "[ ]=" || valkyrie_token_text(token) == "⁅ ⁆=" { return Suffix }
        return OperatorMember
    }

    micro parse_unary_expression(mut self) -> unit {
        if self.prefix_spelling(valkyrie_token_text(self.current())) && (valkyrie_token_is_symbol(self.current()) || self.is_word("not")) {
            self._builder.begin_node(PrefixExpression)
            self.advance()
            self.parse_unary_expression()
            if self._failed {
                return
            }
            self._builder.finish_node()
            return
        }
        self.parse_postfix_expression()
    }

    micro parse_postfix_expression(mut self) -> unit {
        self.parse_primary_expression()
        if self._failed {
            return
        }
        while !self._failed && !self.at_end() {
            if self.is_symbol("(") {
                self.wrap_node(CallExpression)
                self.advance()
                if !self.is_symbol(")") {
                    let mut running: bool = true
                    while running && !self._failed && !self.at_end() {
                        if self.is_symbol(")") {
                            break
                        }
                        self.parse_expression(0)
                        if self._failed {
                            return
                        }
                        if self.consume_symbol(",") {
                            continue
                        }
                        running = false
                    }
                }
                if !self.expect_symbol(")", "valkyrie.parse.call_close_paren") {
                    return
                }
                self._builder.finish_node()
                continue
            }
            if self.is_symbol(".") {
                let after_dot: ValkyrieToken = self.peek_at(1)
                let is_deref: bool = valkyrie_token_is_symbol(after_dot)
                    && (valkyrie_token_text(after_dot) == "◇" || valkyrie_token_text(after_dot) == "◆")
                if is_deref {
                    self.wrap_node(DerefExpression)
                } else {
                    self.wrap_node(FieldExpression)
                }
                self.advance()
                let field_tok: ValkyrieToken = self.current()
                if valkyrie_token_is_symbol(field_tok) && (valkyrie_token_text(field_tok) == "◇" || valkyrie_token_text(field_tok) == "◆") {
                    self.advance()
                    self._builder.finish_node()
                    continue
                }
                if !valkyrie_token_is_identifier(field_tok) && !valkyrie_token_is_integer(field_tok) {
                    self.fail_with_arguments(field_tok, "valkyrie.parse.field_name", [])
                    self._builder.missing_leaf("valkyrie.parse.field_name")
                    return
                }
                self.advance()
                self._builder.finish_node()
                continue
            }
            if self.is_symbol("[") || self.is_symbol("⁅") || (self.is_symbol("::") && self.is_symbol_at(1, "[")) {
                self.wrap_node(IndexExpression)
                if self.is_symbol("::") {
                    self.advance()
                }
                let open_tok: ValkyrieToken = self.current()
                let close_text: utf8 = if valkyrie_token_text(open_tok) == "⁅" { "⁆" } else { "]" }
                self.advance()
                self.parse_expression(0)
                if self._failed {
                    return
                }
                if !self.expect_symbol(close_text, "valkyrie.parse.index_close") {
                    return
                }
                self._builder.finish_node()
                continue
            }
            if self.is_word("as") {
                self.wrap_node(CastExpression)
                self.advance()
                let typed: bool = self.parse_type_annotation(true)
                if self._failed {
                    return
                }
                if !typed {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.cast_target", [])
                    self._builder.missing_leaf("valkyrie.parse.cast_target")
                    return
                }
                self._builder.finish_node()
                continue
            }
            break
        }
    }

    micro is_struct_literal_ahead(self) -> bool {
        if !self.is_symbol("\{") {
            return false
        }
        let name_tok: ValkyrieToken = self.peek_at(1)
        if valkyrie_token_is_symbol(name_tok) && valkyrie_token_text(name_tok) == "\}" {
            return true
        }
        let colon_tok: ValkyrieToken = self.peek_at(2)
        return valkyrie_token_is_identifier(name_tok) && valkyrie_token_is_symbol(colon_tok) && valkyrie_token_text(colon_tok) == ":"
    }

    micro is_object_literal_ahead(self) -> bool {
        if !self.is_symbol("\{") {
            return false
        }
        let next: ValkyrieToken = self.peek_at(1)
        if valkyrie_token_is_symbol(next) && valkyrie_token_text(next) == "\}" {
            return true
        }
        if !valkyrie_token_is_identifier(next) {
            return false
        }
        let after: ValkyrieToken = self.peek_at(2)
        if !valkyrie_token_is_symbol(after) {
            return false
        }
        return valkyrie_token_text(after) == ":" || valkyrie_token_text(after) == "=" || valkyrie_token_text(after) == "," || valkyrie_token_text(after) == "\}"
    }

    # 当前 token 为 `{`；解析结构字面量字段并消费 `}`（节点由调用方包裹）。
    micro parse_struct_literal_body(mut self) -> unit {
        self.advance()
        let mut running: bool = true
        while running && !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                break
            }
            let name_tok: ValkyrieToken = self.current()
            if !valkyrie_token_is_identifier(name_tok) {
                self.fail_with_arguments(name_tok, "valkyrie.parse.struct_literal_field", [])
                return
            }
            self.advance()
            if !self.expect_symbol(":", "valkyrie.parse.struct_literal_colon") {
                return
            }
            self.parse_expression(0)
            if self._failed {
                return
            }
            if self.consume_symbol(",") {
                continue
            }
            running = false
        }
        self.expect_symbol("\}", "valkyrie.parse.struct_literal_close")
    }

    micro parse_parenthesized_expression(mut self, require_tuple: bool) -> unit {
        let paren_kind: ValkyrieSyntaxKind = if require_tuple { TupleExpression } else { GroupExpression }
        self._builder.begin_node(paren_kind)
        self.advance()
        if self.is_symbol(")") {
            self.advance()
            self._builder.finish_node()
            return
        }
        self.parse_expression(0)
        if self._failed {
            return
        }
        let has_comma: bool = self.consume_symbol(",")
        if has_comma || require_tuple {
            while has_comma && !self._failed && !self.at_end() && !self.is_symbol(")") {
                self.parse_expression(0)
                if self._failed {
                    return
                }
                if self.consume_symbol(",") {
                    continue
                }
                break
            }
            if !self.expect_symbol(")", "valkyrie.parse.tuple_close") {
                return
            }
            self._builder.finish_node()
            return
        }
        if !self.expect_symbol(")", "valkyrie.parse.paren_close") {
            return
        }
        self._builder.finish_node()
    }

    micro parse_raise_statement(mut self) -> unit {
        self._builder.begin_node(RaiseStatement)
        self.advance()
        if !self.is_symbol("(") {
            self.fail_with_arguments(self.current(), "valkyrie.parse.raise_tuple", [])
            return
        }
        self.parse_parenthesized_expression(true)
        if self._failed {
            return
        }
        self.consume_symbol(";")
        self._builder.finish_node()
    }

    # A bare argument list must close before the surrounding expression or statement
    # and be followed by a postfix continuation. Failed lookahead consumes nothing.
    micro has_bare_type_application(self) -> bool {
        if !self.is_symbol("<") && !self.is_symbol("⟨") {
            return false
        }
        let mut angle_depth: usize = 1
        let mut parenthesis_depth: usize = 0
        let mut bracket_depth: usize = 0
        let mut offset: usize = 1
        # Bound speculative scanning before choosing the postfix grammar.
        let lookahead_limit: usize = 512
        while offset < lookahead_limit {
            let token: ValkyrieToken = self.peek_at(offset)
            if valkyrie_token_is_eof(token) {
                return false
            }
            if valkyrie_token_is_symbol(token) {
                let spelling: utf8 = valkyrie_token_text(token)
                if spelling == "\{" || spelling == "\}" || (spelling == ";" && bracket_depth == 0) {
                    return false
                }
                if spelling == "<" || spelling == "⟨" {
                    angle_depth = angle_depth + 1
                }
                else if spelling == ">" || spelling == "⟩" {
                    angle_depth = angle_depth - 1
                    if angle_depth == 0 {
                        if parenthesis_depth != 0 || bracket_depth != 0 || offset == 1 {
                            return false
                        }
                        let continuation: ValkyrieToken = self.peek_at(offset + 1)
                        if !valkyrie_token_is_symbol(continuation) {
                            return false
                        }
                        return valkyrie_token_text(continuation) == "(" || valkyrie_token_text(continuation) == "::" || valkyrie_token_text(continuation) == "⸬"
                            || valkyrie_token_text(continuation) == "." || valkyrie_token_text(continuation) == "[" || valkyrie_token_text(continuation) == "⁅"
                    }
                }
                else if spelling == "(" {
                    parenthesis_depth = parenthesis_depth + 1
                }
                else if spelling == ")" {
                    if parenthesis_depth == 0 {
                        return false
                    }
                    parenthesis_depth = parenthesis_depth - 1
                }
                else if spelling == "[" {
                    bracket_depth = bracket_depth + 1
                }
                else if spelling == "]" {
                    if bracket_depth == 0 {
                        return false
                    }
                    bracket_depth = bracket_depth - 1
                }
                else if spelling != "," && spelling != ";" && spelling != "::" && spelling != "⸬" && spelling != "."
                    && spelling != "?" && spelling != "◇" && spelling != "◆" && spelling != "|" && spelling != "->" && spelling != "!" {
                    return false
                }
            }
            offset = offset + 1
        }
        return false
    }

    micro parse_macro_call_expression(mut self) -> unit {
        self._builder.begin_node(MacroCall)
        self.advance()
        if !valkyrie_token_is_identifier(self.current()) {
            self.fail_with_arguments(self.current(), "valkyrie.parse.macro_call", [])
            return
        }
        self.parse_postfix_expression()
        if self._failed {
            return
        }
        self._builder.finish_node()
    }

    micro parse_primary_expression(mut self) -> unit {
        let tok: ValkyrieToken = self.current()
        if self.is_symbol("@") {
            self.parse_macro_call_expression()
            return
        }
        if valkyrie_token_is_integer(tok) {
            self._builder.begin_node(IntegerLiteral)
            self.advance()
            self._builder.finish_node()
            return
        }
        if valkyrie_token_is_float(tok) {
            self._builder.begin_node(FloatLiteral)
            self.advance()
            self._builder.finish_node()
            return
        }
        if valkyrie_token_is_text(tok) {
            self.parse_text_expression(tok)
            return
        }
        if valkyrie_token_is_character(tok) {
            self._builder.begin_node(CharacterLiteral)
            self.advance()
            self._builder.finish_node()
            return
        }
        if valkyrie_token_is_byte(tok) {
            self._builder.begin_node(ByteLiteral)
            self.advance()
            self._builder.finish_node()
            return
        }
        if valkyrie_token_is_identifier(tok) {
            if (valkyrie_token_text(tok) == "micro" || valkyrie_token_text(tok) == "mezzo" || valkyrie_token_text(tok) == "macro")
                && valkyrie_token_is_symbol(self.peek_at(1)) && valkyrie_token_text(self.peek_at(1)) == "(" {
                self.parse_lambda_expression()
                return
            }
            if valkyrie_token_text(tok) == "true" || valkyrie_token_text(tok) == "false" {
                self._builder.begin_node(BoolLiteral)
                self.advance()
                self._builder.finish_node()
                return
            }
            if valkyrie_token_text(tok) == "null" || valkyrie_token_text(tok) == "nil" {
                self._builder.begin_node(NullLiteral)
                self.advance()
                self._builder.finish_node()
                return
            }
            if valkyrie_token_text(tok) == "if" {
                self.parse_if_expression()
                return
            }
            if valkyrie_token_text(tok) == "match" {
                self.parse_match_expression()
                return
            }
            self._builder.begin_node(NameExpression)
            self.advance()
            let mut path_running: bool = true
            while path_running {
                if (self.is_symbol("::") || self.is_symbol("⸬")) && valkyrie_token_is_identifier(self.peek_at(1)) {
                    self.advance()
                    self.advance()
                    continue
                }
                if self.is_symbol(".") {
                    let mut lookahead: usize = 1
                    while valkyrie_token_is_identifier(self.peek_at(lookahead)) && self.is_symbol_at(lookahead + 1, ".") {
                        lookahead = lookahead + 2
                    }
                    if valkyrie_token_is_identifier(self.peek_at(lookahead)) && self.is_symbol_at(lookahead + 1, "::") {
                        self.advance()
                        self.advance()
                        continue
                    }
                }
                path_running = false
            }
            while !self._failed {
                if self.is_symbol("::") && (self.is_symbol_at(1, "<") || self.is_symbol_at(1, "⟨")) {
                    self.advance()
                }
                else if !self.has_bare_type_application() {
                    break
                }
                if !self.parse_type_arguments() {
                    return
                }
                let qualified: bool = (self.is_symbol("::") || self.is_symbol("⸬")) && valkyrie_token_is_identifier(self.peek_at(1))
                if !qualified {
                    break
                }
                while (self.is_symbol("::") || self.is_symbol("⸬")) && valkyrie_token_is_identifier(self.peek_at(1)) {
                    self.advance()
                    self.advance()
                }
            }
            if self.is_struct_literal_ahead() {
                self._builder.begin_node(StructLiteral)
                self.parse_struct_literal_body()
                if self._failed {
                    return
                }
                self._builder.finish_node()
                self._builder.finish_node()
                return
            }
            self._builder.finish_node()
            return
        }
        if valkyrie_token_is_symbol(tok) {
            if valkyrie_token_text(tok) == "(" {
                self.parse_parenthesized_expression(false)
                return
            }
            if valkyrie_token_text(tok) == "[" {
                self._builder.begin_node(ArrayLiteral)
                self.advance()
                while !self._failed && !self.at_end() && !self.is_symbol("]") {
                    self.parse_expression(0)
                    if self._failed {
                        return
                    }
                    if self.consume_symbol(",") {
                        continue
                    }
                    break
                }
                if !self.expect_symbol("]", "valkyrie.parse.array_close") {
                    return
                }
                self._builder.finish_node()
                return
            }
            if valkyrie_token_text(tok) == "§" {
                self._builder.begin_node(LocaleExpression)
                self.advance()
                if !valkyrie_token_is_identifier(self.current()) {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.locale_key", [])
                    return
                }
                self.advance()
                let mut running: bool = true
                while running {
                    if self.is_symbol(".") {
                        self.advance()
                        if !valkyrie_token_is_identifier(self.current()) {
                            self.fail_with_arguments(self.current(), "valkyrie.parse.locale_key_segment", [])
                            return
                        }
                        self.advance()
                        continue
                    }
                    running = false
                }
                if self.consume_symbol("(") {
                    if !self.is_symbol(")") {
                        let mut running_args: bool = true
                        while running_args && !self._failed && !self.at_end() {
                            if self.is_symbol(")") {
                                break
                            }
                            self.parse_expression(0)
                            if self._failed {
                                return
                            }
                            if self.consume_symbol(",") {
                                continue
                            }
                            break
                        }
                    }
                    if !self.expect_symbol(")", "valkyrie.parse.locale_close_paren") {
                        return
                    }
                }
                self._builder.finish_node()
                return
            }
            if valkyrie_token_text(tok) == "\{" {
                self._builder.begin_node(StructLiteral)
                self.parse_struct_literal_body()
                if self._failed {
                    return
                }
                self._builder.finish_node()
                return
            }
        }
        self.fail_with_arguments(tok, "valkyrie.parse.expression_expected", [])
        self._builder.missing_leaf("valkyrie.parse.expression_expected")
    }

    micro parse_lambda_expression(mut self) -> unit {
        self._builder.begin_node(LambdaExpression)
        self.advance()
        if !self.expect_symbol("(", "valkyrie.parse.lambda_param_open") {
            return
        }
        if !self.is_symbol(")") {
            let mut running: bool = true
            while running && !self._failed && !self.at_end() {
                if self.is_symbol(")") {
                    break
                }
                self._builder.begin_node(Parameter)
                if self.is_word("mut") {
                    self.advance()
                }
                let p_name: ValkyrieToken = self.current()
                if !valkyrie_token_is_identifier(p_name) {
                    self.fail_with_arguments(p_name, "valkyrie.parse.lambda_param", [])
                    return
                }
                self._builder.begin_node(ParameterName)
                self.advance()
                self._builder.finish_node()
                if self.consume_symbol(":") {
                    if self.parse_type_annotation(true) {
                        self.wrap_node(ParameterType)
                    }
                }
                self._builder.finish_node()
                if self.consume_symbol(",") {
                    continue
                }
                if self.is_symbol(")") {
                    running = false
                    continue
                }
                self.fail_with_arguments(self.current(), "valkyrie.parse.lambda_param_separator", [])
                return
            }
        }
        if !self.expect_symbol(")", "valkyrie.parse.lambda_param_close") {
            return
        }
        if self.consume_symbol("->") || self.consume_symbol(":") {
            let typed: bool = self.parse_type_annotation(true)
            if typed {
                self.wrap_node(ReturnType)
            }
            if !typed && !self._failed {
                self.fail_with_arguments(self.current(), "valkyrie.parse.lambda_return_type", [])
                return
            }
        }
        if self._failed {
            return
        }
        self._builder.begin_node(Block)
        if !self.expect_symbol("\{", "valkyrie.parse.lambda_body_open") {
            return
        }
        self.parse_block_body(ValueBlock)
        if self._failed {
            return
        }
        self._builder.finish_node()
    }

    micro parse_if_expression(mut self) -> unit {
        self._builder.begin_node(IfExpression)
        self.advance()
        self.parse_expression(0)
        if self._failed {
            return
        }
        self.parse_block(ValueBlock)
        if self._failed {
            return
        }
        if self.is_word("else") && self.peek_is_block_or_if() {
            self.advance()
            if self.is_word("if") {
                self.parse_if_expression()
                if self._failed {
                    return
                }
            }
            else {
                self.parse_block(ValueBlock)
                if self._failed {
                    return
                }
            }
        }
        self._builder.finish_node()
    }

    # 模式与表达式/声明复用同一规则图与有效通道；这里只在当前游标上识别模式，
    # 不另建文法、树或退出码。
    micro parse_pattern(mut self) -> unit {
        let first: ValkyrieToken = self.current()
        self._builder.begin_node(Pattern)
        if valkyrie_token_is_integer(first) || valkyrie_token_is_float(first)
            || valkyrie_token_is_text(first) || valkyrie_token_is_character(first)
            || valkyrie_token_is_byte(first) {
            self.advance()
        }
        else if valkyrie_token_is_identifier(first) {
            let word: utf8 = valkyrie_token_text(first)
            if word == "_" {
                self.advance()
            }
            else if word == "true" || word == "false" {
                self.advance()
            }
            else if self.is_symbol_at(1, "(") {
                self.advance()
                self.emit_pattern_bindings("(", ")")
                if self._failed {
                    return
                }
            }
            else if self.is_symbol_at(1, "\{") {
                self.advance()
                self.emit_pattern_bindings("\{", "\}")
                if self._failed {
                    return
                }
            }
            else {
                self.advance()
            }
        }
        else {
            self.fail_with_arguments(first, "valkyrie.parse.pattern_start", [])
            return
        }
        self._builder.finish_node()
    }

    # 产出模式绑定的原始 token 序列（开闭定界符 + `binding` / `field : binding`）。
    micro emit_pattern_bindings(mut self, open: utf8, close: utf8) -> unit {
        if !self.consume_symbol(open) {
            return
        }
        let mut running: bool = true
        while running && !self._failed && !self.at_end() {
            if self.consume_symbol(close) {
                running = false
                continue
            }
            let first: ValkyrieToken = self.current()
            if !valkyrie_token_is_identifier(first) {
                self.fail_with_arguments(first, "valkyrie.parse.pattern_binding", [])
                return
            }
            self.advance()
            if self.consume_symbol(":") {
                let second: ValkyrieToken = self.current()
                if !valkyrie_token_is_identifier(second) {
                    self.fail_with_arguments(second, "valkyrie.parse.pattern_binding", [])
                    return
                }
                self.advance()
            }
            if !self.consume_symbol(",") {
                if self.is_symbol(close) {
                    self.advance()
                    running = false
                }
                else {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.pattern_separator", [])
                    return
                }
            }
        }
    }

    micro parse_match_expression(mut self) -> unit {
        self._builder.begin_node(MatchExpression)
        self.advance()
        self.parse_expression(0)
        if self._failed {
            return
        }
        if !self.expect_symbol("\{", "valkyrie.parse.match_open") {
            return
        }
        let mut running: bool = true
        while running && !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                running = false
            }
            else if self.is_word("else") || self.is_default_arm_keyword(0) {
                self._builder.begin_node(MatchArm)
                let else_tok: ValkyrieToken = self.current()
                self.advance()
                if !self.expect_symbol(":", "valkyrie.parse.match_else_colon") {
                    return
                }
                self.parse_match_arm_body(else_tok.span.start)
                if self._failed {
                    return
                }
                self._builder.finish_node()
            }
            else if self.is_word("case") {
                self._builder.begin_node(MatchArm)
                let case_tok: ValkyrieToken = self.current()
                self.advance()
                self.parse_pattern()
                if self._failed {
                    return
                }
                while self.is_symbol("|") {
                    self.advance()
                    self.parse_pattern()
                    if self._failed {
                        return
                    }
                }
                if self.is_word("if") {
                    self.advance()
                    self.parse_expression(0)
                    if self._failed {
                        return
                    }
                }
                if !self.expect_symbol(":", "valkyrie.parse.match_case_colon") {
                    return
                }
                self.parse_match_arm_body(case_tok.span.start)
                if self._failed {
                    return
                }
                self._builder.finish_node()
            }
            else {
                let tok: ValkyrieToken = self.current()
                self.fail_with_arguments(tok, "valkyrie.parse.match_body", [])
                return
            }
        }
        if self._failed {
            return
        }
        if !self.expect_symbol("\}", "valkyrie.parse.match_close") {
            return
        }
        self._builder.finish_node()
    }

    # `default` 只有紧随 `:` / `->` 时才是分支标记；否则是分支体里的普通标识符表达式。
    micro is_default_arm_keyword(self, offset: usize) -> bool {
        let token: ValkyrieToken = self.peek_at(offset)
        if !valkyrie_token_is_identifier(token) || valkyrie_token_text(token) != "default" { return false }
        let next: usize = offset + 1
        return self.is_symbol_at(next, ":") || self.is_symbol_at(next, "->") || self.is_symbol_at(next, "=>")
    }

    micro at_arm_boundary(self, offset: usize) -> bool {
        if self.is_symbol_at(offset, "\}") { return true }
        let token: ValkyrieToken = self.peek_at(offset)
        if !valkyrie_token_is_identifier(token) { return false }
        return valkyrie_token_text(token) == "case" || valkyrie_token_text(token) == "else" || self.is_default_arm_keyword(offset)
    }

    # match 分支体按语句序列解析，直到下一个 case/else 或 match 的右大括号。
    # 冒号后的 `{` 只有按对象文法解析才是合法表达式，其余形态是外包语句块，按语法错误拒绝。
    micro parse_match_arm_body(mut self, start: usize) -> unit {
        if self.is_symbol("\{") && !self.is_object_literal_ahead() {
            self.fail_with_arguments(self.current(), "valkyrie.parse.match", [])
            return
        }
        self._builder.begin_node(Block)
        while !self._failed && !self.at_end() {
            if self.at_arm_boundary(0) {
                break
            }
            if self.consume_symbol(";") {
                continue
            }
            if self.is_symbol("<%") {
                self.parse_macro_insertion_point()
                if self._failed {
                    return
                }
                continue
            }
            if self.is_word("let") {
                self.parse_let_statement()
                if self._failed {
                    return
                }
                continue
            }
            if self.is_word("return") {
                self.parse_return_statement()
                if self._failed {
                    return
                }
                continue
            }
            if self.is_word("if") && !self.if_construct_is_tail(true) {
                self.parse_if_statement()
                if self._failed {
                    return
                }
                continue
            }
            if self.is_word("while") {
                self.parse_while_statement()
                if self._failed {
                    return
                }
                continue
            }
            if self.is_word("break") {
                self._builder.begin_node(BreakStatement)
                self.advance()
                self.consume_symbol(";")
                self._builder.finish_node()
                continue
            }
            if self.is_word("continue") {
                self._builder.begin_node(ContinueStatement)
                self.advance()
                self.consume_symbol(";")
                self._builder.finish_node()
                continue
            }
            if valkyrie_token_is_raise_keyword(self.current()) {
                self.parse_raise_statement()
                if self._failed {
                    return
                }
                continue
            }
            self.parse_expression(0)
            if self._failed {
                return
            }
            if self.is_assignment_operator() {
                self.wrap_node(AssignmentStatement)
                self.advance()
                self.parse_expression(0)
                if self._failed {
                    return
                }
                self.consume_symbol(";")
                self._builder.finish_node()
                continue
            }
            self.wrap_node(ExpressionStatement)
            self.consume_symbol(";")
            self._builder.finish_node()
        }
        if self._failed {
            return
        }
        self._builder.finish_node()
    }
}

micro valkyrie_attach_path(diagnostic: ValkyrieDiagnostic, path: utf8) -> ValkyrieDiagnostic {
    return valkyrie_diagnostic_with_path(diagnostic, path)
}

structure ValkyrieCstParseOutput {
    diagnostics: [ValkyrieDiagnostic]
    cst: SyntaxTree<ValkyrieTokenKind, ValkyrieSyntaxKind>
    source: TextSource
}

# 只产词法流与完整文件 CST 的入口：不运行 Builder，适合 CST 查询/高亮/无损回写。
micro valkyrie_parse_cst_document(path: utf8, source: TextSource) -> ValkyrieCstParseOutput {
    let lexed: ValkyrieLexResult = lex_valkyrie_lossless(source)
    let mut parser: ValkyrieParser = ValkyrieParser::new_with_source(path, source, lexed)
    parser.parse_module()
    let mut diagnostics: ArrayList<ValkyrieDiagnostic> = ArrayList::new(lexed.diagnostics.length() + 8)
    let mut lex_index: usize = 0
    while lex_index < lexed.diagnostics.length() {
        diagnostics.push(valkyrie_attach_path(lexed.diagnostics⁅lex_index⁆, path))
        lex_index = lex_index + 1
    }
    let parser_diagnostics: [ValkyrieDiagnostic] = parser.diagnostics()
    let mut parser_index: usize = 0
    while parser_index < parser_diagnostics.length() {
        diagnostics.push(parser_diagnostics⁅parser_index⁆)
        parser_index = parser_index + 1
    }
    let cst: SyntaxTree<ValkyrieTokenKind, ValkyrieSyntaxKind> = match parser.builder_tree() {
        case Some(tree): tree
        case None: new_syntax_tree_for::<ValkyrieTokenKind, ValkyrieSyntaxKind>(new_syntax_node::<ValkyrieTokenKind, ValkyrieSyntaxKind>(File, 0, [new_syntax_missing::<ValkyrieTokenKind, ValkyrieSyntaxKind>(0, "valkyrie.parse.empty")]), source)
    }
    return ValkyrieCstParseOutput {
        diagnostics: diagnostics.to_array(),
        cst: cst,
        source: source
    }
}

micro parse_valkyrie_document(path: utf8, source: TextSource) -> ValkyrieDocumentParseResult {
    let parsed: ValkyrieCstParseOutput = valkyrie_parse_cst_document(path, source)
    let built: ValkyrieAstBuildResult = valkyrie_build_module_ast(path, parsed.cst, source)
    let mut diagnostics: ArrayList<ValkyrieDiagnostic> = ArrayList::new(parsed.diagnostics.length() + built.diagnostics.length() + 4)
    let mut index: usize = 0
    while index < parsed.diagnostics.length() {
        diagnostics.push(parsed.diagnostics⁅index⁆)
        index = index + 1
    }
    index = 0
    while index < built.diagnostics.length() {
        diagnostics.push(built.diagnostics⁅index⁆)
        index = index + 1
    }
    let document: ValkyrieParsedDocument = ValkyrieParsedDocument {
        module: built.module,
        diagnostics: diagnostics.to_array(),
        cst: parsed.cst,
        source: source
    }
    if diagnostics.length() == 0 {
        return Fine(document)
    }
    return Partial(document)
}