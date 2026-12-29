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
        let kw: ValkyrieToken = self.current()
        self.advance()
        let name_tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.unite_name", [])
            return
        }
        self.advance()
        let mut bounds: ArrayList<ValkyrieTypeBound> = ArrayList::new(0)
        let type_params: [utf8] = self.parse_type_parameters(bounds)
        self.parse_where_bounds(bounds)
        if self._failed {
            return
        }
        if !self.expect_symbol("\{", "valkyrie.parse.unite_open") {
            return
        }
        let mut variants: ArrayList<ValkyrieVariant> = ArrayList::new(8)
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
            let v_name: ValkyrieToken = self.current()
            if !valkyrie_token_is_identifier(v_name) {
                self.fail_with_arguments(v_name, "valkyrie.parse.unite_variant_name", [])
                return
            }
            self.advance()
            let mut v_fields: ArrayList<ValkyrieField> = ArrayList::new(4)
            let mut has_payload: bool = false
            if self.consume_symbol("\{") {
                has_payload = true
                while !self._failed && !self.at_end() && !self.is_symbol("\}") {
                    let f_name: ValkyrieToken = self.current()
                    if !valkyrie_token_is_identifier(f_name) {
                        self.fail_with_arguments(f_name, "valkyrie.parse.unite_field_name", [])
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
                    self.consume_symbol(",")
                    v_fields.push(ValkyrieField {
                        name: valkyrie_token_text(f_name),
                        ty: f_ty,
                        ty_syntax: f_ty_syntax,
                        is_mutable: false,
                        span: ValkyrieSpan { start: f_name.span.start, stop: self.previous_stop() }
                    })
                }
                if !self.expect_symbol("\}", "valkyrie.parse.unite_field_close") {
                    return
                }
            }
            else if self.consume_symbol("(") {
                has_payload = true
                let mut index: usize = 0
                while !self._failed && !self.at_end() && !self.is_symbol(")") {
                    let field_start: usize = self.current().span.start
                    let annotation: ValkyrieTypeAnnotation = self.parse_type_annotation(false)
                    v_fields.push(ValkyrieField {
                        name: "_{index}",
                        ty: annotation.text,
                        ty_syntax: annotation.syntax,
                        is_mutable: false,
                        span: ValkyrieSpan { start: field_start, stop: self.previous_stop() }
                    })
                    index = index + 1
                    if !self.consume_symbol(",") {
                        break
                    }
                }
                if !self.expect_symbol(")", "valkyrie.parse.unite_variant_close") {
                    return
                }
            }
            variants.push(ValkyrieVariant {
                name: valkyrie_token_text(v_name),
                attributes: attrs,
                fields: v_fields.to_array(),
                has_payload: has_payload,
                span: ValkyrieSpan { start: v_name.span.start, stop: self.previous_stop() }
            })
            self.consume_symbol(",")
            self.consume_symbol(";")
        }
        if !self._failed && variants.length() == 0 {
            self.fail_with_arguments(self.current(), "valkyrie.parse.unite_empty", [])
            return
        }
        self._unites.push(ValkyrieUnite {
            name: IdentifierNode { name: valkyrie_token_text(name_tok), span: name_tok.span },
            namespace_path: self._namespace,
            type_parameters: type_params,
            bounds: bounds.to_array(),
            variants: variants.to_array(),
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    micro parse_enum_declaration(mut self) -> unit {
        let kw: ValkyrieToken = self.current()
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
        let mut variants: ArrayList<utf8> = ArrayList::new(8)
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
            variants.push(valkyrie_token_text(tok))
            self.advance()
            self.consume_symbol(",")
            self.consume_symbol(";")
        }
        if !self._failed && variants.length() == 0 {
            self.fail_with_arguments(self.current(), "valkyrie.parse.enum_empty", [])
            return
        }
        self._enums.push(ValkyrieEnum {
            name: IdentifierNode { name: valkyrie_token_text(name_tok), span: name_tok.span },
            namespace_path: self._namespace,
            variants: variants.to_array(),
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    micro parse_flags_declaration(mut self) -> unit {
        let kw: ValkyrieToken = self.current()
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
        let mut members: ArrayList<ValkyrieFlagMember> = ArrayList::new(8)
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
            self.advance()
            let mut value_expr: i32 = -1
            if self.consume_symbol("=") {
                value_expr = self.parse_expression(0)
                if self._failed {
                    return
                }
            }
            members.push(ValkyrieFlagMember {
                name: valkyrie_token_text(member_tok),
                value_expr: value_expr,
                span: ValkyrieSpan { start: member_tok.span.start, stop: self.previous_stop() }
            })
            self.consume_symbol(",")
            self.consume_symbol(";")
        }
        if !self._failed && members.length() == 0 {
            self.fail_with_arguments(self.current(), "valkyrie.parse.flags_empty", [])
            return
        }
        self._flags.push(ValkyrieFlags {
            name: IdentifierNode { name: valkyrie_token_text(name_tok), span: name_tok.span },
            namespace_path: self._namespace,
            members: members.to_array(),
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    micro parse_constant_declaration(mut self) -> unit {
        let kw: ValkyrieToken = self.current()
        self.advance()
        let name_tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.constant_name", [])
            return
        }
        self.advance()
        let mut ty: utf8 = ""
        let mut ty_syntax: i32 = -1
        let mut has_type: bool = false
        if self.consume_symbol(":") {
            has_type = true
            let annotation: ValkyrieTypeAnnotation = self.parse_type_annotation(true)
            ty = annotation.text
            ty_syntax = annotation.syntax
        }
        let mut has_init: bool = false
        let mut init: i32 = -1
        if self.consume_symbol("=") {
            has_init = true
            init = self.parse_expression(0)
            if self._failed {
                return
            }
        }
        if !has_type && !has_init {
            self.fail_with_arguments(self.current(), "valkyrie.parse.constant_value", [])
            return
        }
        self.consume_symbol(";")
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        self._constants.push(ValkyrieConstant {
            name: IdentifierNode { name: valkyrie_token_text(name_tok), span: name_tok.span },
            namespace_path: self._namespace,
            ty: ty,
            ty_syntax: ty_syntax,
            has_type: has_type,
            has_init: has_init,
            init: init,
            span: span
        })
    }

    micro parse_trait_declaration(mut self, attrs: [ValkyrieAttribute]) -> unit {
        let kw: ValkyrieToken = self.current()
        self.advance()
        let name_tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.trait_name", [])
            return
        }
        self.advance()
        let mut bounds: ArrayList<ValkyrieTypeBound> = ArrayList::new(0)
        let type_params: [utf8] = self.parse_type_parameters(bounds)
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
        self.parse_where_bounds(bounds)
        if self._failed { return }
        if !self.expect_symbol("\{", "valkyrie.parse.trait_open") {
            return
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
        let mut members: ArrayList<ValkyrieFunctionSyntaxId> = ArrayList::new(0)
        let mut assoc_names: [utf8] = []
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
            if self.is_word("type") {
                let type_line: usize = self.current().line
                self.advance()
                let assoc_tok: ValkyrieToken = self.current()
                if valkyrie_token_is_identifier(assoc_tok) {
                    assoc_names = valkyrie_push(assoc_names, valkyrie_token_text(assoc_tok))
                }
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
                continue
            }
            if self.is_word("micro") || self.is_word("mezzo") || self.is_word("macro")
                || self.is_word("infix") || self.is_word("prefix") || self.is_word("postfix") || self.is_word("suffix") {
                self.parse_function_declaration(member_attrs, member_private, owner_text, true)
                if self._failed {
                    return
                }
                # The named declaration is appended after any lambdas in its body.
                members.push(ValkyrieFunctionSyntaxId { index: self._functions.length() - 1 })
                continue
            }
            if valkyrie_token_is_identifier(self.current()) && valkyrie_token_is_symbol(self.peek_at(1)) && valkyrie_token_text(self.peek_at(1)) == "(" {
                self.parse_function_declaration(member_attrs, member_private, owner_text, true)
                if self._failed {
                    return
                }
                # The named declaration is appended after any lambdas in its body.
                members.push(ValkyrieFunctionSyntaxId { index: self._functions.length() - 1 })
                continue
            }
            let bad: ValkyrieToken = self.current()
            self.fail_with_arguments(bad, "valkyrie.parse.trait_body", [])
            return
        }
        self._traits.push(ValkyrieTrait {
            members: members.to_array(),
            name: IdentifierNode { name: valkyrie_token_text(name_tok), span: name_tok.span },
            namespace_path: self._namespace,
            type_parameters: type_params,
            bounds: bounds.to_array(),
            assoc_names: assoc_names,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    micro parse_imply_declaration(mut self) -> unit {
        let kw: ValkyrieToken = self.current()
        self.advance()
        let target_tok: ValkyrieToken = self.current()
        let tuple_owner: bool = valkyrie_token_is_symbol(target_tok) && valkyrie_token_text(target_tok) == "("
        if !valkyrie_token_is_identifier(target_tok) && !tuple_owner {
            self.fail_with_arguments(target_tok, "valkyrie.parse.imply_name", [])
            return
        }
        let owner_start: usize = target_tok.span.start
        if !tuple_owner {
            self.advance()
        }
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
        # 收集 trait 约束列表 `: TraitA + TraitB<T>`，直到 impl 体左大括号。
        let mut trait_text: utf8 = ""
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
                trait_text = trait_text ++ valkyrie_token_text(self.current())
                self.advance()
            }
        }
        let mut trait_names: [utf8] = []
        let mut trait_start: usize = 0
        let mut trait_split_depth: i32 = 0
        let trait_bytes: usize = trait_text.byte_length()
        let mut trait_byte: usize = 0
        let mut trait_scalar: usize = 0
        while trait_byte <= trait_bytes {
            let at_end: bool = trait_byte == trait_bytes
            let mut is_open: bool = false
            let mut is_close: bool = false
            let mut is_separator: bool = false
            if !at_end {
                let byte: u8 = trait_text.byte_at(trait_byte)
                if byte == 60 as u8 {
                    is_open = true
                }
                else if byte == 62 as u8 {
                    is_close = true
                }
                else if (byte == 43 as u8 || byte == 38 as u8) && trait_split_depth == 0 {
                    is_separator = true
                }
                else if byte == 0xE2 as u8 && trait_byte + 2 < trait_bytes
                    && trait_text.byte_at(trait_byte + 1) == 0x9F as u8 {
                    let third: u8 = trait_text.byte_at(trait_byte + 2)
                    if third == 0xA8 as u8 {
                        is_open = true
                    }
                    else if third == 0xA9 as u8 {
                        is_close = true
                    }
                }
            }
            if !at_end && is_open {
                trait_split_depth = trait_split_depth + 1
            }
            else if !at_end && is_close {
                if trait_split_depth > 0 {
                    trait_split_depth = trait_split_depth - 1
                }
            }
            else if at_end || is_separator {
                if trait_scalar > trait_start {
                    let segment: utf8 = trait_text.slice(trait_start, trait_scalar - trait_start).trim()
                    if segment.length() > 0 {
                        trait_names = valkyrie_push(trait_names, segment)
                    }
                }
                trait_start = trait_scalar + 1
            }
            if at_end {
                break
            }
            if !at_end {
                let width: usize = trait_text.char_width_at(trait_byte)
                if width == 0 {
                    trait_byte = trait_byte + 1
                }
                else {
                    trait_byte = trait_byte + width
                }
                trait_scalar = trait_scalar + 1
            }
        }
        let mut members: ArrayList<ValkyrieFunctionSyntaxId> = ArrayList::new(0)
        let mut assoc_names: [utf8] = []
        let mut assoc_types: [utf8] = []
        if !self.expect_symbol("\{", "valkyrie.parse.imply_open") {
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
            if self.is_word("micro") || self.is_word("mezzo") || self.is_word("macro")
                || self.is_word("infix") || self.is_word("prefix") || self.is_word("postfix") || self.is_word("suffix") {
                self.parse_function_declaration(member_attrs, member_private, owner_type, true)
                if self._failed {
                    return
                }
                # The named declaration is appended after any lambdas in its body.
                members.push(ValkyrieFunctionSyntaxId { index: self._functions.length() - 1 })
                continue
            }
            if valkyrie_token_is_identifier(self.current()) && valkyrie_token_is_symbol(self.peek_at(1)) && valkyrie_token_text(self.peek_at(1)) == "(" {
                self.parse_function_declaration(member_attrs, member_private, owner_type, false)
                if self._failed {
                    return
                }
                # The named declaration is appended after any lambdas in its body.
                members.push(ValkyrieFunctionSyntaxId { index: self._functions.length() - 1 })
                continue
            }
            if self.is_word("type") {
                let type_line: usize = self.current().line
                self.advance()
                let assoc_tok: ValkyrieToken = self.current()
                if valkyrie_token_is_identifier(assoc_tok) {
                    self.advance()
                    let mut target_text: utf8 = ""
                    if self.consume_symbol("=") {
                        while !self._failed && !self.at_end() && !self.is_symbol(";") && !self.is_symbol("\}") {
                            if self.current().line > type_line {
                                break
                            }
                            target_text = target_text ++ valkyrie_token_text(self.current())
                            self.advance()
                        }
                    }
                    if target_text.length() > 0 {
                        assoc_names = valkyrie_push(assoc_names, valkyrie_token_text(assoc_tok))
                        assoc_types = valkyrie_push(assoc_types, target_text.trim())
                    }
                }
                self.consume_symbol(";")
                continue
            }
            let bad: ValkyrieToken = self.current()
            self.fail_with_arguments(bad, "valkyrie.parse.imply_body", [])
            return
        }
        let declared_members: [ValkyrieFunctionSyntaxId] = members.to_array()
        let mut trait_name_index: usize = 0
        while trait_name_index < trait_names.length() {
            self._trait_impls.push(ValkyrieTraitImpl {
                span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() },
                members: declared_members,
                owner_type: owner_type,
                trait_name: trait_names⁅trait_name_index⁆,
                namespace_path: self._namespace,
                assoc_names: assoc_names,
                assoc_types: assoc_types
            })
            trait_name_index = trait_name_index + 1
        }
    }

    micro parse_type_alias_declaration(mut self, is_private: bool) -> unit {
        let kw: ValkyrieToken = self.current()
        self.advance()
        let name_tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.type_alias_name", [])
            return
        }
        self.advance()
        let mut bounds: ArrayList<ValkyrieTypeBound> = ArrayList::new(0)
        let type_params: [utf8] = self.parse_type_parameters(bounds)
        self.parse_where_bounds(bounds)
        if self._failed { return }
        if !self.consume_symbol("=") {
            self.fail_with_arguments(self.current(), "valkyrie.parse.type_alias_equals", [])
            return
        }
        let annotation: ValkyrieTypeAnnotation = self.parse_type_annotation(true)
        let target: utf8 = annotation.text
        if target.length() == 0 && !self._failed {
            self.fail_with_arguments(self.current(), "valkyrie.parse.type_alias_target", [])
            return
        }
        self.consume_symbol(";")
        # 类型别名以结构声明承载，字段记录目标类型。
        let mut fields: [ValkyrieField] = []
        fields = valkyrie_push(fields, ValkyrieField {
            name: "target",
            ty: target,
            ty_syntax: annotation.syntax,
            is_mutable: false,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
        self._structures.push(ValkyrieStructure {
            is_alias: true,
            is_private: is_private,
            name: IdentifierNode { name: valkyrie_token_text(name_tok), span: name_tok.span },
            namespace_path: self._namespace,
            type_parameters: type_params,
            bounds: bounds.to_array(),
            fields: fields,
            is_class: false,
            attributes: [],
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    # ── 语句与块 ────────────────────────────────────────────────

    micro parse_block(mut self, role: ValkyrieBlockRole) -> i32 {
        if !self.expect_symbol("\{", "valkyrie.parse.block_open") {
            return -1
        }
        return self.parse_block_after_open(role)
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

    micro parse_block_after_open(mut self, role: ValkyrieBlockRole) -> i32 {
        let accepts_tail: bool = match role {
            case StatementBlock: false
            case ValueBlock: true
        }
        let open_stop: usize = self.previous_stop()
        # 使用左大括号起始位置（上一个 token 是 `{`）
        let mut open_start: usize = open_stop
        if self._cursor > 0 && self.significant_length() > 0 {
            open_start = self.syntax_token(self._cursor - 1).span.start
        }
        let mut stmt_ids: ArrayList<i32> = ArrayList::new(16)
        let mut has_tail: bool = false
        let mut tail: i32 = -1
        self._builder.begin_node(Block)
        while !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                let close_tok: ValkyrieToken = self.current()
                self.advance()
                self._builder.finish_node()
                return self.push_block(ValkyrieBlock {
                    statements: stmt_ids.to_array(),
                    has_tail: has_tail,
                    tail: tail,
                    span: ValkyrieSpan { start: open_start, stop: close_tok.span.stop }
                })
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
            if self.is_word("if") {
                if accepts_tail && self.if_construct_is_tail(false) {
                    let tail_expr: i32 = self.parse_if_expression()
                    if self._failed {
                        return -1
                    }
                    tail = tail_expr
                    has_tail = true
                    continue
                }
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
            if self.is_word("loop") {
                let stmt_id: i32 = self.parse_loop_in_statement()
                if stmt_id >= 0 {
                    stmt_ids.push(stmt_id)
                }
                continue
            }
            if self.is_word("break") {
                let tok: ValkyrieToken = self.current()
                self.advance()
                self.consume_symbol(";")
                let sid: i32 = self.push_statement(Break, tok.span)
                stmt_ids.push(sid)
                continue
            }
            if self.is_word("continue") {
                let tok: ValkyrieToken = self.current()
                self.advance()
                self.consume_symbol(";")
                let sid: i32 = self.push_statement(Continue, tok.span)
                stmt_ids.push(sid)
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
            if accepts_tail && self.is_symbol("\}") && !has_tail {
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
        if !self._failed {
            self.fail_with_arguments(self.current(), "valkyrie.parse.block_close", [])
        }
        self._builder.finish_node()
        return -1
    }

    micro push_assignment(mut self, lhs: i32, token: ValkyrieToken, rhs: i32, span: ValkyrieSpan) -> i32 {
        if valkyrie_token_text(token) == "=" {
            return self.push_statement(Assign { target: lhs, value: rhs }, span)
        }
        let call: i32 = self.push_expression_form(InfixCall {
            spelling: valkyrie_token_text(token), operator_span: token.span, left: lhs, right: rhs
        }, span, Infix)
        return self.push_statement(Expr { expr: call }, span)
    }

    micro is_assignment_operator(self) -> bool {
        return valkyrie_token_is_symbol(self.current()) && self.assignment_spelling(valkyrie_token_text(self.current()))
    }

    micro assignment_spelling(self, text: utf8) -> bool {
        return text == "=" || text == "+=" || text == "-=" || text == "*=" || text == "/=" || text == "%="
    }

    micro parse_let_statement(mut self) -> i32 {
        let kw: ValkyrieToken = self.current()
        self.advance()
        let mut is_mut: bool = false
        if self.is_word("mut") {
            is_mut = true
            self.advance()
        }
        let name_tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.let_name", [])
            return -1
        }
        self.advance()
        let mut ty: utf8 = ""
        let mut has_type: bool = false
        if self.consume_symbol(":") {
            has_type = true
            ty = self.parse_type_annotation(true).text
            if ty.length() == 0 && !self._failed {
                self.fail_with_arguments(self.current(), "valkyrie.parse.let_type", [])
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
            self.fail_with_arguments(self.current(), "valkyrie.parse.let_value", [])
            return -1
        }
        self.consume_symbol(";")
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        return self.push_statement(Let {
            is_mutable: is_mut,
            name: valkyrie_token_text(name_tok),
            ty: ty,
            has_type: has_type,
            has_init: has_init,
            init: init
        }, span)
    }

    micro parse_return_statement(mut self) -> i32 {
        self._builder.begin_node(ReturnStatement)
        let kw: ValkyrieToken = self.current()
        self.advance()
        let mut has_value: bool = false
        let mut value: i32 = -1
        if !self.is_symbol("\}") && !self.is_symbol(";") && !self.at_end()
            && self.current().line == kw.line {
            has_value = true
            value = self.parse_expression(0)
            if self._failed {
                self._builder.finish_node()
                return -1
            }
        }
        self.consume_symbol(";")
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        self._builder.finish_node()
        return self.push_statement(Return { has_value: has_value, value: value }, span)
    }

    micro parse_if_statement(mut self) -> i32 {
        let kw: ValkyrieToken = self.current()
        self.advance()
        let condition: i32 = self.parse_expression(0)
        if self._failed {
            return -1
        }
        let then_block: i32 = self.parse_block(StatementBlock)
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
                nested_ids = valkyrie_push(nested_ids, nested_stmt)
                else_block = self.push_block(ValkyrieBlock {
                    statements: nested_ids,
                    has_tail: false,
                    tail: -1,
                    span: span
                })
            }
            else {
                else_block = self.parse_block(StatementBlock)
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

    micro parse_loop_in_statement(mut self) -> i32 {
        let kw: ValkyrieToken = self.current()
        self.advance()
        let name_tok: ValkyrieToken = self.current()
        if !valkyrie_token_is_identifier(name_tok) {
            self.fail_with_arguments(name_tok, "valkyrie.parse.loop_name", [])
            return -1
        }
        self.advance()
        if !self.is_word("in") {
            self.fail_with_arguments(self.current(), "valkyrie.parse.loop_in", [])
            return -1
        }
        self.advance()
        let iterable: i32 = self.parse_expression(0)
        if self._failed {
            return -1
        }
        let body: i32 = self.parse_block(StatementBlock)
        if self._failed {
            return -1
        }
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        return self.push_statement(LoopIn { name: valkyrie_token_text(name_tok), iterable: iterable, body: body }, span)
    }

    micro parse_while_statement(mut self) -> i32 {
        let kw: ValkyrieToken = self.current()
        self.advance()
        let condition: i32 = self.parse_expression(0)
        if self._failed {
            return -1
        }
        let body: i32 = self.parse_block(StatementBlock)
        if self._failed {
            return -1
        }
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        return self.push_statement(While { condition: condition, body: body }, span)
    }
}
