namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.collection::{ArrayList};

# Only a value-producing block can turn its final expression into a tail.
enums ValkyrieBlockRole {
    StatementBlock
    ValueBlock
}

imply ValkyrieParser {
    micro parse_unite_declaration(mut self) -> unit {
        self.open_node(UniteDeclaration)
        self.advance()
        let name_tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.unite_name", [])
            return
        }
        self.advance()
        self.parse_type_parameters()
        self.parse_where_bounds()
        if self._failed {
            return
        }
        if !self.expect_symbol("\{", "valkyrie.parse.unite_open") {
            return
        }
        let mut variant_count: usize = 0
        while !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                self.advance()
                break
            }
            self.parse_attributes()
            if self._failed {
                return
            }
            if self.is_symbol("\}") {
                self.advance()
                break
            }
            let v_name: ValkyrieToken = self.current()
            if !valkyrie_token_is_identifier(v_name) {
                self.fail_with_arguments(v_name, "valkyrie.parse.unite_variant_name", [])
                return
            }
            self.open_node(Variant)
            self.advance()
            if self.consume_symbol("\{") {
                while !self._failed && !self.at_end() && !self.is_symbol("\}") {
                    let f_name: ValkyrieToken = self.current()
                    if !valkyrie_token_is_identifier(f_name) {
                        self.fail_with_arguments(f_name, "valkyrie.parse.unite_field_name", [])
                        return
                    }
                    self.open_node(Field)
                    self.advance()
                    if self.consume_symbol(":") {
                        self.parse_type_annotation(true)
                    }
                    self.consume_symbol(",")
                    self._builder.finish_node()
                }
                if !self.expect_symbol("\}", "valkyrie.parse.unite_field_close") {
                    return
                }
            }
            else if self.consume_symbol("(") {
                while !self._failed && !self.at_end() && !self.is_symbol(")") {
                    self.open_node(Field)
                    self.parse_type_annotation(false)
                    self._builder.finish_node()
                    if !self.consume_symbol(",") {
                        break
                    }
                }
                if !self.expect_symbol(")", "valkyrie.parse.unite_variant_close") {
                    return
                }
            }
            if self._failed {
                return
            }
            self._builder.finish_node()
            variant_count = variant_count + 1
            self.consume_symbol(",")
            self.consume_symbol(";")
        }
        if !self._failed && variant_count == 0 {
            self.fail_with_arguments(self.current(), "valkyrie.parse.unite_empty", [])
            return
        }
        if self._failed {
            return
        }
        self._builder.finish_node()
    }

    micro parse_enum_declaration(mut self) -> unit {
        self.open_node(EnumDeclaration)
        self.advance()
        let name_tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.enum_name", [])
            return
        }
        self.advance()
        if !self.expect_symbol("\{", "valkyrie.parse.enum_open") {
            return
        }
        let mut variant_count: usize = 0
        while !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                self.advance()
                break
            }
            let tok: ValkyrieToken = self.current()
            if !valkyrie_token_is_identifier(tok) {
                self.fail_with_arguments(tok, "valkyrie.parse.enum_variant", [])
                return
            }
            self.advance()
            variant_count = variant_count + 1
            self.consume_symbol(",")
            self.consume_symbol(";")
        }
        if !self._failed && variant_count == 0 {
            self.fail_with_arguments(self.current(), "valkyrie.parse.enum_empty", [])
            return
        }
        if self._failed {
            return
        }
        self._builder.finish_node()
    }

    micro parse_flags_declaration(mut self) -> unit {
        self.open_node(FlagsDeclaration)
        self.advance()
        let name_tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.flags_name", [])
            return
        }
        self.advance()
        if !self.expect_symbol("\{", "valkyrie.parse.flags_open") {
            return
        }
        let mut member_count: usize = 0
        while !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                self.advance()
                break
            }
            let member_tok: ValkyrieToken = self.current()
            if !valkyrie_token_is_identifier(member_tok) {
                self.fail_with_arguments(member_tok, "valkyrie.parse.flags_member", [])
                return
            }
            self.open_node(FlagMember)
            self.advance()
            if self.consume_symbol("=") {
                self.parse_expression(0)
                if self._failed {
                    return
                }
            }
            self._builder.finish_node()
            member_count = member_count + 1
            self.consume_symbol(",")
            self.consume_symbol(";")
        }
        if !self._failed && member_count == 0 {
            self.fail_with_arguments(self.current(), "valkyrie.parse.flags_empty", [])
            return
        }
        if self._failed {
            return
        }
        self._builder.finish_node()
    }

    micro parse_constant_declaration(mut self) -> unit {
        self.open_node(ConstantDeclaration)
        self.advance()
        let name_tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.constant_name", [])
            return
        }
        self.advance()
        let mut has_type: bool = false
        let mut has_init: bool = false
        if self.consume_symbol(":") {
            has_type = true
            self.parse_type_annotation(true)
        }
        if self.consume_symbol("=") {
            has_init = true
            self.parse_expression(0)
            if self._failed {
                return
            }
        }
        if !has_type && !has_init {
            self.fail_with_arguments(self.current(), "valkyrie.parse.constant_value", [])
            return
        }
        self.consume_symbol(";")
        self._builder.finish_node()
    }

    micro parse_trait_associated_type(mut self) -> unit {
        let type_line: usize = self.current().line
        self.open_node(AssociatedType)
        self.advance()
        while !self._failed && !self.at_end() {
            if self.is_symbol(";") {
                self.advance()
                break
            }
            if self.current().line > type_line || self.is_symbol("\}") {
                break
            }
            self.advance()
        }
        self._builder.finish_node()
    }

    micro parse_trait_declaration(mut self) -> unit {
        self.open_node(TraitDeclaration)
        self.advance()
        let name_tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.trait_name", [])
            return
        }
        self.advance()
        self.parse_type_parameters()
        if self._failed {
            return
        }
        if self.consume_symbol(":") {
            let mut bound_depth: i32 = 0
            while !self._failed && !self.at_end() {
                if bound_depth == 0 && (self.is_symbol("\{") || self.is_word("where")) {
                    break
                }
                if self.is_symbol("<") || self.is_symbol("⟨") || self.is_symbol("(") || self.is_symbol("[") {
                    bound_depth = bound_depth + 1
                }
                else if self.is_symbol(">") || self.is_symbol("⟩") || self.is_symbol(")") || self.is_symbol("]") {
                    if bound_depth > 0 {
                        bound_depth = bound_depth - 1
                    }
                }
                self.advance()
            }
        }
        self.parse_where_bounds()
        if self._failed {
            return
        }
        if !self.expect_symbol("\{", "valkyrie.parse.trait_open") {
            return
        }
        while !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                self.advance()
                break
            }
            self.parse_attributes()
            if self._failed {
                return
            }
            while !self._failed && (self.is_word("private") || self.is_word("public") || self.is_word("internal")) {
                self.advance()
            }
            if self.is_word("type") {
                self.parse_trait_associated_type()
                continue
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
                self.parse_function_declaration(true)
                if self._failed {
                    return
                }
                continue
            }
            let bad: ValkyrieToken = self.current()
            self.fail_with_arguments(bad, "valkyrie.parse.trait_body", [])
            return
        }
        if self._failed {
            return
        }
        self._builder.finish_node()
    }

    micro parse_imply_associated_type(mut self) -> unit {
        let type_line: usize = self.current().line
        self.open_node(AssociatedType)
        self.advance()
        let assoc_tok: ValkyrieToken = self.current()
        if valkyrie_token_is_identifier(assoc_tok) {
            self.advance()
            if self.consume_symbol("=") {
                while !self._failed && !self.at_end() && !self.is_symbol(";") && !self.is_symbol("\}") {
                    if self.current().line > type_line {
                        break
                    }
                    self.advance()
                }
            }
            self.consume_symbol(";")
        }
        self._builder.finish_node()
    }

    micro parse_imply_declaration(mut self) -> unit {
        self.open_node(ImplyDeclaration)
        self.advance()
        let target_tok: ValkyrieToken = self.current()
        let tuple_owner: bool = valkyrie_token_is_symbol(target_tok) && valkyrie_token_text(target_tok) == "("
        if !valkyrie_token_is_identifier(target_tok) && !tuple_owner {
            self.fail_with_arguments(target_tok, "valkyrie.parse.imply_name", [])
            return
        }
        if !tuple_owner {
            self.advance()
        }
        # 跳过泛型实参与 trait 约束，直到 impl 体左大括号；owner_type 由 Builder 从原文切片恢复。
        let mut depth: i32 = 0
        while !self._failed && !self.at_end() {
            if depth == 0 && (self.is_symbol("\{") || self.is_symbol(":")) {
                break
            }
            if self.is_symbol("<") || self.is_symbol("⟨") || self.is_symbol("(") || self.is_symbol("[") {
                depth = depth + 1
            }
            else if self.is_symbol(">") || self.is_symbol("⟩") || self.is_symbol(")") || self.is_symbol("]") {
                if depth > 0 {
                    depth = depth - 1
                }
            }
            self.advance()
        }
        if self.consume_symbol(":") {
            let mut trait_depth: i32 = 0
            while !self._failed && !self.at_end() {
                if trait_depth == 0 && self.is_symbol("\{") {
                    break
                }
                if self.is_symbol("<") || self.is_symbol("⟨") || self.is_symbol("(") || self.is_symbol("[") {
                    trait_depth = trait_depth + 1
                }
                else if self.is_symbol(">") || self.is_symbol("⟩") || self.is_symbol(")") || self.is_symbol("]") {
                    if trait_depth > 0 {
                        trait_depth = trait_depth - 1
                    }
                }
                self.advance()
            }
        }
        if !self.expect_symbol("\{", "valkyrie.parse.imply_open") {
            return
        }
        while !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                self.advance()
                break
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
            if self.is_word("type") {
                self.parse_imply_associated_type()
                continue
            }
            let bad: ValkyrieToken = self.current()
            self.fail_with_arguments(bad, "valkyrie.parse.imply_body", [])
            return
        }
        if self._failed {
            return
        }
        self._builder.finish_node()
    }

    micro parse_type_alias_declaration(mut self) -> unit {
        self.open_node(TypeAliasDeclaration)
        self.advance()
        let name_tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.type_alias_name", [])
            return
        }
        self.advance()
        self.parse_type_parameters()
        self.parse_where_bounds()
        if self._failed {
            return
        }
        if !self.consume_symbol("=") {
            self.fail_with_arguments(self.current(), "valkyrie.parse.type_alias_equals", [])
            return
        }
        let typed: bool = self.parse_type_annotation(true)
        if !typed && !self._failed {
            self.fail_with_arguments(self.current(), "valkyrie.parse.type_alias_target", [])
            return
        }
        if self._failed {
            return
        }
        self.consume_symbol(";")
        self._builder.finish_node()
    }

    # ── 语句与块 ────────────────────────────────────────────────

    micro parse_block(mut self, role: ValkyrieBlockRole) -> unit {
        self.open_node(Block)
        if !self.expect_symbol("\{", "valkyrie.parse.block_open") {
            return
        }
        self.parse_block_body(role)
    }

    # 带完整 else 的条件构造，只有紧接当前语句序列的边界才提供尾值。
    micro if_construct_is_tail(self, in_arm: bool) -> bool {
        let mut pos: usize = self._cursor
        let mut running: bool = true
        while running && pos < self.significant_length() {
            let head: ValkyrieToken = self.syntax_token(pos)
            if !valkyrie_token_is_identifier(head) || valkyrie_token_text(head) != "if" {
                return false
            }
            pos = pos + 1
            let mut depth: i32 = 0
            let mut found_open: bool = false
            while pos < self.significant_length() {
                let tok: ValkyrieToken = self.syntax_token(pos)
                if valkyrie_token_is_symbol(tok) {
                    if valkyrie_token_text(tok) == "(" || valkyrie_token_text(tok) == "[" || valkyrie_token_text(tok) == "⁅" {
                        depth = depth + 1
                    }
                    else if valkyrie_token_text(tok) == ")" || valkyrie_token_text(tok) == "]" || valkyrie_token_text(tok) == "⁆" {
                        if depth > 0 {
                            depth = depth - 1
                        }
                    }
                    else if valkyrie_token_text(tok) == "\{" && depth == 0 {
                        found_open = true
                        break
                    }
                }
                pos = pos + 1
            }
            if !found_open {
                return false
            }
            let mut brace_depth: i32 = 0
            while pos < self.significant_length() {
                let tok: ValkyrieToken = self.syntax_token(pos)
                if valkyrie_token_is_symbol(tok) {
                    if valkyrie_token_text(tok) == "\{" {
                        brace_depth = brace_depth + 1
                    }
                    else if valkyrie_token_text(tok) == "\}" {
                        brace_depth = brace_depth - 1
                        if brace_depth == 0 {
                            pos = pos + 1
                            break
                        }
                    }
                }
                pos = pos + 1
            }
            if brace_depth != 0 {
                return false
            }
            if pos < self.significant_length() && valkyrie_token_is_identifier(self.syntax_token(pos)) && valkyrie_token_text(self.syntax_token(pos)) == "else" {
                pos = pos + 1
                if pos < self.significant_length() && valkyrie_token_is_identifier(self.syntax_token(pos)) && valkyrie_token_text(self.syntax_token(pos)) == "if" {
                    continue
                }
                if pos < self.significant_length() && valkyrie_token_is_symbol(self.syntax_token(pos)) && valkyrie_token_text(self.syntax_token(pos)) == "\{" {
                    let mut else_depth: i32 = 0
                    while pos < self.significant_length() {
                        let tok: ValkyrieToken = self.syntax_token(pos)
                        if valkyrie_token_is_symbol(tok) {
                            if valkyrie_token_text(tok) == "\{" {
                                else_depth = else_depth + 1
                            }
                            else if valkyrie_token_text(tok) == "\}" {
                                else_depth = else_depth - 1
                                if else_depth == 0 {
                                    pos = pos + 1
                                    break
                                }
                            }
                        }
                        pos = pos + 1
                    }
                    if else_depth != 0 {
                        return false
                    }
                    running = false
                }
                else {
                    return false
                }
            }
            else {
                # A conditional without a final else is a statement in a block.
                return false
            }
        }
        if pos >= self.significant_length() { return false }
        if in_arm { return self.at_arm_boundary(pos - self._cursor) }
        return self.is_symbol_at(pos - self._cursor, "\}")
    }

    # 表达式已挂到当前 Block；只有无分号且紧邻块边界的值表达式才是尾值。
    micro finish_block_expression(mut self, is_tail: bool) -> unit {
        if is_tail {
            self.wrap_node(BlockTail)
        } else {
            self.wrap_node(ExpressionStatement)
            self.consume_symbol(";")
        }
        self._builder.finish_node()
    }

    # 调用方已打开 Block 帧并消费 `{`；本函数消费到 `}` 并关闭 Block 帧。
    micro parse_block_body(mut self, role: ValkyrieBlockRole) -> unit {
        let accepts_tail: bool = match role {
            case StatementBlock: false
            case ValueBlock: true
        }
        while !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                self.advance()
                self._builder.finish_node()
                return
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
            if self.is_word("if") {
                if accepts_tail && self.if_construct_is_tail(false) {
                    self.parse_if_expression()
                    if self._failed {
                        return
                    }
                    self.finish_block_expression(true)
                    continue
                }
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
            if self.is_word("loop") {
                self.parse_loop_in_statement()
                if self._failed {
                    return
                }
                continue
            }
            if self.is_word("break") {
                self.open_node(BreakStatement)
                self.advance()
                self.consume_symbol(";")
                self._builder.finish_node()
                continue
            }
            if self.is_word("continue") {
                self.open_node(ContinueStatement)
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
            let is_tail: bool = accepts_tail && self.is_symbol("\}")
            self.finish_block_expression(is_tail)
        }
        if !self._failed {
            self.fail_with_arguments(self.current(), "valkyrie.parse.block_close", [])
        }
    }

    micro is_assignment_operator(self) -> bool {
        return valkyrie_token_is_symbol(self.current()) && self.assignment_spelling(valkyrie_token_text(self.current()))
    }

    micro assignment_spelling(self, text: utf8) -> bool {
        return text == "=" || text == "+=" || text == "-=" || text == "*=" || text == "/=" || text == "%="
    }

    micro parse_let_statement(mut self) -> unit {
        self.open_node(LetStatement)
        self.advance()
        if self.is_word("mut") {
            self.advance()
        }
        let name_tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.let_name", [])
            return
        }
        self.advance()
        let mut has_type: bool = false
        let mut has_init: bool = false
        if self.consume_symbol(":") {
            has_type = true
            let typed: bool = self.parse_type_annotation(true)
            if !typed && !self._failed {
                self.fail_with_arguments(self.current(), "valkyrie.parse.let_type", [])
                return
            }
            if self._failed {
                return
            }
        }
        if self.consume_symbol("=") {
            has_init = true
            self.parse_expression(0)
            if self._failed {
                return
            }
        }
        if !has_type && !has_init {
            self.fail_with_arguments(self.current(), "valkyrie.parse.let_value", [])
            return
        }
        self.consume_symbol(";")
        self._builder.finish_node()
    }

    micro parse_return_statement(mut self) -> unit {
        self.open_node(ReturnStatement)
        let kw: ValkyrieToken = self.current()
        self.advance()
        if !self.is_symbol("\}") && !self.is_symbol(";") && !self.at_end()
            && self.current().line == kw.line {
            self.parse_expression(0)
            if self._failed {
                return
            }
        }
        self.consume_symbol(";")
        self._builder.finish_node()
    }

    micro parse_if_statement(mut self) -> unit {
        self.open_node(IfStatement)
        self.advance()
        self.parse_expression(0)
        if self._failed {
            return
        }
        self.parse_block(StatementBlock)
        if self._failed {
            return
        }
        if self.is_word("else") && self.peek_is_block_or_if() {
            self.advance()
            if self.is_word("if") {
                self.parse_if_statement()
                if self._failed {
                    return
                }
            }
            else {
                self.parse_block(StatementBlock)
                if self._failed {
                    return
                }
            }
        }
        self._builder.finish_node()
    }

    micro parse_loop_in_statement(mut self) -> unit {
        self.open_node(LoopInStatement)
        self.advance()
        let name_tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.loop_name", [])
            return
        }
        self.advance()
        if !self.is_word("in") {
            self.fail_with_arguments(self.current(), "valkyrie.parse.loop_in", [])
            return
        }
        self.advance()
        self.parse_expression(0)
        if self._failed {
            return
        }
        self.parse_block(StatementBlock)
        if self._failed {
            return
        }
        self._builder.finish_node()
    }

    micro parse_while_statement(mut self) -> unit {
        self.open_node(WhileStatement)
        self.advance()
        self.parse_expression(0)
        if self._failed {
            return
        }
        self.parse_block(StatementBlock)
        if self._failed {
            return
        }
        self._builder.finish_node()
    }
}