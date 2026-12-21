namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.data.parser::{Grammar, MemoTable, ParseRunResult, ParseToken, run_parser_from};

# Valkyrie 递归下降解析器。
# 语法树使用模块级索引数组（表达式/语句/块）；解析失败立即停止并携带位置，
# 不产生“带错误但看起来成功”的树。


imply ValkyrieParser {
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
                self.fail_with_arguments(tok, "valkyrie.parse.generic_param", [])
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
            self.fail_with_arguments(self.current(), "valkyrie.parse.generic_separator", [])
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
        let mut last_stop: usize = 0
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
                last_stop = tok.span.stop
                consumed_any = true
                self.advance()
                continue
            }
            if val_token_is_symbol(tok) {
                let symbol_text: utf8 = tok.text
                if symbol_text == "<" || symbol_text == "⟨" {
                    # 只有紧邻类型名的尖括号才是泛型实参；空白后的 `<` 属于比较运算。
                    if depth == 0 && tok.span.start != last_stop {
                        break
                    }
                    depth = depth + 1
                }
                else if symbol_text == "(" || symbol_text == "[" {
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
            last_stop = tok.span.stop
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
            self.fail_with_arguments(name_tok, "valkyrie.parse.function_name", [])
            return
        }
        self.advance()
        let type_params: [utf8] = self.parse_type_parameters()
        if self._failed {
            return
        }
        if !self.expect_symbol("(", "valkyrie.parse.function_param_open") {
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
                    self.fail_with_arguments(p_name, "valkyrie.parse.function_param", [])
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
                        self.fail_with_arguments(self.current(), "valkyrie.parse.function_default_expr", [])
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
                self.fail_with_arguments(self.current(), "valkyrie.parse.function_param_separator", [])
                return
            }
        }
        if !self.expect_symbol(")", "valkyrie.parse.function_param_close") {
            return
        }

        let mut return_type: utf8 = "unit"
        if self.consume_symbol("->") || self.consume_symbol(":") {
            return_type = self.collect_type_text(true)
            if return_type.length() == 0 && !self._failed {
                self.fail_with_arguments(self.current(), "valkyrie.parse.function_return_type", [])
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
            if !self.expect_symbol("\{", "valkyrie.parse.function_body_open") {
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
            self.fail_with_arguments(name_tok, "valkyrie.parse.structure_name", [])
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
                    self.fail_with_arguments(self.current(), "valkyrie.parse.structure_positional_type", [])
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
            if !self.expect_symbol(")", "valkyrie.parse.positional_struct_close") {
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
                    self.parse_function_declaration(member_attrs, false, owner_text, val_attributes_allow_bodyless(member_attrs))
                    continue
                }
                if val_token_is_identifier(self.current()) && val_token_is_symbol(self.peek_at(1)) && self.peek_at(1).text == "(" {
                    self.parse_function_declaration(member_attrs, false, owner_text, false)
                    continue
                }
                let f_name: ValToken = self.current()
                if !val_token_is_identifier(f_name) {
                    self.fail_with_arguments(f_name, "valkyrie.parse.structure_member", [])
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
                self.fail_with_arguments(self.current(), "valkyrie.parse.structure_close", [])
                return
            }
        }
        else {
            self.fail_with_arguments(self.current(), "valkyrie.parse.structure_body", [])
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
