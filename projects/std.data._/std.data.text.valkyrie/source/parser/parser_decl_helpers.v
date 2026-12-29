namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.collection::{ArrayList};

# Valkyrie 递归下降解析器：声明与泛型约束部分只发 CST 事件，不持有 AST。

imply ValkyrieParser {
    # ── 类型与声明辅助 ──────────────────────────────────────────

    # 泛型形参表：`<T: Bound, U>` 产出 TypeParameters > TypeParameter(+BoundsClause)。
    micro parse_type_parameters(mut self) -> unit {
        if !self.is_symbol("<") && !self.is_symbol("⟨") {
            return
        }
        self._builder.begin_node(TypeParameters)
        let open_text: utf8 = valkyrie_token_text(self.current())
        let close_text: utf8 = if open_text == "<" { ">" } else { "⟩" }
        self.advance()
        while !self._failed && !self.at_end() {
            if self.is_symbol(close_text) {
                self.advance()
                self._builder.finish_node()
                return
            }
            let tok: ValkyrieToken = self.current()
            if !valkyrie_token_is_identifier(tok) {
                self.fail_with_arguments(tok, "valkyrie.parse.generic_param", [])
                return
            }
            self._builder.begin_node(TypeParameter)
            self.advance()
            if self.is_symbol(":") {
                self._builder.begin_node(BoundsClause)
                self.advance()
                self.parse_parameter_bounds()
                if self._failed {
                    return
                }
                self._builder.finish_node()
            }
            self._builder.finish_node()
            if self.consume_symbol(",") {
                continue
            }
            if self.is_symbol(close_text) {
                self.advance()
                self._builder.finish_node()
                return
            }
            self.fail_with_arguments(self.current(), "valkyrie.parse.generic_separator", [])
            return
        }
        if !self._failed {
            self.fail_with_arguments(self.current(), "valkyrie.parse.generic_separator", [])
        }
    }

    # 约束实参列表：`<T, label = Type>` 产出 BoundArguments > BoundArgument。
    micro parse_bound_arguments(mut self) -> unit {
        if !self.is_symbol("<") && !self.is_symbol("⟨") {
            return
        }
        self._builder.begin_node(BoundArguments)
        let close: utf8 = if self.is_symbol("<") { ">" } else { "⟩" }
        self.advance()
        while !self._failed && !self.at_end() {
            let first: ValkyrieToken = self.current()
            let next: ValkyrieToken = self.peek_at(1)
            let labeled: bool = valkyrie_token_is_identifier(first) && valkyrie_token_is_symbol(next) && valkyrie_token_text(next) == "="
            self._builder.begin_node(BoundArgument)
            if labeled {
                self.advance()
                self.advance()
            }
            if !self.parse_type_annotation(false) {
                self.fail_with_arguments(self.current(), "valkyrie.parse.path", [])
                return
            }
            self._builder.finish_node()
            if self.consume_symbol(close) {
                self._builder.finish_node()
                return
            }
            if !self.consume_symbol(",") {
                break
            }
        }
        self.fail_with_arguments(self.current(), "valkyrie.parse.generic_separator", [])
    }

    # 单个形参的约束列表（`&` / `+` 分隔），逐个产出 TypeBound 节点。
    micro parse_parameter_bounds(mut self) -> unit {
        while !self._failed {
            self._builder.begin_node(TypeBound)
            self.parse_path_text()
            if self._failed {
                return
            }
            self.parse_bound_arguments()
            if self._failed {
                return
            }
            self._builder.finish_node()
            if !self.consume_symbol("&") && !self.consume_symbol("+") {
                break
            }
        }
    }

    # where 约束：`where T: A, U: B` 产出 WhereClause > WherePredicate。
    micro parse_where_bounds(mut self) -> unit {
        if self._failed || !self.is_word("where") {
            return
        }
        self._builder.begin_node(WhereClause)
        self.advance()
        while !self._failed {
            let param: ValkyrieToken = self.current()
            if !valkyrie_token_is_identifier(param) {
                self.fail_with_arguments(param, "valkyrie.parse.generic_param", [])
                return
            }
            self._builder.begin_node(WherePredicate)
            self.advance()
            if !self.expect_symbol(":", "valkyrie.parse.bound_colon") {
                return
            }
            self.parse_parameter_bounds()
            if self._failed {
                return
            }
            self._builder.finish_node()
            if !self.consume_symbol(",") {
                break
            }
            if self.is_symbol("\{") {
                break
            }
        }
        self._builder.finish_node()
    }

    micro parse_function_declaration(mut self, allow_bodyless: bool) -> unit {
        let macro_definition: bool = self.is_word("macro")
        if macro_definition {
            self._builder.begin_node(MacroDefinition)
        }
        self._builder.begin_node(Function)
        let kw: ValkyrieToken = self.current()
        let bare_method: bool = valkyrie_token_is_identifier(kw) && valkyrie_token_is_symbol(self.peek_at(1)) && valkyrie_token_text(self.peek_at(1)) == "("
        let mut name_tok: ValkyrieToken = kw
        if !bare_method {
            self._builder.begin_node(FunctionKeyword)
            self.advance()
            if macro_definition && self.is_symbol("@") {
                self.advance()
            }
            self._builder.finish_node()
            name_tok = self.current()
        }
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.function_name", [])
            return
        }
        self._builder.begin_node(FunctionName)
        self.advance()
        self._builder.finish_node()
        self.parse_type_parameters()
        if self._failed {
            return
        }
        self._builder.begin_node(ParameterList)
        if !self.expect_symbol("(", "valkyrie.parse.function_param_open") {
            return
        }

        if !self.is_symbol(")") {
            let mut running: bool = true
            while running && !self._failed && !self.at_end() {
                if self.is_symbol(")") {
                    break
                }
                self._builder.begin_node(Parameter)
                if self.is_word("macro") {
                    self.advance()
                }
                if self.is_word("mut") {
                    self.advance()
                }
                let p_name: ValkyrieToken = self.current()
                if !valkyrie_token_is_identifier(p_name) {
                    self.fail_with_arguments(p_name, "valkyrie.parse.function_param", [])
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
                if self.consume_symbol("=") {
                    let before_cursor: usize = self._cursor
                    self.parse_expression(0)
                    if self._failed {
                        return
                    }
                    if self._cursor == before_cursor {
                        self.fail_with_arguments(self.current(), "valkyrie.parse.function_default_expr", [])
                        return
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
                self.fail_with_arguments(self.current(), "valkyrie.parse.function_param_separator", [])
                return
            }
        }
        if !self.expect_symbol(")", "valkyrie.parse.function_param_close") {
            return
        }
        self._builder.finish_node()

        if self.consume_symbol("->") || self.consume_symbol(":") {
            let typed: bool = self.parse_type_annotation(true)
            if typed {
                self.wrap_node(ReturnType)
            }
            if !typed && !self._failed {
                self.fail_with_arguments(self.current(), "valkyrie.parse.function_return_type", [])
                return
            }
        }
        if self._failed {
            return
        }
        self.parse_where_bounds()
        if self._failed {
            return
        }
        if allow_bodyless && !self.is_symbol("\{") {
            self.consume_symbol(";")
        }
        else {
            self._builder.begin_node(Block)
            if !self.expect_symbol("\{", "valkyrie.parse.function_body_open") {
                return
            }
            self.parse_block_body(ValueBlock)
            if self._failed {
                return
            }
        }
        self._builder.finish_node()
        if macro_definition {
            self._builder.finish_node()
        }
    }

    micro parse_structure_declaration(mut self, is_class: bool) -> unit {
        self._builder.begin_node(StructureDeclaration)
        self.advance()
        let name_tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.structure_name", [])
            return
        }
        self.advance()
        self.parse_type_parameters()
        self.parse_where_bounds()
        if self._failed {
            return
        }
        if self.consume_symbol("(") {
            while !self._failed && !self.at_end() && !self.is_symbol(")") {
                self._builder.begin_node(Field)
                if !self.parse_type_annotation(false) {
                    if !self._failed {
                        self.fail_with_arguments(self.current(), "valkyrie.parse.structure_positional_type", [])
                    }
                    return
                }
                self._builder.finish_node()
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
                self.parse_attributes()
                if self._failed {
                    return
                }
                while !self._failed && (self.is_word("private") || self.is_word("public") || self.is_word("internal")) {
                    self.advance()
                }
                if self.is_word("micro") || self.is_word("mezzo") || self.is_word("macro")
                    || self.is_word("infix") || self.is_word("prefix") || self.is_word("postfix") || self.is_word("suffix") {
                    self.parse_function_declaration(true)
                    if self._failed {
                        return
                    }
                    continue
                }
                if valkyrie_token_is_identifier(self.current()) && valkyrie_token_is_symbol(self.peek_at(1)) && valkyrie_token_text(self.peek_at(1)) == "(" {
                    self.parse_function_declaration(false)
                    if self._failed {
                        return
                    }
                    continue
                }
                let f_name: ValkyrieToken = self.current()
                if !valkyrie_token_is_identifier(f_name) {
                    self.fail_with_arguments(f_name, "valkyrie.parse.structure_member", [])
                    return
                }
                self._builder.begin_node(Field)
                self.advance()
                if self.consume_symbol(":") {
                    self.parse_type_annotation(true)
                }
                if self.consume_symbol("=") {
                    self.parse_expression(0)
                    if self._failed {
                        return
                    }
                }
                self.consume_symbol(",")
                self.consume_symbol(";")
                self._builder.finish_node()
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
        self._builder.finish_node()
    }
}