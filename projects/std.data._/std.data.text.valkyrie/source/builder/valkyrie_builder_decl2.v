namespace std.data.text.valkyrie;

using std.data.text.{
    SyntaxNode, SyntaxTree, SyntaxTreeView, TextSource, new_syntax_tree_view
};
using std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.types::{Option, Some, None};

structure ValkyrieImplyAssoc {
    name: utf8
    target: utf8
}

imply ValkyrieAstBuilder {
    micro token_span(self, tok: ValkyrieBuilderToken) -> ValkyrieSpan {
        let start_scalar: usize = self.scalar_at(tok.start_byte)
        return self.span_here(start_scalar, tok.stop_byte)
    }

    micro build_namespace_declaration(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, attrs: [ValkyrieAttribute], is_first_decl: bool) -> unit {
        let tokens: [ValkyrieBuilderToken] = match node {
            case Node(kind, text_length, children): self.collect_tokens(children, node_byte)
            else: []
        }
        let mut index: usize = 1
        let mut primary: bool = false
        if index < tokens.length() && tokens⁅index⁆.text == "!" {
            primary = true
            index = index + 1
        }
        let mut path: utf8 = ""
        if index < tokens.length() && valkyrie_builder_token_is_identifier(tokens⁅index⁆) {
            path = tokens⁅index⁆.text
            index = index + 1
        }
        while index + 1 < tokens.length() && (tokens⁅index⁆.text == "." || tokens⁅index⁆.text == "::") && valkyrie_builder_token_is_identifier(tokens⁅index + 1⁆) {
            path = path ++ "." ++ tokens⁅index + 1⁆.text
            index = index + 2
        }
        let mut block_form: bool = false
        while index < tokens.length() {
            if tokens⁅index⁆.text == "\{" {
                block_form = true
            }
            index = index + 1
        }
        if primary {
            self._primary_namespace = true
        }
        if block_form {
            self._namespace_stack = valkyrie_push(self._namespace_stack, self._namespace)
            self._namespace = path
        } else {
            self._namespace = path
        }
        if self._root_namespace.length() == 0 {
            self._root_namespace = path
        }
        if is_first_decl && !block_form && attrs.length() > 0 {
            self._file_attributes = attrs
        }
    }

    micro build_using_declaration(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> unit {
        let tokens: [ValkyrieBuilderToken] = match node {
            case Node(kind, text_length, children): self.collect_tokens(children, node_byte)
            else: []
        }
        let mut index: usize = 1
        let mut primary: bool = false
        if index < tokens.length() && tokens⁅index⁆.text == "!" {
            primary = true
            index = index + 1
        }
        let mut path: utf8 = ""
        if index < tokens.length() && valkyrie_builder_token_is_identifier(tokens⁅index⁆) {
            path = tokens⁅index⁆.text
            index = index + 1
        }
        while index + 1 < tokens.length() && (tokens⁅index⁆.text == "." || tokens⁅index⁆.text == "::") && valkyrie_builder_token_is_identifier(tokens⁅index + 1⁆) {
            path = path ++ "." ++ tokens⁅index + 1⁆.text
            index = index + 2
        }
        let mut bindings: ArrayList<utf8> = ArrayList::new(0)
        let mut glob: bool = false
        if index + 1 < tokens.length() && (tokens⁅index⁆.text == "." || tokens⁅index⁆.text == "::") && tokens⁅index + 1⁆.text == "\{" {
            index = index + 2
            while index < tokens.length() {
                if tokens⁅index⁆.text == "\}" {
                    index = index + 1
                    break
                }
                if tokens⁅index⁆.text == "*" {
                    glob = true
                } else if valkyrie_builder_token_is_identifier(tokens⁅index⁆) {
                    bindings.push(tokens⁅index⁆.text)
                }
                index = index + 1
            }
        }
        let mut alias: utf8 = ""
        if index + 1 < tokens.length() && tokens⁅index⁆.text == "as" && valkyrie_builder_token_is_identifier(tokens⁅index + 1⁆) {
            alias = tokens⁅index + 1⁆.text
        }
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + node_len)
        self._imports.push(ValkyrieImport {
            path: path,
            bindings: bindings.to_array(),
            glob: glob,
            alias: alias,
            is_primary: primary,
            span: span
        })
    }

    # ── 声明 ────────────────────────────────────────────────────

    micro build_unite_declaration(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> unit {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut name: IdentifierNode = IdentifierNode { name: "", span: empty_span() }
        let mut type_parameters: [utf8] = []
        let mut bounds: ArrayList<ValkyrieTypeBound> = ArrayList::new(0)
        let mut variants: ArrayList<ValkyrieVariant> = ArrayList::new(0)
        let mut pending_attrs: ArrayList<ValkyrieAttribute> = ArrayList::new(0)
        let mut identifier_count: usize = 0
        match node {
            case Node(kind, text_length, children):
                let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                let mut running: bool = true
                while running {
                    match cursor.peek() {
                        case Some(_):
                            let child_byte: usize = cursor.peek_byte()
                            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                            let child_len: usize = syntax_node_length(child)
                            match child {
                                case Token(token_kind, token_length):
                                    let tok: ValkyrieBuilderToken = self.token_of(child, child_byte)
                                    if valkyrie_builder_token_is_identifier(tok) && identifier_count == 0 {
                                        identifier_count = 1
                                    } else if valkyrie_builder_token_is_identifier(tok) && identifier_count == 1 {
                                        let sigil: ValkyrieSpan = self.span_here(self.scalar_at(child_byte), child_byte + child_len)
                                        name = IdentifierNode { name: tok.text, span: sigil }
                                        identifier_count = 2
                                    }
                                case Node(child_kind, child_length, child_children):
                                    match child_kind {
                                        case TypeParameters:
                                            let info: ValkyrieTypeParameterList = self.build_type_parameters_node(child, child_byte)
                                            type_parameters = info.names
                                            let mut bi: usize = 0
                                            while bi < info.bounds.length() {
                                                bounds.push(info.bounds⁅bi⁆)
                                                bi = bi + 1
                                            }
                                        case WhereClause:
                                            self.collect_where_bounds(child, child_byte, bounds)
                                        case Attribute:
                                            pending_attrs.push(self.build_attribute(child, child_byte))
                                        case Variant:
                                            variants.push(self.build_variant_node(child, child_byte, pending_attrs.to_array()))
                                            pending_attrs = ArrayList::new(0)
                                        else:
                                            ()
                                    }
                                else:
                                    ()
                            }
                        case None:
                            running = false
                    }
                }
            else:
                ()
        }
        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + node_len)
        self._unites.push(ValkyrieUnite {
            name: name,
            namespace_path: self._namespace,
            type_parameters: type_parameters,
            bounds: bounds.to_array(),
            variants: variants.to_array(),
            span: span
        })
    }

    micro build_variant_node(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, attrs: [ValkyrieAttribute]) -> ValkyrieVariant {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut name: utf8 = ""
        let mut has_payload: bool = false
        let mut fields: ArrayList<ValkyrieField> = ArrayList::new(0)
        let mut positional_count: usize = 0
        match node {
            case Node(kind, text_length, children):
                let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                let mut named_seen: bool = false
                let mut running: bool = true
                while running {
                    match cursor.peek() {
                        case Some(_):
                            let child_byte: usize = cursor.peek_byte()
                            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                            match child {
                                case Token(token_kind, token_length):
                                    let tok: ValkyrieBuilderToken = self.token_of(child, child_byte)
                                    if tok.text == "\{" || tok.text == "(" {
                                        has_payload = true
                                    } else if !named_seen && valkyrie_builder_token_is_identifier(tok) {
                                        name = tok.text
                                        named_seen = true
                                    }
                                case Node(child_kind, child_length, child_children):
                                    match child_kind {
                                        case Field:
                                            let positional: bool = !self.field_node_is_named(child, child_byte)
                                            let positional_name: utf8 = if positional { "_{positional_count}" } else { "" }
                                            if positional {
                                                positional_count = positional_count + 1
                                            }
                                            fields.push(self.build_field_node(child, child_byte, positional_name))
                                        else:
                                            ()
                                    }
                                else:
                                    ()
                            }
                        case None:
                            running = false
                    }
                }
            else:
                ()
        }
        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + node_len)
        return ValkyrieVariant {
            name: name,
            attributes: attrs,
            fields: fields.to_array(),
            has_payload: has_payload,
            span: span
        }
    }

    micro build_enum_declaration(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> unit {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let tokens: [ValkyrieBuilderToken] = match node {
            case Node(kind, text_length, children): self.collect_tokens(children, node_byte)
            else: []
        }
        let mut name: IdentifierNode = IdentifierNode { name: "", span: empty_span() }
        let mut variants: ArrayList<utf8> = ArrayList::new(0)
        let mut identifier_count: usize = 0
        let mut in_body: bool = false
        let mut index: usize = 0
        while index < tokens.length() {
            let tok: ValkyrieBuilderToken = tokens⁅index⁆
            if tok.text == "\{" {
                in_body = true
            } else if tok.text == "\}" {
                in_body = false
            } else if valkyrie_builder_token_is_identifier(tok) {
                if identifier_count == 0 {
                    identifier_count = 1
                } else if identifier_count == 1 {
                    let name_span: ValkyrieSpan = self.token_span(tok)
                    name = IdentifierNode { name: tok.text, span: name_span }
                    identifier_count = 2
                } else if in_body {
                    variants.push(tok.text)
                }
            }
            index = index + 1
        }
        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + node_len)
        self._enums.push(ValkyrieEnum {
            name: name,
            namespace_path: self._namespace,
            variants: variants.to_array(),
            span: span
        })
    }

    micro build_flags_declaration(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> unit {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut name: IdentifierNode = IdentifierNode { name: "", span: empty_span() }
        let mut members: ArrayList<ValkyrieFlagMember> = ArrayList::new(0)
        let mut identifier_count: usize = 0
        match node {
            case Node(kind, text_length, children):
                let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                let mut running: bool = true
                while running {
                    match cursor.peek() {
                        case Some(_):
                            let child_byte: usize = cursor.peek_byte()
                            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                            let child_len: usize = syntax_node_length(child)
                            match child {
                                case Token(token_kind, token_length):
                                    let tok: ValkyrieBuilderToken = self.token_of(child, child_byte)
                                    if valkyrie_builder_token_is_identifier(tok) && identifier_count == 0 {
                                        identifier_count = 1
                                    } else if valkyrie_builder_token_is_identifier(tok) && identifier_count == 1 {
                                        let name_span: ValkyrieSpan = self.span_here(self.scalar_at(child_byte), child_byte + child_len)
                                        name = IdentifierNode { name: tok.text, span: name_span }
                                        identifier_count = 2
                                    }
                                case Node(child_kind, child_length, child_children):
                                    match child_kind {
                                        case FlagMember:
                                            members.push(self.build_flag_member_node(child, child_byte))
                                        else:
                                            ()
                                    }
                                else:
                                    ()
                            }
                        case None:
                            running = false
                    }
                }
            else:
                ()
        }
        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + node_len)
        self._flags.push(ValkyrieFlags {
            name: name,
            namespace_path: self._namespace,
            members: members.to_array(),
            span: span
        })
    }

    micro build_flag_member_node(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> ValkyrieFlagMember {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut name: utf8 = ""
        let mut value_expr: i32 = -1
        match node {
            case Node(kind, text_length, children):
                let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                let mut running: bool = true
                while running {
                    match cursor.peek() {
                        case Some(_):
                            let child_byte: usize = cursor.peek_byte()
                            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                            match child {
                                case Token(token_kind, token_length):
                                    if name.length() == 0 {
                                        let tok: ValkyrieBuilderToken = self.token_of(child, child_byte)
                                        if valkyrie_builder_token_is_identifier(tok) {
                                            name = tok.text
                                        }
                                    }
                                case Node(child_kind, child_length, child_children):
                                    if valkyrie_syntax_is_expression_kind(child_kind) {
                                        value_expr = self.build_expression_node(child, child_byte)
                                    }
                                else:
                                    ()
                            }
                        case None:
                            running = false
                    }
                }
            else:
                ()
        }
        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + node_len)
        return ValkyrieFlagMember { name: name, value_expr: value_expr, span: span }
    }

    micro build_constant_declaration(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> unit {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut name: IdentifierNode = IdentifierNode { name: "", span: empty_span() }
        let mut ty: utf8 = ""
        let mut ty_syntax: i32 = -1
        let mut has_type: bool = false
        let mut has_init: bool = false
        let mut init: i32 = -1
        let mut identifier_count: usize = 0
        match node {
            case Node(kind, text_length, children):
                let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                let mut running: bool = true
                while running {
                    match cursor.peek() {
                        case Some(_):
                            let child_byte: usize = cursor.peek_byte()
                            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                            let child_len: usize = syntax_node_length(child)
                            match child {
                                case Token(token_kind, token_length):
                                    let tok: ValkyrieBuilderToken = self.token_of(child, child_byte)
                                    if valkyrie_builder_token_is_identifier(tok) && identifier_count == 0 {
                                        identifier_count = 1
                                    } else if valkyrie_builder_token_is_identifier(tok) && identifier_count == 1 {
                                        let name_span: ValkyrieSpan = self.span_here(self.scalar_at(child_byte), child_byte + child_len)
                                        name = IdentifierNode { name: tok.text, span: name_span }
                                        identifier_count = 2
                                    } else if tok.text == ":" {
                                        has_type = true
                                    } else if tok.text == "=" {
                                        has_init = true
                                    }
                                case Node(child_kind, child_length, child_children):
                                    if valkyrie_syntax_is_type_kind(child_kind) {
                                        ty_syntax = self.build_type_node(child, child_byte)
                                        ty = self.render_type_syntax(ty_syntax)
                                    } else if valkyrie_syntax_is_expression_kind(child_kind) {
                                        init = self.build_expression_node(child, child_byte)
                                    }
                                else:
                                    ()
                            }
                        case None:
                            running = false
                    }
                }
            else:
                ()
        }
        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + node_len)
        self._constants.push(ValkyrieConstant {
            name: name,
            namespace_path: self._namespace,
            ty: ty,
            ty_syntax: ty_syntax,
            has_type: has_type,
            has_init: has_init,
            init: init,
            span: span
        })
    }

    micro build_trait_declaration(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> unit {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut name: IdentifierNode = IdentifierNode { name: "", span: empty_span() }
        let mut type_parameters: [utf8] = []
        let mut bounds: ArrayList<ValkyrieTypeBound> = ArrayList::new(0)
        let mut members: ArrayList<ValkyrieFunctionSyntaxId> = ArrayList::new(0)
        let mut assoc_names: ArrayList<utf8> = ArrayList::new(0)
        let mut identifier_count: usize = 0
        let mut owner_text: utf8 = ""
        let mut pending_attrs: ArrayList<ValkyrieAttribute> = ArrayList::new(0)
        let mut pending_private: bool = false
        match node {
            case Node(kind, text_length, children):
                let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                let mut running: bool = true
                while running {
                    match cursor.peek() {
                        case Some(_):
                            let child_byte: usize = cursor.peek_byte()
                            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                            let child_len: usize = syntax_node_length(child)
                            match child {
                                case Token(token_kind, token_length):
                                    let tok: ValkyrieBuilderToken = self.token_of(child, child_byte)
                                    if valkyrie_builder_token_is_identifier(tok) && identifier_count == 0 {
                                        identifier_count = 1
                                    } else if valkyrie_builder_token_is_identifier(tok) && identifier_count == 1 {
                                        let name_span: ValkyrieSpan = self.span_here(self.scalar_at(child_byte), child_byte + child_len)
                                        name = IdentifierNode { name: tok.text, span: name_span }
                                        identifier_count = 2
                                    } else if tok.text == "private" {
                                        pending_private = true
                                    }
                                case Node(child_kind, child_length, child_children):
                                    match child_kind {
                                        case TypeParameters:
                                            let info: ValkyrieTypeParameterList = self.build_type_parameters_node(child, child_byte)
                                            type_parameters = info.names
                                            let mut bi: usize = 0
                                            while bi < info.bounds.length() {
                                                bounds.push(info.bounds⁅bi⁆)
                                                bi = bi + 1
                                            }
                                            owner_text = self.owner_text_for(name.name, type_parameters)
                                        case WhereClause:
                                            self.collect_where_bounds(child, child_byte, bounds)
                                        case Attribute:
                                            pending_attrs.push(self.build_attribute(child, child_byte))
                                        case AssociatedType:
                                            let assoc_name: utf8 = self.associated_type_name(child, child_byte)
                                            if assoc_name.length() > 0 {
                                                assoc_names.push(assoc_name)
                                            }
                                            pending_attrs = ArrayList::new(0)
                                            pending_private = false
                                        case Function:
                                            if owner_text.length() == 0 {
                                                owner_text = self.owner_text_for(name.name, type_parameters)
                                            }
                                            let member_attrs: [ValkyrieAttribute] = pending_attrs.to_array()
                                            pending_attrs = ArrayList::new(0)
                                            let member_private: bool = pending_private
                                            pending_private = false
                                            self.build_named_function(child, child_byte, owner_text, member_attrs, member_private)
                                            members.push(ValkyrieFunctionSyntaxId { index: self._functions.length() - 1 })
                                        else:
                                            ()
                                    }
                                else:
                                    ()
                            }
                        case None:
                            running = false
                    }
                }
            else:
                ()
        }
        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + node_len)
        self._traits.push(ValkyrieTrait {
            members: members.to_array(),
            name: name,
            namespace_path: self._namespace,
            type_parameters: type_parameters,
            bounds: bounds.to_array(),
            assoc_names: assoc_names.to_array(),
            span: span
        })
    }

    micro associated_type_name(self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> utf8 {
        let tokens: [ValkyrieBuilderToken] = match node {
            case Node(kind, text_length, children): self.collect_tokens(children, node_byte)
            else: []
        }
        if tokens.length() >= 2 && valkyrie_builder_token_is_identifier(tokens⁅1⁆) {
            return tokens⁅1⁆.text
        }
        return ""
    }

    micro build_imply_assoc(self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> ValkyrieImplyAssoc {
        let tokens: [ValkyrieBuilderToken] = match node {
            case Node(kind, text_length, children): self.collect_tokens(children, node_byte)
            else: []
        }
        let mut name: utf8 = ""
        let mut target: utf8 = ""
        let mut index: usize = 1
        if index < tokens.length() && valkyrie_builder_token_is_identifier(tokens⁅index⁆) {
            name = tokens⁅index⁆.text
            index = index + 1
            if index < tokens.length() && tokens⁅index⁆.text == "=" {
                index = index + 1
                while index < tokens.length() && tokens⁅index⁆.text != ";" {
                    target = target ++ tokens⁅index⁆.text
                    index = index + 1
                }
            }
        }
        return ValkyrieImplyAssoc { name: name, target: target }
    }

    micro build_imply_declaration(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> unit {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let tokens: [ValkyrieBuilderToken] = match node {
            case Node(kind, text_length, children): self.collect_tokens(children, node_byte)
            else: []
        }
        let mut owner_type: utf8 = ""
        let mut trait_names: ArrayList<utf8> = ArrayList::new(0)
        let mut token_index: usize = 0
        if tokens.length() >= 2 {
            let target_index: usize = 1
            let tuple_owner: bool = tokens⁅target_index⁆.text == "("
            let owner_start_byte: usize = tokens⁅target_index⁆.start_byte
            let mut scan_index: usize = if tuple_owner { target_index } else { target_index + 1 }
            let mut depth: i32 = 0
            let mut owner_stop_byte: usize = tokens⁅target_index⁆.stop_byte
            while scan_index < tokens.length() {
                let tok: ValkyrieBuilderToken = tokens⁅scan_index⁆
                if depth == 0 && (tok.text == "\{" || tok.text == ":") {
                    owner_stop_byte = tok.start_byte
                    break
                }
                let text: utf8 = tok.text
                if text == "<" || text == "⟨" || text == "(" || text == "[" {
                    depth = depth + 1
                } else if text == ">" || text == "⟩" || text == ")" || text == "]" {
                    if depth > 0 {
                        depth = depth - 1
                    }
                }
                owner_stop_byte = tok.stop_byte
                scan_index = scan_index + 1
            }
            if owner_stop_byte > owner_start_byte {
                owner_type = self.raw_slice(owner_start_byte, owner_stop_byte - owner_start_byte).trim()
            }
            token_index = scan_index
            if token_index < tokens.length() && tokens⁅token_index⁆.text == ":" {
                token_index = token_index + 1
                let mut trait_depth: i32 = 0
                let mut segment: utf8 = ""
                while token_index < tokens.length() {
                    let tok: ValkyrieBuilderToken = tokens⁅token_index⁆
                    let text: utf8 = tok.text
                    if trait_depth == 0 && text == "\{" {
                        break
                    }
                    if text == "<" || text == "⟨" || text == "(" || text == "[" {
                        trait_depth = trait_depth + 1
                        segment = segment ++ text
                    } else if text == ">" || text == "⟩" || text == ")" || text == "]" {
                        if trait_depth > 0 {
                            trait_depth = trait_depth - 1
                        }
                        segment = segment ++ text
                    } else if trait_depth == 0 && (text == "+" || text == "&") {
                        let trimmed: utf8 = segment.trim()
                        if trimmed.length() > 0 {
                            trait_names.push(trimmed)
                        }
                        segment = ""
                    } else {
                        segment = segment ++ text
                    }
                    token_index = token_index + 1
                }
                let final_segment: utf8 = segment.trim()
                if token_index >= tokens.length() || (token_index < tokens.length() && tokens⁅token_index⁆.text == "\{" && final_segment.length() > 0) {
                    if final_segment.length() > 0 {
                        trait_names.push(final_segment)
                    }
                }
            }
        }
        let mut members: ArrayList<ValkyrieFunctionSyntaxId> = ArrayList::new(0)
        let mut assoc_names: ArrayList<utf8> = ArrayList::new(0)
        let mut assoc_types: ArrayList<utf8> = ArrayList::new(0)
        let mut pending_attrs: ArrayList<ValkyrieAttribute> = ArrayList::new(0)
        let mut pending_private: bool = false
        match node {
            case Node(kind, text_length, children):
                let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                let mut running: bool = true
                while running {
                    match cursor.peek() {
                        case Some(_):
                            let child_byte: usize = cursor.peek_byte()
                            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                            match child {
                                case Token(token_kind, token_length):
                                    let tok: ValkyrieBuilderToken = self.token_of(child, child_byte)
                                    if tok.text == "private" {
                                        pending_private = true
                                    }
                                case Node(child_kind, child_length, child_children):
                                    match child_kind {
                                        case Attribute:
                                            pending_attrs.push(self.build_attribute(child, child_byte))
                                        case AssociatedType:
                                            let assoc: ValkyrieImplyAssoc = self.build_imply_assoc(child, child_byte)
                                            let trimmed: utf8 = assoc.target.trim()
                                            if assoc.name.length() > 0 && trimmed.length() > 0 {
                                                assoc_names.push(assoc.name)
                                                assoc_types.push(trimmed)
                                            }
                                            pending_attrs = ArrayList::new(0)
                                            pending_private = false
                                        case Function:
                                            let member_attrs: [ValkyrieAttribute] = pending_attrs.to_array()
                                            pending_attrs = ArrayList::new(0)
                                            let member_private: bool = pending_private
                                            pending_private = false
                                            self.build_named_function(child, child_byte, owner_type, member_attrs, member_private)
                                            members.push(ValkyrieFunctionSyntaxId { index: self._functions.length() - 1 })
                                        else:
                                            ()
                                    }
                                else:
                                    ()
                            }
                        case None:
                            running = false
                    }
                }
            else:
                ()
        }
        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + node_len)
        let declared_members: [ValkyrieFunctionSyntaxId] = members.to_array()
        let assoc_names_array: [utf8] = assoc_names.to_array()
        let assoc_types_array: [utf8] = assoc_types.to_array()
        let mut trait_index: usize = 0
        while trait_index < trait_names.length() {
            self._trait_impls.push(ValkyrieTraitImpl {
                span: span,
                members: declared_members,
                owner_type: owner_type,
                trait_name: trait_names⁅trait_index⁆,
                namespace_path: self._namespace,
                assoc_names: assoc_names_array,
                assoc_types: assoc_types_array
            })
            trait_index = trait_index + 1
        }
    }

    micro build_type_alias_declaration(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, is_private: bool) -> unit {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut name: IdentifierNode = IdentifierNode { name: "", span: empty_span() }
        let mut type_parameters: [utf8] = []
        let mut bounds: ArrayList<ValkyrieTypeBound> = ArrayList::new(0)
        let mut target_text: utf8 = ""
        let mut target_syntax: i32 = -1
        let mut identifier_count: usize = 0
        match node {
            case Node(kind, text_length, children):
                let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                let mut running: bool = true
                while running {
                    match cursor.peek() {
                        case Some(_):
                            let child_byte: usize = cursor.peek_byte()
                            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                            let child_len: usize = syntax_node_length(child)
                            match child {
                                case Token(token_kind, token_length):
                                    let tok: ValkyrieBuilderToken = self.token_of(child, child_byte)
                                    if valkyrie_builder_token_is_identifier(tok) && identifier_count == 0 {
                                        identifier_count = 1
                                    } else if valkyrie_builder_token_is_identifier(tok) && identifier_count == 1 {
                                        let name_span: ValkyrieSpan = self.span_here(self.scalar_at(child_byte), child_byte + child_len)
                                        name = IdentifierNode { name: tok.text, span: name_span }
                                        identifier_count = 2
                                    }
                                case Node(child_kind, child_length, child_children):
                                    match child_kind {
                                        case TypeParameters:
                                            let info: ValkyrieTypeParameterList = self.build_type_parameters_node(child, child_byte)
                                            type_parameters = info.names
                                            let mut bi: usize = 0
                                            while bi < info.bounds.length() {
                                                bounds.push(info.bounds⁅bi⁆)
                                                bi = bi + 1
                                            }
                                        case WhereClause:
                                            self.collect_where_bounds(child, child_byte, bounds)
                                        else:
                                            if valkyrie_syntax_is_type_kind(child_kind) {
                                                target_syntax = self.build_type_node(child, child_byte)
                                                target_text = self.render_type_syntax(target_syntax)
                                            }
                                    }
                                else:
                                    ()
                            }
                        case None:
                            running = false
                    }
                }
            else:
                ()
        }
        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + node_len)
        let mut fields: ArrayList<ValkyrieField> = ArrayList::new(0)
        fields.push(ValkyrieField {
            name: "target",
            ty: target_text,
            ty_syntax: target_syntax,
            is_mutable: false,
            span: span
        })
        self._structures.push(ValkyrieStructure {
            is_alias: true,
            is_private: is_private,
            name: name,
            namespace_path: self._namespace,
            type_parameters: type_parameters,
            bounds: bounds.to_array(),
            fields: fields.to_array(),
            is_class: false,
            attributes: [],
            span: span
        })
    }

    # ── 文件与声明包装 ──────────────────────────────────────────

    micro build_declaration_wrapper(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, is_first_decl: bool) -> bool {
        let mut attrs: ArrayList<ValkyrieAttribute> = ArrayList::new(0)
        let mut is_private: bool = false
        let mut had_decl: bool = false
        let mut is_namespace_decl: bool = false
        match node {
            case Node(kind, text_length, children):
                let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                let mut running: bool = true
                while running {
                    match cursor.peek() {
                        case Some(_):
                            let child_byte: usize = cursor.peek_byte()
                            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                            match child {
                                case Token(token_kind, token_length):
                                    let tok: ValkyrieBuilderToken = self.token_of(child, child_byte)
                                    if tok.text == "private" {
                                        is_private = true
                                    }
                                case Node(child_kind, child_length, child_children):
                                    match child_kind {
                                        case Attribute:
                                            attrs.push(self.build_attribute(child, child_byte))
                                        case NamespaceDeclaration:
                                            is_namespace_decl = true
                                            had_decl = true
                                            self.build_namespace_declaration(child, child_byte, attrs.to_array(), is_first_decl)
                                        case UsingDeclaration:
                                            had_decl = true
                                            self.build_using_declaration(child, child_byte)
                                        case Function:
                                            had_decl = true
                                            self.build_named_function(child, child_byte, "", attrs.to_array(), is_private)
                                        case StructureDeclaration:
                                            had_decl = true
                                            self.build_structure_declaration(child, child_byte, attrs.to_array(), is_private)
                                        case UniteDeclaration:
                                            had_decl = true
                                            self.build_unite_declaration(child, child_byte)
                                        case EnumDeclaration:
                                            had_decl = true
                                            self.build_enum_declaration(child, child_byte)
                                        case FlagsDeclaration:
                                            had_decl = true
                                            self.build_flags_declaration(child, child_byte)
                                        case ConstantDeclaration:
                                            had_decl = true
                                            self.build_constant_declaration(child, child_byte)
                                        case TraitDeclaration:
                                            had_decl = true
                                            self.build_trait_declaration(child, child_byte)
                                        case ImplyDeclaration:
                                            had_decl = true
                                            self.build_imply_declaration(child, child_byte)
                                        case TypeAliasDeclaration:
                                            had_decl = true
                                            self.build_type_alias_declaration(child, child_byte, is_private)
                                        case MacroDefinition:
                                            had_decl = true
                                            self.build_macro_definition(child, child_byte, attrs.to_array(), is_private)
                                        else:
                                            ()
                                    }
                                else:
                                    ()
                            }
                        case None:
                            running = false
                    }
                }
            else:
                ()
        }
        return had_decl
    }

    micro build_macro_definition(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, attrs: [ValkyrieAttribute], is_private: bool) -> unit {
        match node {
            case Node(kind, text_length, children):
                let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                let mut running: bool = true
                while running {
                    match cursor.peek() {
                        case Some(_):
                            let child_byte: usize = cursor.peek_byte()
                            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                            match child {
                                case Node(child_kind, child_length, child_children):
                                    match child_kind {
                                        case Function:
                                            self.build_named_function(child, child_byte, "", attrs, is_private)
                                        else:
                                            ()
                                    }
                                else:
                                    ()
                            }
                        case None:
                            running = false
                    }
                }
            else:
                ()
        }
    }

    micro build_file(mut self, root: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>) -> unit {
        match root {
            case Node(kind, text_length, children):
                let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, 0)
                let mut first_decl: bool = true
                let mut running: bool = true
                while running {
                    match cursor.peek() {
                        case Some(_):
                            let child_byte: usize = cursor.peek_byte()
                            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                            match child {
                                case Token(token_kind, token_length):
                                    let tok: ValkyrieBuilderToken = self.token_of(child, child_byte)
                                    if tok.text == "\}" {
                                        if self._namespace_stack.length() > 0 {
                                            self._namespace = self._namespace_stack⁅self._namespace_stack.length() - 1⁆
                                            self._namespace_stack = valkyrie_drop_last_text(self._namespace_stack)
                                        }
                                    }
                                case Node(child_kind, child_length, child_children):
                                    match child_kind {
                                        case Declaration:
                                            self.build_declaration_wrapper(child, child_byte, first_decl)
                                            first_decl = false
                                        else:
                                            ()
                                    }
                                else:
                                    ()
                            }
                        case None:
                            running = false
                    }
                }
            else:
                ()
        }
    }
}