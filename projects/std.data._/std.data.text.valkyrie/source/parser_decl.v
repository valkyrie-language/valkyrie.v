namespace std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.data.parser::{Grammar, MemoTable, ParseRunResult, ParseToken, run_parser_from};

imply ValkyrieParser {
    micro parse_unite_declaration(mut self) -> unit {
        let kw: ValToken = self.current()
        self.advance()
        let name_tok: ValToken = self.current()
        if name_tok.kind != "identifier" {
            self.fail(name_tok, "VAL_PARSE_UNITE", "unite 声明需要类型名")
            return
        }
        self.advance()
        let type_params: [utf8] = self.parse_type_parameters()
        if self._failed {
            return
        }
        if !self.expect_symbol("\{", "unite 声明缺少左大括号") {
            return
        }
        let mut variants: [ValkyrieVariant] = []
        while !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                self.advance()
                break
            }
            let attrs: [ValkyrieAttribute] = self.parse_attributes()
            if self._failed {
                return
            }
            if self.is_symbol("\}") {
                self.advance()
                break
            }
            let v_name: ValToken = self.current()
            if v_name.kind != "identifier" {
                self.fail(v_name, "VAL_PARSE_UNITE", "unite 变体需要名称")
                return
            }
            self.advance()
            let mut v_fields: [ValkyrieField] = []
            let mut has_payload: bool = false
            if self.consume_symbol("\{") {
                has_payload = true
                while !self._failed && !self.at_end() && !self.is_symbol("\}") {
                    let f_name: ValToken = self.current()
                    if f_name.kind != "identifier" {
                        self.fail(f_name, "VAL_PARSE_UNITE", "unite 变体字段需要名称")
                        return
                    }
                    self.advance()
                    let mut f_ty: utf8 = ""
                    if self.consume_symbol(":") {
                        f_ty = self.collect_type_text(true)
                    }
                    self.consume_symbol(",")
                    v_fields = val_push(v_fields, ValkyrieField {
                        name: f_name.text,
                        ty: f_ty,
                        is_mutable: false,
                        span: ValkyrieSpan { start: f_name.span.start, stop: self.previous_stop() }
                    })
                }
                if !self.expect_symbol("\}", "unite 变体字段缺少右大括号") {
                    return
                }
            }
            else if self.consume_symbol("(") {
                has_payload = true
                let mut index: usize = 0
                while !self._failed && !self.at_end() && !self.is_symbol(")") {
                    let field_start: usize = self.current().span.start
                    let ty: utf8 = self.collect_type_text(false)
                    v_fields = val_push(v_fields, ValkyrieField {
                        name: "_" ++ "{index}",
                        ty: ty,
                        is_mutable: false,
                        span: ValkyrieSpan { start: field_start, stop: self.previous_stop() }
                    })
                    index = index + 1
                    if !self.consume_symbol(",") {
                        break
                    }
                }
                if !self.expect_symbol(")", "unite 变体缺少右括号") {
                    return
                }
            }
            variants = val_push(variants, ValkyrieVariant {
                name: v_name.text,
                fields: v_fields,
                has_payload: has_payload,
                span: ValkyrieSpan { start: v_name.span.start, stop: self.previous_stop() }
            })
            self.consume_symbol(",")
            self.consume_symbol(";")
        }
        if !self._failed && variants.length() == 0 {
            self.fail_current("VAL_PARSE_UNITE", "unite 至少需要一个变体")
            return
        }
        self._unites = val_push(self._unites, ValkyrieUnite {
            name: IdentifierNode { name: name_tok.text, span: name_tok.span },
            namespace_path: self._namespace,
            type_parameters: type_params,
            variants: variants,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    micro parse_enum_declaration(mut self) -> unit {
        let kw: ValToken = self.current()
        self.advance()
        let name_tok: ValToken = self.current()
        if name_tok.kind != "identifier" {
            self.fail(name_tok, "VAL_PARSE_ENUM", "enums 声明需要类型名")
            return
        }
        self.advance()
        if !self.expect_symbol("\{", "enums 声明缺少左大括号") {
            return
        }
        let mut variants: [utf8] = []
        while !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                self.advance()
                break
            }
            let tok: ValToken = self.current()
            if tok.kind != "identifier" {
                self.fail(tok, "VAL_PARSE_ENUM", "enums 变体需要标识符")
                return
            }
            variants = val_push(variants, tok.text)
            self.advance()
            self.consume_symbol(",")
            self.consume_symbol(";")
        }
        if !self._failed && variants.length() == 0 {
            self.fail_current("VAL_PARSE_ENUM", "enums 至少需要一个变体")
            return
        }
        self._enums = val_push(self._enums, ValkyrieEnum {
            name: IdentifierNode { name: name_tok.text, span: name_tok.span },
            namespace_path: self._namespace,
            variants: variants,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    micro parse_imply_declaration(mut self) -> unit {
        let kw: ValToken = self.current()
        self.advance()
        let target_tok: ValToken = self.current()
        if target_tok.kind != "identifier" {
            self.fail(target_tok, "VAL_PARSE_IMPLY", "imply 声明需要目标类型名")
            return
        }
        let owner_start: usize = target_tok.span.start
        self.advance()
        # 跳过泛型实参与 trait 约束，直到 impl 体左大括号；owner_type 保留泛型形参。
        let mut depth: i32 = 0
        let mut owner_stop: usize = target_tok.span.stop
        while !self._failed && !self.at_end() {
            if depth == 0 && (self.is_symbol("\{") || self.is_symbol(":")) {
                owner_stop = self.current().span.start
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
            owner_stop = self.current().span.stop
            self.advance()
        }
        let owner_type: utf8 = self._source.slice(owner_start, owner_stop - owner_start).trim()
        if !self.expect_symbol("\{", "imply 声明缺少左大括号") {
            return
        }
        while !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                self.advance()
                break
            }
            let member_attrs: [ValkyrieAttribute] = self.parse_attributes()
            if self._failed {
                return
            }
            let mut member_private: bool = false
            while !self._failed && (self.is_word("private") || self.is_word("public") || self.is_word("internal")) {
                if self.is_word("private") {
                    member_private = true
                }
                self.advance()
            }
            if self.is_word("micro") || self.is_word("mezzo") || self.is_word("macro") {
                self.parse_function_declaration(member_attrs, member_private, owner_type)
                continue
            }
            let bad: ValToken = self.current()
            self.fail(bad, "VAL_PARSE_IMPLY", "imply 体只支持方法声明")
            return
        }
    }

    micro parse_type_alias_declaration(mut self) -> unit {
        let kw: ValToken = self.current()
        self.advance()
        let name_tok: ValToken = self.current()
        if name_tok.kind != "identifier" {
            self.fail(name_tok, "VAL_PARSE_TYPE_ALIAS", "type 声明需要类型名")
            return
        }
        self.advance()
        let ignored_params: [utf8] = self.parse_type_parameters()
        if !self.consume_symbol("=") {
            self.fail_current("VAL_PARSE_TYPE_ALIAS", "type 别名声明需要等号")
            return
        }
        let target: utf8 = self.collect_type_text(true)
        if target.length() == 0 && !self._failed {
            self.fail_current("VAL_PARSE_TYPE_ALIAS", "type 别名缺少目标类型")
            return
        }
        self.consume_symbol(";")
        # 类型别名以结构声明承载，字段记录目标类型。
        let mut fields: [ValkyrieField] = []
        fields = val_push(fields, ValkyrieField {
            name: "target",
            ty: target,
            is_mutable: false,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
        self._structures = val_push(self._structures, ValkyrieStructure {
            name: IdentifierNode { name: name_tok.text, span: name_tok.span },
            namespace_path: self._namespace,
            type_parameters: ignored_params,
            fields: fields,
            is_class: false,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    # ── 语句与块 ────────────────────────────────────────────────

    micro parse_block(mut self) -> i32 {
        if !self.expect_symbol("\{", "代码块缺少左大括号") {
            return -1
        }
        return self.parse_block_after_open()
    }

    micro parse_block_after_open(mut self) -> i32 {
        let open_stop: usize = self.previous_stop()
        # 使用左大括号起始位置（上一个 token 是 `{`）
        let mut open_start: usize = open_stop
        if self._cursor > 0 && self._tokens.length() > 0 {
            open_start = self._tokens⁅self._cursor - 1⁆.span.start
        }
        let mut stmt_ids: [i32] = []
        let mut has_tail: bool = false
        let mut tail: i32 = -1
        while !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                let close_tok: ValToken = self.current()
                self.advance()
                return self.push_block(ValkyrieBlock {
                    statements: stmt_ids,
                    has_tail: has_tail,
                    tail: tail,
                    span: ValkyrieSpan { start: open_start, stop: close_tok.span.stop }
                })
            }
            if self.consume_symbol(";") {
                continue
            }
            if self.is_word("let") {
                let stmt_id: i32 = self.parse_let_statement()
                if stmt_id >= 0 {
                    stmt_ids = val_push(stmt_ids, stmt_id)
                }
                continue
            }
            if self.is_word("return") {
                let stmt_id: i32 = self.parse_return_statement()
                if stmt_id >= 0 {
                    stmt_ids = val_push(stmt_ids, stmt_id)
                }
                continue
            }
            if self.is_word("if") {
                let stmt_id: i32 = self.parse_if_statement()
                if stmt_id >= 0 {
                    stmt_ids = val_push(stmt_ids, stmt_id)
                }
                continue
            }
            if self.is_word("while") {
                let stmt_id: i32 = self.parse_while_statement()
                if stmt_id >= 0 {
                    stmt_ids = val_push(stmt_ids, stmt_id)
                }
                continue
            }
            if self.is_word("break") {
                let tok: ValToken = self.current()
                self.advance()
                self.consume_symbol(";")
                let sid: i32 = self.push_statement(Break, tok.span)
                stmt_ids = val_push(stmt_ids, sid)
                continue
            }
            if self.is_word("continue") {
                let tok: ValToken = self.current()
                self.advance()
                self.consume_symbol(";")
                let sid: i32 = self.push_statement(Continue, tok.span)
                stmt_ids = val_push(stmt_ids, sid)
                continue
            }

            let stmt_start_tok: ValToken = self.current()
            let lhs: i32 = self.parse_expression(0)
            if self._failed {
                return -1
            }
            if self.is_assignment_operator() {
                let op_tok: ValToken = self.current()
                self.advance()
                let rhs: i32 = self.parse_expression(0)
                if self._failed {
                    return -1
                }
                let span: ValkyrieSpan = ValkyrieSpan {
                    start: stmt_start_tok.span.start,
                    stop: self.previous_stop()
                }
                let sid: i32 = self.push_statement(Assign { target: lhs, op: op_tok.text, value: rhs }, span)
                stmt_ids = val_push(stmt_ids, sid)
                self.consume_symbol(";")
                continue
            }
            if self.consume_symbol(";") {
                let span: ValkyrieSpan = ValkyrieSpan { start: stmt_start_tok.span.start, stop: self.previous_stop() }
                let sid: i32 = self.push_statement(Expr { expr: lhs }, span)
                stmt_ids = val_push(stmt_ids, sid)
                continue
            }
            if self.is_symbol("\}") && !has_tail {
                tail = lhs
                has_tail = true
                continue
            }
            let span: ValkyrieSpan = ValkyrieSpan { start: stmt_start_tok.span.start, stop: self.previous_stop() }
            let sid: i32 = self.push_statement(Expr { expr: lhs }, span)
            stmt_ids = val_push(stmt_ids, sid)
        }
        if !self._failed {
            self.fail_current("VAL_PARSE_BLOCK", "代码块缺少右大括号")
        }
        return -1
    }

    micro is_assignment_operator(self) -> bool {
        if self.is_symbol("=") || self.is_symbol("+=") || self.is_symbol("-=")
            || self.is_symbol("*=") || self.is_symbol("/=") || self.is_symbol("%=") {
            return true
        }
        return false
    }

    micro parse_let_statement(mut self) -> i32 {
        let kw: ValToken = self.current()
        self.advance()
        let mut is_mut: bool = false
        if self.is_word("mut") {
            is_mut = true
            self.advance()
        }
        let name_tok: ValToken = self.current()
        if name_tok.kind != "identifier" {
            self.fail(name_tok, "VAL_PARSE_LET", "let 绑定需要变量名")
            return -1
        }
        self.advance()
        let mut ty: utf8 = ""
        let mut has_type: bool = false
        if self.consume_symbol(":") {
            has_type = true
            ty = self.collect_type_text(true)
            if ty.length() == 0 && !self._failed {
                self.fail_current("VAL_PARSE_LET", "let 类型标注缺少类型")
                return -1
            }
        }
        let mut has_init: bool = false
        let mut init: i32 = -1
        if self.consume_symbol("=") {
            has_init = true
            init = self.parse_expression(0)
            if self._failed {
                return -1
            }
        }
        if !has_type && !has_init {
            self.fail_current("VAL_PARSE_LET", "let 绑定需要类型标注或初始化表达式")
            return -1
        }
        self.consume_symbol(";")
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        return self.push_statement(Let {
            is_mutable: is_mut,
            name: name_tok.text,
            ty: ty,
            has_type: has_type,
            has_init: has_init,
            init: init
        }, span)
    }

    micro parse_return_statement(mut self) -> i32 {
        let kw: ValToken = self.current()
        self.advance()
        let mut has_value: bool = false
        let mut value: i32 = -1
        if !self.is_symbol("\}") && !self.is_symbol(";") && !self.at_end()
            && self.current().line == kw.line {
            has_value = true
            value = self.parse_expression(0)
            if self._failed {
                return -1
            }
        }
        self.consume_symbol(";")
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        return self.push_statement(Return { has_value: has_value, value: value }, span)
    }

    micro parse_if_statement(mut self) -> i32 {
        let kw: ValToken = self.current()
        self.advance()
        let condition: i32 = self.parse_expression(0)
        if self._failed {
            return -1
        }
        let then_block: i32 = self.parse_block()
        if self._failed {
            return -1
        }
        let mut has_else: bool = false
        let mut else_block: i32 = -1
        if self.is_word("else") && self.peek_is_block_or_if() {
            self.advance()
            has_else = true
            if self.is_word("if") {
                let nested_stmt: i32 = self.parse_if_statement()
                if self._failed {
                    return -1
                }
                let span: ValkyrieSpan = self._statements⁅nested_stmt as usize⁆.span
                let mut nested_ids: [i32] = []
                nested_ids = val_push(nested_ids, nested_stmt)
                else_block = self.push_block(ValkyrieBlock {
                    statements: nested_ids,
                    has_tail: false,
                    tail: -1,
                    span: span
                })
            }
            else {
                else_block = self.parse_block()
                if self._failed {
                    return -1
                }
            }
        }
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        return self.push_statement(If {
            condition: condition,
            then_block: then_block,
            has_else: has_else,
            else_block: else_block
        }, span)
    }

    micro parse_while_statement(mut self) -> i32 {
        let kw: ValToken = self.current()
        self.advance()
        let condition: i32 = self.parse_expression(0)
        if self._failed {
            return -1
        }
        let body: i32 = self.parse_block()
        if self._failed {
            return -1
        }
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        return self.push_statement(While { condition: condition, body: body }, span)
    }
}
