namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.collection::{ArrayList};

# Valkyrie 递归下降解析器。
# 语法树使用模块级索引数组（表达式/语句/块）；解析失败立即停止并携带位置，
# 不产生“带错误但看起来成功”的树。


imply ValkyrieParser {
    # ── 类型与声明辅助 ──────────────────────────────────────────

    micro parse_type_parameters(mut self, mut bounds: ArrayList<ValkyrieTypeBound>) -> [utf8] {
        let mut params: [utf8] = []
        if !self.is_symbol("<") && !self.is_symbol("⟨") {
            return params
        }
        let open_text: utf8 = valkyrie_token_text(self.current())
        let close_text: utf8 = if open_text == "<" { ">" } else { "⟩" }
        self.advance()
        while !self._failed && !self.at_end() {
            if self.is_symbol(close_text) {
                self.advance()
                return params
            }
            let tok: ValkyrieToken = self.current()
            if !valkyrie_token_is_identifier(tok) {
                self.fail_with_arguments(tok, "valkyrie.parse.generic_param", [])
                return params
            }
            params = valkyrie_push(params, valkyrie_token_text(tok))
            self.advance()
            if self.consume_symbol(":") { self.parse_parameter_bounds(tok, bounds) }
            if self.consume_symbol(",") {
                continue
            }
            if self.consume_symbol(close_text) {
                return params
            }
            self.fail_with_arguments(self.current(), "valkyrie.parse.generic_separator", [])
            return params
        }
        if !self._failed { self.fail_with_arguments(self.current(), "valkyrie.parse.generic_separator", []) }
        return params
    }

    micro parse_bound_arguments(mut self) -> [ValkyrieBoundArgument] {
        if !self.is_symbol("<") && !self.is_symbol("⟨") { return [] }
        let close: utf8 = if self.is_symbol("<") { ">" } else { "⟩" }
        self.advance()
        let mut arguments: ArrayList<ValkyrieBoundArgument> = ArrayList::new(2)
        while !self._failed && !self.at_end() {
            let first: ValkyrieToken = self.current()
            let next: ValkyrieToken = self.peek_at(1)
            let mut label: utf8 = ""
            if valkyrie_token_is_identifier(first) && valkyrie_token_is_symbol(next) && valkyrie_token_text(next) == "=" {
                label = valkyrie_token_text(first)
                self.advance()
                self.advance()
            }
            let ty: ValkyrieTypeAnnotation = self.parse_type_annotation(false)
            if ty.syntax < 0 {
                self.fail_with_arguments(self.current(), "valkyrie.parse.path", [])
                return []
            }
            arguments.push(ValkyrieBoundArgument {
                label: label, ty: ty.text, span: ValkyrieSpan { start: first.span.start, stop: self.previous_stop() }
            })
            if self.consume_symbol(close) { return arguments.to_array() }
            if !self.consume_symbol(",") { break }
        }
        self.fail_with_arguments(self.current(), "valkyrie.parse.generic_separator", [])
        return []
    }

    micro parse_parameter_bounds(mut self, param: ValkyrieToken, mut bounds: ArrayList<ValkyrieTypeBound>) -> unit {
        while !self._failed {
            let start: usize = self.current().span.start
            let path: utf8 = self.parse_path_text()
            if self._failed { return }
            let arguments: [ValkyrieBoundArgument] = self.parse_bound_arguments()
            if self._failed { return }
            bounds.push(ValkyrieTypeBound {
                parameter: valkyrie_token_text(param), trait_name: path, arguments: arguments,
                span: ValkyrieSpan { start: start, stop: self.previous_stop() }
            })
            if !self.consume_symbol("&") && !self.consume_symbol("+") { break }
        }
    }

    micro parse_where_bounds(mut self, mut bounds: ArrayList<ValkyrieTypeBound>) -> unit {
        if self._failed || !self.is_word("where") { return }
        self.advance()
        while !self._failed {
            let param: ValkyrieToken = self.current()
            if !valkyrie_token_is_identifier(param) {
                self.fail_with_arguments(param, "valkyrie.parse.generic_param", [])
                return
            }
            self.advance()
            if !self.expect_symbol(":", "valkyrie.parse.bound_colon") { return }
            self.parse_parameter_bounds(param, bounds)
            if !self.consume_symbol(",") { break }
            if self.is_symbol("\{") { break }
        }
    }

    micro parse_function_declaration(mut self, attrs: [ValkyrieAttribute], is_private: bool, owner_type: utf8, allow_bodyless: bool) -> unit {
        let macro_definition: bool = self.is_word("macro")
        if macro_definition {
            self._builder.begin_node(MacroDefinition)
        }
        self._builder.begin_node(Function)
        let kw: ValkyrieToken = self.current()
        let mut keyword: utf8 = valkyrie_token_text(kw)
        let mut name_tok: ValkyrieToken = kw
        let bare_method: bool = valkyrie_token_is_identifier(kw) && valkyrie_token_is_symbol(self.peek_at(1)) && valkyrie_token_text(self.peek_at(1)) == "("
        if bare_method {
            keyword = "micro"
        }
        else {
            self.advance()
            if macro_definition && self.is_symbol("@") {
                self.advance()
            }
            name_tok = self.current()
        }
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.function_name", [])
            return
        }
        self.advance()
        let mut bounds: ArrayList<ValkyrieTypeBound> = ArrayList::new(0)
        let type_params: [utf8] = self.parse_type_parameters(bounds)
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
                if self.is_word("macro") {
                    self.advance()
                }
                if self.is_word("mut") {
                    is_mut = true
                    self.advance()
                }
                let p_name: ValkyrieToken = self.current()
                if !valkyrie_token_is_identifier(p_name) {
                    self.fail_with_arguments(p_name, "valkyrie.parse.function_param", [])
                    return
                }
                let p_start: usize = p_name.span.start
                self.advance()
                let is_self: bool = valkyrie_token_text(p_name) == "self"
                let mut p_ty: utf8 = ""
                let mut p_ty_syntax: i32 = -1
                if self.consume_symbol(":") {
                    let annotation: ValkyrieTypeAnnotation = self.parse_type_annotation(true)
                    p_ty = annotation.text
                    p_ty_syntax = annotation.syntax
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
                params = valkyrie_push(params, ValkyrieParameter {
                    name: IdentifierNode { name: valkyrie_token_text(p_name), span: p_name.span },
                    ty: p_ty,
                    ty_syntax: p_ty_syntax,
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
        let mut return_type_syntax: i32 = -1
        if self.consume_symbol("->") || self.consume_symbol(":") {
            let annotation: ValkyrieTypeAnnotation = self.parse_type_annotation(true)
            return_type = annotation.text
            return_type_syntax = annotation.syntax
            if return_type.length() == 0 && !self._failed {
                self.fail_with_arguments(self.current(), "valkyrie.parse.function_return_type", [])
                return
            }
        }
        if self._failed {
            return
        }
        self.parse_where_bounds(bounds)
        if self._failed { return }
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
            body_block = self.parse_block_after_open(ValueBlock)
            self._lambda_owner_type = saved_owner_type
            self._lambda_type_parameters = saved_type_parameters
            if self._failed {
                return
            }
        }
        self._builder.finish_node()
        if macro_definition {
            self._builder.finish_node()
        }
        self._functions.push(ValkyrieFunction {
            name: IdentifierNode { name: valkyrie_token_text(name_tok), span: name_tok.span },
            keyword: keyword,
            form: valkyrie_function_form_from_keyword(keyword),
            owner_type: owner_type,
            namespace_path: self._namespace,
            type_parameters: type_params,
            parameters: params,
            return_type: return_type,
            return_type_syntax: return_type_syntax,
            bounds: bounds.to_array(),
            has_body: has_body,
            body_block: body_block,
            attributes: attrs,
            is_private: is_private,
            is_lambda: false,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    micro parse_structure_declaration(mut self, attrs: [ValkyrieAttribute], is_class: bool, is_private: bool) -> unit {
        let kw: ValkyrieToken = self.current()
        self.advance()
        let name_tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.structure_name", [])
            return
        }
        self.advance()
        let mut bounds: ArrayList<ValkyrieTypeBound> = ArrayList::new(0)
        let type_params: [utf8] = self.parse_type_parameters(bounds)
        self.parse_where_bounds(bounds)
        if self._failed {
            return
        }
        let mut fields: [ValkyrieField] = []
        if self.consume_symbol("(") {
            let mut index: usize = 0
            while !self._failed && !self.at_end() && !self.is_symbol(")") {
                let field_start: usize = self.current().span.start
                let annotation: ValkyrieTypeAnnotation = self.parse_type_annotation(false)
                let ty: utf8 = annotation.text
                if ty.length() == 0 && !self._failed {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.structure_positional_type", [])
                    return
                }
                fields = valkyrie_push(fields, ValkyrieField {
                    name: "_{index}",
                    ty: ty,
                    ty_syntax: annotation.syntax,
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
                let mut owner_text: utf8 = valkyrie_token_text(name_tok)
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
                    self.parse_function_declaration(member_attrs, false, owner_text, true)
                    continue
                }
                if valkyrie_token_is_identifier(self.current()) && valkyrie_token_is_symbol(self.peek_at(1)) && valkyrie_token_text(self.peek_at(1)) == "(" {
                    self.parse_function_declaration(member_attrs, false, owner_text, false)
                    continue
                }
                let f_name: ValkyrieToken = self.current()
                if !valkyrie_token_is_identifier(f_name) {
                    self.fail_with_arguments(f_name, "valkyrie.parse.structure_member", [])
                    return
                }
                self.advance()
                let mut f_ty: utf8 = ""
                let mut f_ty_syntax: i32 = -1
                if self.consume_symbol(":") {
                    let annotation: ValkyrieTypeAnnotation = self.parse_type_annotation(true)
                    f_ty = annotation.text
                    f_ty_syntax = annotation.syntax
                }
                if self.consume_symbol("=") {
                    let ignored: i32 = self.parse_expression(0)
                    if self._failed {
                        return
                    }
                }
                self.consume_symbol(",")
                self.consume_symbol(";")
                fields = valkyrie_push(fields, ValkyrieField {
                    name: valkyrie_token_text(f_name),
                    ty: f_ty,
                    ty_syntax: f_ty_syntax,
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
            is_alias: false,
            is_private: is_private,
            name: IdentifierNode { name: valkyrie_token_text(name_tok), span: name_tok.span },
            namespace_path: self._namespace,
            type_parameters: type_params,
            bounds: bounds.to_array(),
            fields: fields,
            is_class: is_class,
            attributes: attrs,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }
}
