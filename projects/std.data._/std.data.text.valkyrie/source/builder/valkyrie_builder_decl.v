namespace std.data.text.valkyrie;

using std.data.text.{
    SyntaxNode, SyntaxTree, SyntaxTreeView, TextSource, new_syntax_tree_view
};
using std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.types::{Option, Some, None};

imply ValkyrieAstBuilder {
    # ── 属性 ────────────────────────────────────────────────────

    micro build_attribute_argument(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> ValkyrieAttributeArgument {
        let node_len: usize = syntax_node_length(node)
        let mut label: utf8 = ""
        let mut expression: i32 = -1
        match node {
            case Node(kind, text_length, children):
                let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                let mut first: bool = true
                let mut running: bool = true
                while running {
                    match cursor.peek() {
                        case Some(_):
                            let child_byte: usize = cursor.peek_byte()
                            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                            match child {
                                case Token(token_kind, token_length):
                                    if first {
                                        let tok: ValkyrieBuilderToken = self.token_of(child, child_byte)
                                        if valkyrie_builder_token_is_identifier(tok) {
                                            label = tok.text
                                        }
                                    }
                                case Node(child_kind, child_length, child_children):
                                    if valkyrie_syntax_is_expression_kind(child_kind) {
                                        expression = self.build_expression_node(child, child_byte)
                                    }
                                else:
                                    ()
                            }
                            first = false
                        case None:
                            running = false
                    }
                }
            else:
                ()
        }
        let start_scalar: usize = self.scalar_at(node_byte)
        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + node_len)
        return ValkyrieAttributeArgument { label: label, expression: expression, span: span }
    }

    micro build_attribute(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> ValkyrieAttribute {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut name: utf8 = ""
        let mut args: ArrayList<ValkyrieAttributeArgument> = ArrayList::new(0)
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
                                    match child_kind {
                                        case AttributeArgument:
                                            args.push(self.build_attribute_argument(child, child_byte))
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
        let attribute: ValkyrieAttribute = ValkyrieAttribute {
            name: name,
            arguments: args.to_array(),
            span: span
        }
        self._attributes.push(attribute)
        return attribute
    }

    # ── 类型参数与约束 ──────────────────────────────────────────

    micro build_bound_arguments_node(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> [ValkyrieBoundArgument] {
        let mut arguments: ArrayList<ValkyrieBoundArgument> = ArrayList::new(2)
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
                                        case BoundArgument:
                                            let arg_start_scalar: usize = self.scalar_at(child_byte)
                                            let mut label: utf8 = ""
                                            let mut ty_text: utf8 = ""
                                            let mut inner: ValkyrieChildCursor = ValkyrieChildCursor::new(child_children, child_byte)
                                            let mut inner_running: bool = true
                                            while inner_running {
                                                match inner.peek() {
                                                    case Some(_):
                                                        let inner_byte: usize = inner.peek_byte()
                                                        let item: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = inner.next().unwrap()
                                                        match item {
                                                            case Token(token_kind, token_length):
                                                                let tok: ValkyrieBuilderToken = self.token_of(item, inner_byte)
                                                                if label.length() == 0 && valkyrie_builder_token_is_identifier(tok) {
                                                                    label = tok.text
                                                                }
                                                            case Node(type_kind, type_length, type_children):
                                                                if valkyrie_syntax_is_type_kind(type_kind) {
                                                                    let type_id: i32 = self.build_type_node(item, inner_byte)
                                                                    ty_text = self.render_type_syntax(type_id)
                                                                }
                                                            else:
                                                                ()
                                                        }
                                                    case None:
                                                        inner_running = false
                                                }
                                            }
                                            let arg_span: ValkyrieSpan = self.span_here(arg_start_scalar, child_byte + child_length)
                                            arguments.push(ValkyrieBoundArgument { label: label, ty: ty_text, span: arg_span })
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
        return arguments.to_array()
    }

    # 在容器（BoundsClause / WherePredicate）的直接子项中收集 TypeBound 节点。
    micro collect_type_bounds(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, parameter: utf8, mut bounds: ArrayList<ValkyrieTypeBound>) -> unit {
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
                                        case TypeBound:
                                            let bound_start_scalar: usize = self.scalar_at(child_byte)
                                            let mut trait_name: utf8 = ""
                                            let mut arguments: [ValkyrieBoundArgument] = []
                                            let mut inner: ValkyrieChildCursor = ValkyrieChildCursor::new(child_children, child_byte)
                                            let mut inner_running: bool = true
                                            while inner_running {
                                                match inner.peek() {
                                                    case Some(_):
                                                        let inner_byte: usize = inner.peek_byte()
                                                        let item: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = inner.next().unwrap()
                                                        match item {
                                                            case Token(token_kind, token_length):
                                                                let tok: ValkyrieBuilderToken = self.token_of(item, inner_byte)
                                                                if valkyrie_builder_token_is_identifier(tok) {
                                                                    if trait_name.length() > 0 {
                                                                        trait_name = trait_name ++ "."
                                                                    }
                                                                    trait_name = trait_name ++ tok.text
                                                                }
                                                            case Node(arg_kind, arg_length, arg_children):
                                                                match arg_kind {
                                                                    case BoundArguments:
                                                                        arguments = self.build_bound_arguments_node(item, inner_byte)
                                                                    else:
                                                                        ()
                                                                }
                                                            else:
                                                                ()
                                                        }
                                                    case None:
                                                        inner_running = false
                                                }
                                            }
                                            let bound_span: ValkyrieSpan = self.span_here(bound_start_scalar, child_byte + child_length)
                                            bounds.push(ValkyrieTypeBound {
                                                parameter: parameter,
                                                trait_name: trait_name,
                                                arguments: arguments,
                                                span: bound_span
                                            })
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

    micro collect_where_bounds(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, mut bounds: ArrayList<ValkyrieTypeBound>) -> unit {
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
                                        case WherePredicate:
                                            let mut parameter: utf8 = ""
                                            let mut inner: ValkyrieChildCursor = ValkyrieChildCursor::new(child_children, child_byte)
                                            let mut inner_running: bool = true
                                            while inner_running {
                                                match inner.peek() {
                                                    case Some(_):
                                                        let inner_byte: usize = inner.peek_byte()
                                                        let item: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = inner.next().unwrap()
                                                        match item {
                                                            case Token(token_kind, token_length):
                                                                if parameter.length() == 0 {
                                                                    let tok: ValkyrieBuilderToken = self.token_of(item, inner_byte)
                                                                    if valkyrie_builder_token_is_identifier(tok) {
                                                                        parameter = tok.text
                                                                    }
                                                                }
                                                            else:
                                                                ()
                                                        }
                                                    case None:
                                                        inner_running = false
                                                }
                                            }
                                            self.collect_type_bounds(child, child_byte, parameter, bounds)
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

    micro build_type_parameters_node(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> ValkyrieTypeParameterList {
        let mut names: ArrayList<utf8> = ArrayList::new(2)
        let mut bounds: ArrayList<ValkyrieTypeBound> = ArrayList::new(0)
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
                                        case TypeParameter:
                                            let mut name: utf8 = ""
                                            let mut inner: ValkyrieChildCursor = ValkyrieChildCursor::new(child_children, child_byte)
                                            let mut inner_running: bool = true
                                            while inner_running {
                                                match inner.peek() {
                                                    case Some(_):
                                                        let inner_byte: usize = inner.peek_byte()
                                                        let item: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = inner.next().unwrap()
                                                        match item {
                                                            case Token(token_kind, token_length):
                                                                if name.length() == 0 {
                                                                    let tok: ValkyrieBuilderToken = self.token_of(item, inner_byte)
                                                                    if valkyrie_builder_token_is_identifier(tok) {
                                                                        name = tok.text
                                                                    }
                                                                }
                                                            case Node(inner_kind, inner_length, inner_children):
                                                                match inner_kind {
                                                                    case BoundsClause:
                                                                        self.collect_type_bounds(item, inner_byte, name, bounds)
                                                                    else:
                                                                        ()
                                                                }
                                                            else:
                                                                ()
                                                        }
                                                    case None:
                                                        inner_running = false
                                                }
                                            }
                                            names.push(name)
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
        return ValkyrieTypeParameterList { names: names.to_array(), bounds: bounds.to_array() }
    }

    # ── 参数 ────────────────────────────────────────────────────

    micro build_parameter_node(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, lambda_context: bool) -> ValkyrieParameter {
        let node_len: usize = syntax_node_length(node)
        let mut name: utf8 = ""
        let mut name_span: ValkyrieSpan = empty_span()
        let mut ty: utf8 = ""
        let mut ty_syntax: i32 = -1
        let mut is_mutable: bool = false
        let mut default_text: utf8 = ""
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
                                    if tok.text == "mut" {
                                        is_mutable = true
                                    }
                                case Node(child_kind, child_length, child_children):
                                    match child_kind {
                                        case ParameterName:
                                            let inner_start: usize = self.scalar_at(child_byte)
                                            let inner_tokens: [ValkyrieBuilderToken] = self.collect_tokens(child_children, child_byte)
                                            if inner_tokens.length() > 0 {
                                                name = inner_tokens⁅0⁆.text
                                            }
                                            name_span = self.span_here(inner_start, child_byte + child_length)
                                        case ParameterType:
                                            let mut inner: ValkyrieChildCursor = ValkyrieChildCursor::new(child_children, child_byte)
                                            let mut inner_running: bool = true
                                            while inner_running {
                                                match inner.peek() {
                                                    case Some(_):
                                                        let inner_byte: usize = inner.peek_byte()
                                                        let item: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = inner.next().unwrap()
                                                        match item {
                                                            case Node(type_kind, type_length, type_children):
                                                                if valkyrie_syntax_is_type_kind(type_kind) {
                                                                    ty_syntax = self.build_type_node(item, inner_byte)
                                                                    ty = self.render_type_syntax(ty_syntax)
                                                                }
                                                            else:
                                                                ()
                                                        }
                                                    case None:
                                                        inner_running = false
                                                }
                                            }
                                        else:
                                            if valkyrie_syntax_is_expression_kind(child_kind) {
                                                self.build_expression_node(child, child_byte)
                                                if !lambda_context {
                                                    default_text = self.raw_slice(child_byte, child_len)
                                                }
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
        let start_scalar: usize = if name_span.start > 0 || name_span.stop > 0 { name_span.start } else { self.scalar_at(node_byte) }
        let stop_scalar: usize = self.scalar_at(node_byte + node_len)
        let param_span: ValkyrieSpan = ValkyrieSpan { start: start_scalar, stop: stop_scalar }
        return ValkyrieParameter {
            name: IdentifierNode { name: name, span: name_span },
            ty: ty,
            ty_syntax: ty_syntax,
            is_mutable: is_mutable,
            is_self: !lambda_context && name == "self",
            default_text: default_text,
            span: param_span
        }
    }

    # ── 函数 ────────────────────────────────────────────────────

    micro build_named_function(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, owner_type: utf8, attrs: [ValkyrieAttribute], is_private: bool) -> unit {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut keyword: utf8 = "micro"
        let mut name: IdentifierNode = IdentifierNode { name: "", span: empty_span() }
        let mut type_parameters: [utf8] = []
        let mut bounds: ArrayList<ValkyrieTypeBound> = ArrayList::new(0)
        let mut parameters: ArrayList<ValkyrieParameter> = ArrayList::new(0)
        let mut return_type: utf8 = "unit"
        let mut return_type_syntax: i32 = -1
        let mut has_body: bool = false
        let mut body_block: i32 = -1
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
                                        case FunctionKeyword:
                                            let toks: [ValkyrieBuilderToken] = self.collect_tokens(child_children, child_byte)
                                            if toks.length() > 0 {
                                                keyword = toks⁅0⁆.text
                                            }
                                        case FunctionName:
                                            let name_start: usize = self.scalar_at(child_byte)
                                            let toks: [ValkyrieBuilderToken] = self.collect_tokens(child_children, child_byte)
                                            if toks.length() > 0 {
                                                let name_span: ValkyrieSpan = self.span_here(name_start, child_byte + child_length)
                                                name = IdentifierNode { name: toks⁅0⁆.text, span: name_span }
                                            }
                                        case TypeParameters:
                                            let params_info: ValkyrieTypeParameterList = self.build_type_parameters_node(child, child_byte)
                                            type_parameters = params_info.names
                                            let mut bi: usize = 0
                                            while bi < params_info.bounds.length() {
                                                bounds.push(params_info.bounds⁅bi⁆)
                                                bi = bi + 1
                                            }
                                        case ParameterList:
                                            let mut inner: ValkyrieChildCursor = ValkyrieChildCursor::new(child_children, child_byte)
                                            let mut inner_running: bool = true
                                            while inner_running {
                                                match inner.peek() {
                                                    case Some(_):
                                                        let inner_byte: usize = inner.peek_byte()
                                                        let item: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = inner.next().unwrap()
                                                        match item {
                                                            case Node(param_kind, param_length, param_children):
                                                                match param_kind {
                                                                    case Parameter:
                                                                        parameters.push(self.build_parameter_node(item, inner_byte, false))
                                                                    else:
                                                                        ()
                                                                }
                                                            else:
                                                                ()
                                                        }
                                                    case None:
                                                        inner_running = false
                                                }
                                            }
                                        case ReturnType:
                                            let mut inner: ValkyrieChildCursor = ValkyrieChildCursor::new(child_children, child_byte)
                                            let mut inner_running: bool = true
                                            while inner_running {
                                                match inner.peek() {
                                                    case Some(_):
                                                        let inner_byte: usize = inner.peek_byte()
                                                        let item: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = inner.next().unwrap()
                                                        match item {
                                                            case Node(type_kind, type_length, type_children):
                                                                if valkyrie_syntax_is_type_kind(type_kind) {
                                                                    return_type_syntax = self.build_type_node(item, inner_byte)
                                                                    return_type = self.render_type_syntax(return_type_syntax)
                                                                }
                                                            else:
                                                                ()
                                                        }
                                                    case None:
                                                        inner_running = false
                                                }
                                            }
                                        case WhereClause:
                                            self.collect_where_bounds(child, child_byte, bounds)
                                        case Block:
                                            let saved_owner: utf8 = self._lambda_owner_type
                                            let saved_params: [utf8] = self._lambda_type_parameters
                                            self._lambda_owner_type = owner_type
                                            self._lambda_type_parameters = type_parameters
                                            body_block = self.build_block_node(child, child_byte, true)
                                            self._lambda_owner_type = saved_owner
                                            self._lambda_type_parameters = saved_params
                                            has_body = true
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
        self._functions.push(ValkyrieFunction {
            name: name,
            keyword: keyword,
            form: valkyrie_function_form_from_keyword(keyword),
            owner_type: owner_type,
            namespace_path: self._namespace,
            type_parameters: type_parameters,
            parameters: parameters.to_array(),
            return_type: return_type,
            return_type_syntax: return_type_syntax,
            bounds: bounds.to_array(),
            has_body: has_body,
            body_block: body_block,
            attributes: attrs,
            is_private: is_private,
            is_lambda: false,
            span: span
        })
    }

    # ── 字段与结构 ──────────────────────────────────────────────

    micro build_field_node(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, positional_name: utf8) -> ValkyrieField {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut name: utf8 = positional_name
        let mut named: bool = false
        let mut ty: utf8 = ""
        let mut ty_syntax: i32 = -1
        match node {
            case Node(kind, text_length, children):
                let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                let mut first: bool = true
                let mut running: bool = true
                while running {
                    match cursor.peek() {
                        case Some(_):
                            let child_byte: usize = cursor.peek_byte()
                            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                            match child {
                                case Token(token_kind, token_length):
                                    if first {
                                        let tok: ValkyrieBuilderToken = self.token_of(child, child_byte)
                                        if valkyrie_builder_token_is_identifier(tok) {
                                            named = true
                                            name = tok.text
                                        }
                                    }
                                case Node(child_kind, child_length, child_children):
                                    if valkyrie_syntax_is_type_kind(child_kind) {
                                        ty_syntax = self.build_type_node(child, child_byte)
                                        ty = self.render_type_syntax(ty_syntax)
                                    } else if valkyrie_syntax_is_expression_kind(child_kind) {
                                        self.build_expression_node(child, child_byte)
                                    }
                                else:
                                    ()
                            }
                            first = false
                        case None:
                            running = false
                    }
                }
            else:
                ()
        }
        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + node_len)
        return ValkyrieField {
            name: name,
            ty: ty,
            ty_syntax: ty_syntax,
            is_mutable: false,
            span: span
        }
    }

    micro build_structure_declaration(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, attrs: [ValkyrieAttribute], is_private: bool) -> unit {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut keyword: utf8 = ""
        let mut name: IdentifierNode = IdentifierNode { name: "", span: empty_span() }
        let mut type_parameters: [utf8] = []
        let mut bounds: ArrayList<ValkyrieTypeBound> = ArrayList::new(0)
        let mut fields: ArrayList<ValkyrieField> = ArrayList::new(0)
        let mut positional_count: usize = 0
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
                                    if valkyrie_builder_token_is_identifier(tok) && identifier_count < 2 {
                                        if identifier_count == 0 {
                                            keyword = tok.text
                                        } else {
                                            let name_start: usize = self.scalar_at(child_byte)
                                            let name_span: ValkyrieSpan = self.span_here(name_start, child_byte + child_len)
                                            name = IdentifierNode { name: tok.text, span: name_span }
                                        }
                                        identifier_count = identifier_count + 1
                                    }
                                case Node(child_kind, child_length, child_children):
                                    match child_kind {
                                        case TypeParameters:
                                            let params_info: ValkyrieTypeParameterList = self.build_type_parameters_node(child, child_byte)
                                            type_parameters = params_info.names
                                            let mut bi: usize = 0
                                            while bi < params_info.bounds.length() {
                                                bounds.push(params_info.bounds⁅bi⁆)
                                                bi = bi + 1
                                            }
                                        case WhereClause:
                                            self.collect_where_bounds(child, child_byte, bounds)
                                        case Field:
                                            let positional: bool = !self.field_node_is_named(child, child_byte)
                                            let positional_name: utf8 = if positional { "_{positional_count}" } else { "" }
                                            if positional {
                                                positional_count = positional_count + 1
                                            }
                                            fields.push(self.build_field_node(child, child_byte, positional_name))
                                        case Attribute:
                                            pending_attrs.push(self.build_attribute(child, child_byte))
                                        case Function:
                                            let owner_text: utf8 = self.owner_text_for(name.name, type_parameters)
                                            let member_attrs: [ValkyrieAttribute] = pending_attrs.to_array()
                                            pending_attrs = ArrayList::new(0)
                                            self.build_named_function(child, child_byte, owner_text, member_attrs, false)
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
        self._structures.push(ValkyrieStructure {
            is_alias: false,
            is_private: is_private,
            name: name,
            namespace_path: self._namespace,
            type_parameters: type_parameters,
            bounds: bounds.to_array(),
            fields: fields.to_array(),
            is_class: keyword == "class",
            attributes: attrs,
            span: span
        })
    }

    micro owner_text_for(self, name: utf8, type_parameters: [utf8]) -> utf8 {
        if type_parameters.length() == 0 {
            return name
        }
        let mut params_text: utf8 = ""
        let mut index: usize = 0
        while index < type_parameters.length() {
            if index > 0 {
                params_text = params_text ++ ","
            }
            params_text = params_text ++ type_parameters⁅index⁆
            index = index + 1
        }
        return name ++ "<" ++ params_text ++ ">"
    }

    micro field_node_is_named(self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> bool {
        match node {
            case Node(kind, text_length, children):
                let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                match cursor.peek() {
                    case Some(first):
                        match first {
                            case Token(token_kind, token_length):
                                let tok: ValkyrieBuilderToken = self.token_of(first, cursor.peek_byte())
                                return valkyrie_builder_token_is_identifier(tok)
                            else:
                                return false
                        }
                    case None:
                        return false
                }
            else:
                return false
        }
    }
}