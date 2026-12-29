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

    micro parse_expression(mut self, min_prec: i32) -> i32 {
        let mut left: i32 = self.parse_unary_expression()
        if self._failed {
            return -1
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
            let op_stop: usize = self.previous_stop()
            let right: i32 = self.parse_expression(prec + 1)
            if self._failed {
                self._builder.finish_node()
                return -1
            }
            self._builder.finish_node()
            let left_span: ValkyrieSpan = self.expression_span(left)
            let right_span: ValkyrieSpan = self.expression_span(right)
            let span: ValkyrieSpan = ValkyrieSpan { start: left_span.start, stop: right_span.stop }
            let operator_span: ValkyrieSpan = ValkyrieSpan { start: op_tok.span.start, stop: op_stop }
            let argument: i32 = if op_text == "||" || op_text == "&&" {
                self.capture_expression(right, right_span)
            } else { right }
            left = self.push_expression_form(InfixCall { spelling: op_text, operator_span: operator_span, left: left, right: argument }, span, Infix)
        }
        return left
    }

    # Deferred argument syntax: retain the expression, not its value.
    micro capture_expression(mut self, expression: i32, span: ValkyrieSpan) -> i32 {
        let block: i32 = self.push_block(ValkyrieBlock { statements: [], has_tail: true, tail: expression, span: span })
        let index: i32 = self._functions.length() as i32
        self._functions.push(ValkyrieFunction {
            name: IdentifierNode { name: "", span: span }, keyword: "micro", form: Ordinary,
            owner_type: self._lambda_owner_type, namespace_path: self._namespace,
            type_parameters: self._lambda_type_parameters, parameters: [],
            return_type: "", return_type_syntax: -1, bounds: [], has_body: true,
            body_block: block, attributes: [], is_private: true, is_lambda: true, span: span
        })
        return self.push_expression(Lambda { function_index: index }, span)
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

    micro parse_unary_expression(mut self) -> i32 {
        if self.prefix_spelling(valkyrie_token_text(self.current())) && (valkyrie_token_is_symbol(self.current()) || self.is_word("not")) {
            let op_tok: ValkyrieToken = self.current()
            self.advance()
            let operand: i32 = self.parse_unary_expression()
            if self._failed {
                return -1
            }
            let operand_span: ValkyrieSpan = self.expression_span(operand)
            let span: ValkyrieSpan = ValkyrieSpan { start: op_tok.span.start, stop: operand_span.stop }
            return self.push_expression_form(PrefixCall { spelling: valkyrie_token_text(op_tok), operator_span: op_tok.span, operand: operand }, span, Prefix)
        }
        return self.parse_postfix_expression()
    }

    micro parse_postfix_expression(mut self) -> i32 {
        let mut expr: i32 = self.parse_primary_expression()
        if self._failed {
            return -1
        }
        while !self._failed && !self.at_end() {
            if self.is_symbol("(") {
                self.wrap_node(CallExpression)
                self.advance()
                let mut args: ArrayList<i32> = ArrayList::new(4)
                if !self.is_symbol(")") {
                    let mut running: bool = true
                    while running && !self._failed && !self.at_end() {
                        if self.is_symbol(")") {
                            break
                        }
                        let arg: i32 = self.parse_expression(0)
                        if self._failed {
                            self._builder.finish_node()
                            return -1
                        }
                        args.push(arg)
                        if self.consume_symbol(",") {
                            continue
                        }
                        running = false
                    }
                }
                if !self.expect_symbol(")", "valkyrie.parse.call_close_paren") {
                    self._builder.finish_node()
                    return -1
                }
                let callee_span: ValkyrieSpan = self.expression_span(expr)
                let span: ValkyrieSpan = ValkyrieSpan { start: callee_span.start, stop: self.previous_stop() }
                self._builder.finish_node()
                expr = self.push_expression(Call { callee: expr, arguments: args.to_array() }, span)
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
                    let mutable: bool = valkyrie_token_text(field_tok) == "◆"
                    self.advance()
                    let value_span: ValkyrieSpan = self.expression_span(expr)
                    let span: ValkyrieSpan = ValkyrieSpan { start: value_span.start, stop: field_tok.span.stop }
                    self._builder.finish_node()
                    expr = self.push_expression(Deref { value: expr, mutable: mutable }, span)
                    continue
                }
                if !valkyrie_token_is_identifier(field_tok) && !valkyrie_token_is_integer(field_tok) {
                    self.fail_with_arguments(field_tok, "valkyrie.parse.field_name", [])
                    self._builder.missing_leaf("valkyrie.parse.field_name")
                    self._builder.finish_node()
                    return -1
                }
                self.advance()
                let object_span: ValkyrieSpan = self.expression_span(expr)
                let span: ValkyrieSpan = ValkyrieSpan { start: object_span.start, stop: field_tok.span.stop }
                let field_form: ValkyrieFunctionForm = self.member_syntax(field_tok)
                self._builder.finish_node()
                expr = self.push_expression_form(Field { object: expr, field: valkyrie_token_text(field_tok) }, span, field_form)
                continue
            }
            if self.is_symbol("[") || self.is_symbol("⁅") || (self.is_symbol("::") && self.is_symbol_at(1, "[")) {
                self.wrap_node(IndexExpression)
                let mut cardinal: bool = false
                if self.is_symbol("::") {
                    self.advance()
                    cardinal = true
                }
                if self.is_symbol("⁅") {
                    cardinal = true
                }
                let open_tok: ValkyrieToken = self.current()
                let close_text: utf8 = if valkyrie_token_text(open_tok) == "⁅" { "⁆" } else { "]" }
                self.advance()
                let index_expr: i32 = self.parse_expression(0)
                if self._failed {
                    self._builder.finish_node()
                    return -1
                }
                if !self.expect_symbol(close_text, "valkyrie.parse.index_close") {
                    self._builder.finish_node()
                    return -1
                }
                let object_span: ValkyrieSpan = self.expression_span(expr)
                let span: ValkyrieSpan = ValkyrieSpan { start: object_span.start, stop: self.previous_stop() }
                self._builder.finish_node()
                expr = self.push_expression(Index { object: expr, index: index_expr, cardinal: cardinal }, span)
                continue
            }
            if self.is_word("as") {
                self.wrap_node(CastExpression)
                self.advance()
                let ty: utf8 = self.parse_type_annotation(true).text
                if self._failed {
                    self._builder.finish_node()
                    return -1
                }
                if ty.length() == 0 {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.cast_target", [])
                    self._builder.missing_leaf("valkyrie.parse.cast_target")
                    self._builder.finish_node()
                    return -1
                }
                let value_span: ValkyrieSpan = self.expression_span(expr)
                let span: ValkyrieSpan = ValkyrieSpan { start: value_span.start, stop: self.previous_stop() }
                self._builder.finish_node()
                expr = self.push_expression(Cast { value: expr, ty: ty }, span)
                continue
            }
            break
        }
        return expr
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

    micro parse_struct_literal(mut self, type_name: utf8, start: usize) -> i32 {
        self.advance()
        let mut names: ArrayList<utf8> = ArrayList::new(8)
        let mut values: ArrayList<i32> = ArrayList::new(8)
        let mut running: bool = true
        while running && !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                break
            }
            let name_tok: ValkyrieToken = self.current()
            if !valkyrie_token_is_identifier(name_tok) {
                self.fail_with_arguments(name_tok, "valkyrie.parse.struct_literal_field", [])
                return -1
            }
            self.advance()
            if !self.expect_symbol(":", "valkyrie.parse.struct_literal_colon") {
                return -1
            }
            let value_expr: i32 = self.parse_expression(0)
            if self._failed {
                return -1
            }
            names.push(valkyrie_token_text(name_tok))
            values.push(value_expr)
            if self.consume_symbol(",") {
                continue
            }
            running = false
        }
        if !self.expect_symbol("\}", "valkyrie.parse.struct_literal_close") {
            return -1
        }
        let span: ValkyrieSpan = ValkyrieSpan { start: start, stop: self.previous_stop() }
        return self.push_expression(StructLiteral {
            type_name: type_name,
            field_names: names.to_array(),
            field_values: values.to_array()
        }, span)
    }

    micro parse_parenthesized_expression(mut self, require_tuple: bool) -> i32 {
        let tok: ValkyrieToken = self.current()
        let paren_kind: ValkyrieSyntaxKind = if require_tuple { TupleExpression } else { GroupExpression }
        self._builder.begin_node(paren_kind)
        self.advance()
        if self.is_symbol(")") {
            self.advance()
            let span: ValkyrieSpan = ValkyrieSpan { start: tok.span.start, stop: self.previous_stop() }
            self._builder.finish_node()
            return self.push_expression(UnitLiteral, span)
        }
        let inner: i32 = self.parse_expression(0)
        if self._failed {
            self._builder.finish_node()
            return -1
        }
        let has_comma: bool = self.consume_symbol(",")
        if has_comma || require_tuple {
            let mut elements: ArrayList<i32> = ArrayList::new(4)
            elements.push(inner)
            while has_comma && !self._failed && !self.at_end() && !self.is_symbol(")") {
                let element: i32 = self.parse_expression(0)
                if self._failed {
                    self._builder.finish_node()
                    return -1
                }
                elements.push(element)
                if self.consume_symbol(",") {
                    continue
                }
                break
            }
            if !self.expect_symbol(")", "valkyrie.parse.tuple_close") {
                self._builder.finish_node()
                return -1
            }
            let span: ValkyrieSpan = ValkyrieSpan { start: tok.span.start, stop: self.previous_stop() }
            self._builder.finish_node()
            return self.push_expression(TupleLiteral { elements: elements.to_array() }, span)
        }
        if !self.expect_symbol(")", "valkyrie.parse.paren_close") {
            self._builder.finish_node()
            return -1
        }
        self._builder.finish_node()
        return inner
    }

    micro parse_raise_statement(mut self) -> i32 {
        let keyword: ValkyrieToken = self.current()
        self.advance()
        if !self.is_symbol("(") {
            self.fail_with_arguments(self.current(), "valkyrie.parse.raise_tuple", [])
            return -1
        }
        let payload: i32 = self.parse_parenthesized_expression(true)
        if self._failed {
            return -1
        }
        let span: ValkyrieSpan = ValkyrieSpan { start: keyword.span.start, stop: self.previous_stop() }
        self.consume_symbol(";")
        return self.push_statement(Raise { value: payload }, span)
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

    micro parse_macro_call_expression(mut self) -> i32 {
        self._builder.begin_node(MacroCall)
        self.advance()
        if !valkyrie_token_is_identifier(self.current()) {
            self.fail_with_arguments(self.current(), "valkyrie.parse.macro_call", [])
            self._builder.finish_node()
            return -1
        }
        let expr: i32 = self.parse_postfix_expression()
        if self._failed {
            self._builder.finish_node()
            return -1
        }
        self._builder.finish_node()
        return expr
    }

    micro parse_primary_expression(mut self) -> i32 {
        let tok: ValkyrieToken = self.current()
        if self.is_symbol("@") {
            return self.parse_macro_call_expression()
        }
        if valkyrie_token_is_integer(tok) {
            self._builder.begin_node(IntegerLiteral)
            self.advance()
            self._builder.finish_node()
            return self.push_expression(IntegerLiteral { value: valkyrie_token_text(tok) }, tok.span)
        }
        if valkyrie_token_is_float(tok) {
            self.advance()
            return self.push_expression(FloatLiteral { value: valkyrie_token_text(tok) }, tok.span)
        }
        if valkyrie_token_is_text(tok) {
            self.advance()
            return self.parse_text_expression(tok)
        }
        if valkyrie_token_is_character(tok) {
            self._builder.begin_node(StringLiteral)
            self.advance()
            self._builder.finish_node()
            return self.push_expression(StringLiteral { value: valkyrie_token_text(tok), quote: '\u0027', quote_prefix: "", template: false }, tok.span)
        }
        if valkyrie_token_is_byte(tok) {
            self._builder.begin_node(StringLiteral)
            self.advance()
            self._builder.finish_node()
            let char_expr: i32 = self.push_expression(StringLiteral { value: valkyrie_token_text(tok), quote: '\u0027', quote_prefix: "b", template: false }, tok.span)
            return self.push_expression(Cast { value: char_expr, ty: "u8" }, tok.span)
        }
        if valkyrie_token_is_identifier(tok) {
            if (valkyrie_token_text(tok) == "micro" || valkyrie_token_text(tok) == "mezzo" || valkyrie_token_text(tok) == "macro")
                && valkyrie_token_is_symbol(self.peek_at(1)) && valkyrie_token_text(self.peek_at(1)) == "(" {
                return self.parse_lambda_expression()
            }
            if valkyrie_token_text(tok) == "true" {
                self.advance()
                return self.push_expression(BoolLiteral { value: true }, tok.span)
            }
            if valkyrie_token_text(tok) == "false" {
                self.advance()
                return self.push_expression(BoolLiteral { value: false }, tok.span)
            }
            if valkyrie_token_text(tok) == "null" || valkyrie_token_text(tok) == "nil" {
                self.advance()
                return self.push_expression(NullLiteral, tok.span)
            }
            if valkyrie_token_text(tok) == "if" {
                return self.parse_if_expression()
            }
            if valkyrie_token_text(tok) == "match" {
                return self.parse_match_expression()
            }
            self._builder.begin_node(NameExpression)
            self.advance()
            let mut path: utf8 = valkyrie_token_text(tok)
            let mut path_form: ValkyrieFunctionForm = self.member_syntax(tok)
            let mut path_running: bool = true
            while path_running {
                if (self.is_symbol("::") || self.is_symbol("⸬")) && valkyrie_token_is_identifier(self.peek_at(1)) {
                    self.advance()
                    let seg: ValkyrieToken = self.current()
                    path_form = self.member_syntax(seg)
                    self.advance()
                    path = path ++ "::" ++ valkyrie_token_text(seg)
                    continue
                }
                if self.is_symbol(".") {
                    let mut lookahead: usize = 1
                    while valkyrie_token_is_identifier(self.peek_at(lookahead)) && self.is_symbol_at(lookahead + 1, ".") {
                        lookahead = lookahead + 2
                    }
                    if valkyrie_token_is_identifier(self.peek_at(lookahead)) && self.is_symbol_at(lookahead + 1, "::") {
                        self.advance()
                        let seg: ValkyrieToken = self.current()
                        path_form = self.member_syntax(seg)
                        self.advance()
                        path = path ++ "::" ++ valkyrie_token_text(seg)
                        continue
                    }
                }
                path_running = false
            }
            let mut applied_types: ArrayList<ValkyrieTypeAnnotation> = ArrayList::new(0)
            while !self._failed {
                if self.is_symbol("::") && (self.is_symbol_at(1, "<") || self.is_symbol_at(1, "⟨")) {
                    self.advance()
                }
                else if !self.has_bare_type_application() { break }
                let nodes: [i32] = self.parse_type_arguments()
                if self._failed {
                    self._builder.finish_node()
                    return -1
                }
                let qualified: bool = (self.is_symbol("::") || self.is_symbol("⸬")) && valkyrie_token_is_identifier(self.peek_at(1))
                if !qualified && !self.is_struct_literal_ahead() {
                    let mut arg_index: usize = 0
                    while arg_index < nodes.length() {
                        let node: i32 = nodes⁅arg_index⁆
                        applied_types.push(ValkyrieTypeAnnotation { text: self.render_type_syntax(node), syntax: node })
                        arg_index = arg_index + 1
                    }
                    break
                }
                let owner: i32 = self.push_type_syntax(TyApply { base: path, arguments: nodes }, tok.span.start, self.previous_stop())
                path = self.render_type_syntax(owner)
                if !qualified { break }
                while (self.is_symbol("::") || self.is_symbol("⸬")) && valkyrie_token_is_identifier(self.peek_at(1)) {
                    self.advance()
                    path = path ++ "::" ++ valkyrie_token_text(self.current())
                    path_form = self.member_syntax(self.current())
                    self.advance()
                }
            }
            if self.is_struct_literal_ahead() {
                self._builder.finish_node()
                return self.parse_struct_literal(path, tok.span.start)
            }
            let path_span: ValkyrieSpan = ValkyrieSpan { start: tok.span.start, stop: self.previous_stop() }
            self._builder.finish_node()
            return self.push_expression_form(Name { path: path, applied_types: applied_types.to_array() }, path_span, path_form)
        }
        if valkyrie_token_is_symbol(tok) {
            if valkyrie_token_text(tok) == "(" {
                return self.parse_parenthesized_expression(false)
            }
            if valkyrie_token_text(tok) == "[" {
                let open_tok: ValkyrieToken = self.current()
                self.advance()
                let mut elements: ArrayList<i32> = ArrayList::new(16)
                while !self._failed && !self.at_end() && !self.is_symbol("]") {
                    let element: i32 = self.parse_expression(0)
                    if self._failed {
                        return -1
                    }
                    elements.push(element)
                    if self.consume_symbol(",") {
                        continue
                    }
                    break
                }
                if !self.expect_symbol("]", "valkyrie.parse.array_close") {
                    return -1
                }
                let span: ValkyrieSpan = ValkyrieSpan { start: open_tok.span.start, stop: self.previous_stop() }
                return self.push_expression(ArrayLiteral { elements: elements.to_array() }, span)
            }
            if valkyrie_token_text(tok) == "§" {
                # Locale Space 引用：唯一规范形态为 `§valkyrie.parse.no_sources`，
                # 键段只以 `.` 分隔；可选参数列表按普通表达式解析，
                # 例如 `§valkyrie.typecheck.assignment_mismatch(expected, actual)`，
                # 不依赖 Name Space 或 Type Space。
                self.advance()
                if !valkyrie_token_is_identifier(self.current()) {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.locale_key", [])
                    return -1
                }
                let mut key: utf8 = valkyrie_token_text(self.current())
                self.advance()
                let mut running: bool = true
                while running {
                    if self.is_symbol(".") {
                        self.advance()
                        if !valkyrie_token_is_identifier(self.current()) {
                            self.fail_with_arguments(self.current(), "valkyrie.parse.locale_key_segment", [])
                            return -1
                        }
                        key = key ++ "." ++ valkyrie_token_text(self.current())
                        self.advance()
                        continue
                    }
                    running = false
                }
                let mut arguments: [i32] = []
                if self.consume_symbol("(") {
                    if !self.is_symbol(")") {
                        let mut running_args: bool = true
                        while running_args && !self._failed && !self.at_end() {
                            if self.is_symbol(")") {
                                break
                            }
                            let argument: i32 = self.parse_expression(0)
                            if self._failed {
                                return -1
                            }
                            arguments = valkyrie_push(arguments, argument)
                            if self.consume_symbol(",") {
                                continue
                            }
                            break
                        }
                    }
                    if !self.expect_symbol(")", "valkyrie.parse.locale_close_paren") {
                        return -1
                    }
                }
                let span: ValkyrieSpan = ValkyrieSpan { start: tok.span.start, stop: self.previous_stop() }
                return self.push_expression(LocaleRef { key: key, arguments: arguments }, span)
            }
            if valkyrie_token_text(tok) == "\{" {
                # 表达式位置的 `{` 只按对象文法解析（`{}` / `{ value: x }`），
                # 不再回退成语句块；语句块只属于 if / 循环 / match / 函数体等语法位置。
                return self.parse_struct_literal("", tok.span.start)
            }
        }
        self.fail_with_arguments(tok, "valkyrie.parse.expression_expected", [])
        self._builder.missing_leaf("valkyrie.parse.expression_expected")
        return -1
    }

    micro parse_lambda_expression(mut self) -> i32 {
        let kw: ValkyrieToken = self.current()
        self.advance()
        if !self.expect_symbol("(", "valkyrie.parse.lambda_param_open") {
            return -1
        }
        let mut params: ArrayList<ValkyrieParameter> = ArrayList::new(4)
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
                let p_name: ValkyrieToken = self.current()
                if !valkyrie_token_is_identifier(p_name) {
                    self.fail_with_arguments(p_name, "valkyrie.parse.lambda_param", [])
                    return -1
                }
                let p_start: usize = p_name.span.start
                self.advance()
                let mut p_ty: utf8 = ""
                let mut p_ty_syntax: i32 = -1
                if self.consume_symbol(":") {
                    let annotation: ValkyrieTypeAnnotation = self.parse_type_annotation(true)
                    p_ty = annotation.text
                    p_ty_syntax = annotation.syntax
                }
                params.push(ValkyrieParameter {
                    name: IdentifierNode { name: valkyrie_token_text(p_name), span: p_name.span },
                    ty: p_ty,
                    ty_syntax: p_ty_syntax,
                    is_mutable: is_mut,
                    is_self: false,
                    default_text: "",
                    span: ValkyrieSpan { start: p_start, stop: self.previous_stop() }
                })
                if self.consume_symbol(",") {
                    continue
                }
                if self.is_symbol(")") {
                    running = false
                    continue
                }
                self.fail_with_arguments(self.current(), "valkyrie.parse.lambda_param_separator", [])
                return -1
            }
        }
        if !self.expect_symbol(")", "valkyrie.parse.lambda_param_close") {
            return -1
        }
        let mut return_type: utf8 = ""
        let mut return_type_syntax: i32 = -1
        if self.consume_symbol("->") || self.consume_symbol(":") {
            let annotation: ValkyrieTypeAnnotation = self.parse_type_annotation(true)
            return_type = annotation.text
            return_type_syntax = annotation.syntax
            if return_type.length() == 0 && !self._failed {
                self.fail_with_arguments(self.current(), "valkyrie.parse.lambda_return_type", [])
                return -1
            }
        }
        if !self.expect_symbol("\{", "valkyrie.parse.lambda_body_open") {
            return -1
        }
        let body_block: i32 = self.parse_block_after_open(ValueBlock)
        if self._failed {
            return -1
        }
        let function_index: i32 = self._functions.length() as i32
        self._functions.push(ValkyrieFunction {
            name: IdentifierNode { name: "", span: kw.span },
            keyword: valkyrie_token_text(kw),
            form: Ordinary,
            owner_type: self._lambda_owner_type,
            namespace_path: self._namespace,
            type_parameters: self._lambda_type_parameters,
            parameters: params.to_array(),
            return_type: return_type,
            return_type_syntax: return_type_syntax,
            bounds: [],
            has_body: true,
            body_block: body_block,
            attributes: [],
            is_private: true,
            is_lambda: true,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        return self.push_expression(Lambda { function_index: function_index }, span)
    }

    micro parse_if_expression(mut self) -> i32 {
        let kw: ValkyrieToken = self.current()
        self.advance()
        let condition: i32 = self.parse_expression(0)
        if self._failed {
            return -1
        }
        let then_block: i32 = self.parse_block(ValueBlock)
        if self._failed {
            return -1
        }
        let mut has_else: bool = false
        let mut else_block: i32 = -1
        if self.is_word("else") && self.peek_is_block_or_if() {
            self.advance()
            has_else = true
            if self.is_word("if") {
                let nested: i32 = self.parse_if_expression()
                if self._failed {
                    return -1
                }
                let span: ValkyrieSpan = self.expression_span(nested)
                else_block = self.push_block(ValkyrieBlock {
                    statements: [],
                    has_tail: true,
                    tail: nested,
                    span: span
                })
            }
            else {
                else_block = self.parse_block(ValueBlock)
                if self._failed {
                    return -1
                }
            }
        }
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        return self.push_expression(IfExpr {
            condition: condition,
            then_block: then_block,
            has_else: has_else,
            else_block: else_block
        }, span)
    }

    # 模式与表达式/声明复用同一规则图与有效通道；这里只在当前游标上识别模式，
    # 不另建文法、树或退出码。
    micro parse_pattern(mut self) -> i32 {
        let first: ValkyrieToken = self.current()
        let mut pattern_kind: ValkyriePatternKind = VariantName
        let mut bindings: [utf8] = []
        let mut fields: [utf8] = []

        if valkyrie_token_is_integer(first) || valkyrie_token_is_float(first)
            || valkyrie_token_is_text(first) || valkyrie_token_is_character(first)
            || valkyrie_token_is_byte(first) {
            pattern_kind = Literal
        }
        else if valkyrie_token_is_identifier(first) {
            let word: utf8 = valkyrie_token_text(first)
            if word == "_" {
                pattern_kind = Wildcard
            }
            else if word == "true" || word == "false" {
                pattern_kind = Literal
            }
            else if self.is_symbol_at(1, "(") {
                pattern_kind = VariantPositional
                let parsed: ValkyriePatternBindings = self.parse_pattern_bindings("(", ")")
                bindings = parsed.bindings
                fields = parsed.fields
            }
            else if self.is_symbol_at(1, "\{") {
                pattern_kind = VariantRecord
                let parsed: ValkyriePatternBindings = self.parse_pattern_bindings("\{", "\}")
                bindings = parsed.bindings
                fields = parsed.fields
            }
            else {
                pattern_kind = VariantName
            }
        }
        else {
            self.fail_with_arguments(first, "valkyrie.parse.pattern_start", [])
            return -1
        }

        let mut pattern_text: utf8 = valkyrie_token_text(first)
        if pattern_kind == Literal {
            match valkyrie_parse_quote_capture(pattern_text, first.span.start) {
                case Some(_):
                    match valkyrie_decode_quoted_token(pattern_text, first.span.start) {
                        case Fine(decoded):
                            pattern_text = decoded
                        case Fail(diagnostic):
                            self.fail_parse_diagnostic(diagnostic)
                            return -1
                    }
                case None:
                    ()
            }
        }

        let pattern: ValkyriePattern = ValkyriePattern {
            kind: pattern_kind,
            token_kind: first.kind,
            text: pattern_text,
            bindings: bindings,
            binding_fields: fields,
            span: ValkyrieSpan { start: first.span.start, stop: self.previous_stop() }
        }
        let index: i32 = self._patterns.length() as i32
        self._patterns.push(pattern)
        return index
    }

    micro parse_pattern_bindings(mut self, open: utf8, close: utf8) -> ValkyriePatternBindings {
        let mut bindings: [utf8] = []
        let mut fields: [utf8] = []
        if !self.consume_symbol(open) {
            return ValkyriePatternBindings { bindings: bindings, fields: fields }
        }
        let mut running: bool = true
        while running && !self._failed && !self.at_end() {
            if self.consume_symbol(close) {
                running = false
                continue
            }
            let name: utf8;
            let field: utf8;
            let first: ValkyrieToken = self.current()
            if !valkyrie_token_is_identifier(first) {
                self.fail_with_arguments(first, "valkyrie.parse.pattern_binding", [])
                return ValkyriePatternBindings { bindings: bindings, fields: fields }
            }
            self.advance()
            if self.consume_symbol(":") {
                field = valkyrie_token_text(first)
                let second: ValkyrieToken = self.current()
                if !valkyrie_token_is_identifier(second) {
                    self.fail_with_arguments(second, "valkyrie.parse.pattern_binding", [])
                    return ValkyriePatternBindings { bindings: bindings, fields: fields }
                }
                name = valkyrie_token_text(second)
                self.advance()
            }
            else {
                name = valkyrie_token_text(first)
                field = name
            }
            bindings = valkyrie_push(bindings, name)
            fields = valkyrie_push(fields, field)
            if !self.consume_symbol(",") {
                if self.is_symbol(close) {
                    self.advance()
                    running = false
                }
                else {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.pattern_separator", [])
                    return ValkyriePatternBindings { bindings: bindings, fields: fields }
                }
            }
        }
        return ValkyriePatternBindings { bindings: bindings, fields: fields }
    }

    micro parse_match_expression(mut self) -> i32 {
        let kw: ValkyrieToken = self.current()
        self.advance()
        let scrutinee: i32 = self.parse_expression(0)
        if self._failed {
            return -1
        }
        if !self.expect_symbol("\{", "valkyrie.parse.match_open") {
            return -1
        }
        let mut arms: ArrayList<i32> = ArrayList::new(8)
        let mut running: bool = true
        while running && !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                running = false
            }
            else if self.is_word("else") || self.is_default_arm_keyword(0) {
                let else_tok: ValkyrieToken = self.current()
                self.advance()
                if !self.expect_symbol(":", "valkyrie.parse.match_else_colon") {
                    return -1
                }
                let body: i32 = self.parse_match_arm_body(else_tok.span.start)
                if self._failed {
                    return -1
                }
                let arm_id: i32 = self._match_arms.length() as i32
                let arm: ValkyrieMatchArm = ValkyrieMatchArm {
                    pattern: -1,
                    guard: -1,
                    body: body,
                    span: ValkyrieSpan { start: else_tok.span.start, stop: self.previous_stop() }
                }
                self._match_arms.push(arm)
                arms.push(arm_id)
            }
            else if self.is_word("case") {
                let case_tok: ValkyrieToken = self.current()
                self.advance()
                # 多模式分支 `case A | B | C:` 在解析期脱敏为共享同一主体的多个分支，
                # 与 Rust 种子接受能力对齐；绑定一致性由逐分支检查自然保证。
                let mut pattern_ids: ArrayList<i32> = ArrayList::new(4)
                let first_pattern: i32 = self.parse_pattern()
                if self._failed {
                    return -1
                }
                pattern_ids.push(first_pattern)
                while self.is_symbol("|") {
                    self.advance()
                    let next_pattern: i32 = self.parse_pattern()
                    if self._failed {
                        return -1
                    }
                    pattern_ids.push(next_pattern)
                }
                let mut guard: i32 = -1
                if self.is_word("if") {
                    self.advance()
                    guard = self.parse_expression(0)
                    if self._failed {
                        return -1
                    }
                }
                if !self.expect_symbol(":", "valkyrie.parse.match_case_colon") {
                    return -1
                }
                let body: i32 = self.parse_match_arm_body(case_tok.span.start)
                if self._failed {
                    return -1
                }
                let mut pattern_pos: usize = 0
                while pattern_pos < pattern_ids.length() {
                    let arm_id: i32 = self._match_arms.length() as i32
                    let arm: ValkyrieMatchArm = ValkyrieMatchArm {
                        pattern: pattern_ids⁅pattern_pos⁆,
                        guard: guard,
                        body: body,
                        span: ValkyrieSpan { start: case_tok.span.start, stop: self.previous_stop() }
                    }
                    self._match_arms.push(arm)
                    arms.push(arm_id)
                    pattern_pos = pattern_pos + 1
                }
            }
            else {
                let tok: ValkyrieToken = self.current()
                self.fail_with_arguments(tok, "valkyrie.parse.match_body", [])
                return -1
            }
        }
        if self._failed {
            return -1
        }
        if !self.expect_symbol("\}", "valkyrie.parse.match_close") {
            return -1
        }
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        return self.push_expression(MatchExpr { scrutinee: scrutinee, arms: arms.to_array() }, span)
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
    micro parse_match_arm_body(mut self, start: usize) -> i32 {
        if self.is_symbol("\{") && !self.is_object_literal_ahead() {
            self.fail_with_arguments(self.current(), "valkyrie.parse.match", [])
            return -1
        }
        self._builder.begin_node(Block)
        let mut stmt_ids: ArrayList<i32> = ArrayList::new(16)
        let mut has_tail: bool = false
        let mut tail: i32 = -1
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
                    return -1
                }
                continue
            }
            if self.is_word("let") {
                let stmt_id: i32 = self.parse_let_statement()
                if stmt_id >= 0 {
                    stmt_ids.push(stmt_id)
                }
                continue
            }
            if self.is_word("return") {
                let stmt_id: i32 = self.parse_return_statement()
                if stmt_id >= 0 {
                    stmt_ids.push(stmt_id)
                }
                continue
            }
            if self.is_word("if") && !self.if_construct_is_tail(true) {
                let stmt_id: i32 = self.parse_if_statement()
                if stmt_id >= 0 {
                    stmt_ids.push(stmt_id)
                }
                continue
            }
            if self.is_word("while") {
                let stmt_id: i32 = self.parse_while_statement()
                if stmt_id >= 0 {
                    stmt_ids.push(stmt_id)
                }
                continue
            }
            if self.is_word("break") {
                let tok: ValkyrieToken = self.current()
                self.advance()
                self.consume_symbol(";")
                stmt_ids.push(self.push_statement(Break, tok.span))
                continue
            }
            if self.is_word("continue") {
                let tok: ValkyrieToken = self.current()
                self.advance()
                self.consume_symbol(";")
                stmt_ids.push(self.push_statement(Continue, tok.span))
                continue
            }
            if valkyrie_token_is_raise_keyword(self.current()) {
                let sid: i32 = self.parse_raise_statement()
                if self._failed {
                    return -1
                }
                stmt_ids.push(sid)
                continue
            }
            let stmt_start_tok: ValkyrieToken = self.current()
            let lhs: i32 = self.parse_expression(0)
            if self._failed {
                return -1
            }
            if self.is_assignment_operator() {
                self.wrap_node(AssignmentStatement)
                let op_tok: ValkyrieToken = self.current()
                self.advance()
                let rhs: i32 = self.parse_expression(0)
                if self._failed {
                    self._builder.finish_node()
                    return -1
                }
                let span: ValkyrieSpan = ValkyrieSpan {
                    start: stmt_start_tok.span.start,
                    stop: self.previous_stop()
                }
                self.consume_symbol(";")
                self._builder.finish_node()
                let sid: i32 = self.push_assignment(lhs, op_tok, rhs, span)
                stmt_ids.push(sid)
                continue
            }
            self.wrap_node(ExpressionStatement)
            if self.consume_symbol(";") {
                let span: ValkyrieSpan = ValkyrieSpan { start: stmt_start_tok.span.start, stop: self.previous_stop() }
                let sid: i32 = self.push_statement(Expr { expr: lhs }, span)
                stmt_ids.push(sid)
                self._builder.finish_node()
                continue
            }
            if self.at_arm_boundary(0) {
                self._builder.finish_node()
                tail = lhs
                has_tail = true
                continue
            }
            let span: ValkyrieSpan = ValkyrieSpan { start: stmt_start_tok.span.start, stop: self.previous_stop() }
            let sid: i32 = self.push_statement(Expr { expr: lhs }, span)
            stmt_ids.push(sid)
            self._builder.finish_node()
        }
        if self._failed {
            self._builder.finish_node()
            return -1
        }
        self._builder.finish_node()
        let block_span: ValkyrieSpan = ValkyrieSpan { start: start, stop: self.previous_stop() }
        let block_id: i32 = self.push_block(ValkyrieBlock {
            statements: stmt_ids.to_array(),
            has_tail: has_tail,
            tail: tail,
            span: block_span
        })
        return self.push_expression(BlockExpr { block: block_id }, block_span)
    }
}

micro valkyrie_attach_path(diagnostic: ValkyrieDiagnostic, path: utf8) -> ValkyrieDiagnostic {
    return valkyrie_diagnostic_with_path(diagnostic, path)
}

micro parse_valkyrie_document(path: utf8, source: TextSource) -> ValkyrieDocumentParseResult {
    let lexed: ValkyrieLexResult = lex_valkyrie_lossless(source)
    let mut parser: ValkyrieParser = ValkyrieParser::new_with_source(path, source, lexed)
    let module: ValkyrieModule = parser.parse_module()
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
        case None: new_syntax_tree_for(new_syntax_node(File, 0, [new_syntax_missing(0, "valkyrie.parse.empty")]), source)
    }
    let document: ValkyrieParsedDocument = ValkyrieParsedDocument {
        module: module,
        diagnostics: diagnostics.to_array(),
        cst: cst,
        source: source
    }
    if diagnostics.length() == 0 {
        return Fine(document)
    }
    return Partial(document)
}
