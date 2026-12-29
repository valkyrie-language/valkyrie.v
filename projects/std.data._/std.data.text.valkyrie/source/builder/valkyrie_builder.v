namespace std.data.text.valkyrie;

using std.data.text.{
    SyntaxNode, SyntaxTree, SyntaxTreeView, TextSource, new_syntax_tree_view
};
using std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.types::{Option, Some, None};

structure ValkyrieAstBuildResult {
    module: ValkyrieModule
    diagnostics: [ValkyrieDiagnostic]
}

# Builder 读取的最小词素事实：只保留回放/提取需要的词类、规范拼写与字节区间。
structure ValkyrieBuilderToken {
    kind: ValkyrieTokenKind
    text: utf8
    start_byte: usize
    stop_byte: usize
    raw: utf8
}

structure ValkyrieTypeParameterList {
    names: [utf8]
    bounds: [ValkyrieTypeBound]
}

micro valkyrie_builder_map_token_text(raw: utf8) -> utf8 {
    let mut inner: utf8 = raw
    if raw.length() >= 2 && raw.byte_at(0) == 0x60 && raw.byte_at(raw.byte_length() - 1) == 0x60 {
        inner = raw.slice(1, raw.length() - 2)
    }
    if inner.byte_length() == 3 {
        let chars: [char] = valkyrie_source_chars(inner)
        if chars.length() == 1 {
            let c: char = chars⁅0⁆
            if c == '⸬' { return "::" }
            if c == '∧' { return "&&" }
            if c == '∨' { return "||" }
        }
    }
    return inner
}

micro valkyrie_builder_is_trivia_kind(kind: ValkyrieTokenKind) -> bool {
    match kind {
        case Whitespace: return true
        case LineComment: return true
        case BlockComment: return true
        else: return false
    }
}

micro valkyrie_builder_node_is_ignorable(node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>) -> bool {
    match node {
        case Token(kind, text_length):
            return valkyrie_builder_is_trivia_kind(kind)
        case Missing(text_length, reason):
            return true
        else:
            return false
    }
}

micro valkyrie_builder_token_is_identifier(token: ValkyrieBuilderToken) -> bool {
    match token.kind {
        case Identifier: return true
        else: return false
    }
}

micro valkyrie_builder_token_is_symbol(token: ValkyrieBuilderToken) -> bool {
    match token.kind {
        case Symbol: return true
        else: return false
    }
}

micro valkyrie_syntax_is_type_kind(kind: ValkyrieSyntaxKind) -> bool {
    match kind {
        case TypeName: return true
        case TypeApply: return true
        case TypePointer: return true
        case TypeReference: return true
        case TypeFunction: return true
        case TypeArray: return true
        case TypeTuple: return true
        case TypeUnit: return true
        case TypeOptional: return true
        else: return false
    }
}

micro valkyrie_syntax_is_typename_kind(kind: ValkyrieSyntaxKind) -> bool {
    match kind {
        case TypeName: return true
        else: return false
    }
}

micro valkyrie_syntax_is_type_arguments_kind(kind: ValkyrieSyntaxKind) -> bool {
    match kind {
        case TypeArguments: return true
        else: return false
    }
}

micro valkyrie_syntax_is_type_function_parameter_kind(kind: ValkyrieSyntaxKind) -> bool {
    match kind {
        case TypeFunctionParameter: return true
        else: return false
    }
}

micro valkyrie_syntax_is_expression_kind(kind: ValkyrieSyntaxKind) -> bool {
    match kind {
        case IntegerLiteral: return true
        case FloatLiteral: return true
        case StringLiteral: return true
        case CharacterLiteral: return true
        case ByteLiteral: return true
        case BoolLiteral: return true
        case NullLiteral: return true
        case NameExpression: return true
        case LocaleExpression: return true
        case PrefixExpression: return true
        case BinaryExpression: return true
        case CallExpression: return true
        case FieldExpression: return true
        case DerefExpression: return true
        case IndexExpression: return true
        case CastExpression: return true
        case StructLiteral: return true
        case ArrayLiteral: return true
        case GroupExpression: return true
        case TupleExpression: return true
        case LambdaExpression: return true
        case IfExpression: return true
        case MatchExpression: return true
        case InterpolationExpression: return true
        case MacroCall: return true
        else: return false
    }
}

# 顺序子项游标：跳过 trivia / 零宽 Missing，同时推进绝对字节偏移。
class ValkyrieChildCursor {
    _children: [SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>]
    _index: usize
    _byte: usize
}

imply ValkyrieChildCursor {
    micro new(children: [SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>], node_start_byte: usize) -> Self {
        return ValkyrieChildCursor {
            _children: children,
            _index: 0,
            _byte: node_start_byte
        }
    }

    micro peek(self) -> Option<SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>> {
        let mut i: usize = self._index
        while i < self._children.length() {
            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = self._children⁅i⁆
            if valkyrie_builder_node_is_ignorable(child) {
                i = i + 1
                continue
            }
            return Some(child)
        }
        return None
    }

    micro peek_at(self, skip: usize) -> Option<SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>> {
        let mut i: usize = self._index
        let mut remaining: usize = skip
        while i < self._children.length() {
            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = self._children⁅i⁆
            if valkyrie_builder_node_is_ignorable(child) {
                i = i + 1
                continue
            }
            if remaining == 0 {
                return Some(child)
            }
            remaining = remaining - 1
            i = i + 1
        }
        return None
    }

    micro peek_byte_at(self, skip: usize) -> usize {
        let mut i: usize = self._index
        let mut remaining: usize = skip
        let mut b: usize = self._byte
        while i < self._children.length() {
            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = self._children⁅i⁆
            if valkyrie_builder_node_is_ignorable(child) {
                b = b + syntax_node_length(child)
                i = i + 1
                continue
            }
            if remaining == 0 {
                return b
            }
            remaining = remaining - 1
            b = b + syntax_node_length(child)
            i = i + 1
        }
        return b
    }

    micro peek_byte(self) -> usize {
        let mut i: usize = self._index
        let mut b: usize = self._byte
        while i < self._children.length() {
            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = self._children⁅i⁆
            if valkyrie_builder_node_is_ignorable(child) {
                b = b + syntax_node_length(child)
                i = i + 1
                continue
            }
            return b
        }
        return b
    }

    micro next(mut self) -> Option<SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>> {
        while self._index < self._children.length() {
            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = self._children⁅self._index⁆
            self._index = self._index + 1
            self._byte = self._byte + syntax_node_length(child)
            if valkyrie_builder_node_is_ignorable(child) {
                continue
            }
            return Some(child)
        }
        return None
    }
}

class ValkyrieAstBuilder {
    _path: utf8
    _view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>
    _text: utf8
    _scan_byte: usize
    _scan_scalar: usize
    _line_starts: [usize]
    _line_starts_ready: bool
    _diagnostics: ArrayList<ValkyrieDiagnostic>
    _namespace: utf8
    _root_namespace: utf8
    _primary_namespace: bool
    _namespace_stack: [utf8]
    _lambda_owner_type: utf8
    _lambda_type_parameters: [utf8]
    _imports: ArrayList<ValkyrieImport>
    _functions: ArrayList<ValkyrieFunction>
    _structures: ArrayList<ValkyrieStructure>
    _unites: ArrayList<ValkyrieUnite>
    _enums: ArrayList<ValkyrieEnum>
    _flags: ArrayList<ValkyrieFlags>
    _traits: ArrayList<ValkyrieTrait>
    _trait_impls: ArrayList<ValkyrieTraitImpl>
    _constants: ArrayList<ValkyrieConstant>
    _attributes: ArrayList<ValkyrieAttribute>
    _expressions: ArrayList<ValkyrieExpression>
    _statements: ArrayList<ValkyrieStatement>
    _blocks: ArrayList<ValkyrieBlock>
    _patterns: ArrayList<ValkyriePattern>
    _match_arms: ArrayList<ValkyrieMatchArm>
    _type_syntaxes: ArrayList<ValkyrieTypeSyntax>
    _file_attributes: [ValkyrieAttribute]
}

imply ValkyrieAstBuilder {
    micro new(path: utf8, view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>) -> Self {
        return ValkyrieAstBuilder {
            _path: path,
            _view: view,
            _text: view.source.text,
            _scan_byte: 0,
            _scan_scalar: 0,
            _line_starts: [],
            _line_starts_ready: false,
            _diagnostics: ArrayList::new(0),
            _namespace: "",
            _root_namespace: "",
            _primary_namespace: false,
            _namespace_stack: [],
            _lambda_owner_type: "",
            _lambda_type_parameters: [],
            _imports: ArrayList::new(0),
            _functions: ArrayList::new(0),
            _structures: ArrayList::new(0),
            _unites: ArrayList::new(0),
            _enums: ArrayList::new(0),
            _flags: ArrayList::new(0),
            _traits: ArrayList::new(0),
            _trait_impls: ArrayList::new(0),
            _constants: ArrayList::new(0),
            _attributes: ArrayList::new(0),
            _expressions: ArrayList::new(0),
            _statements: ArrayList::new(0),
            _blocks: ArrayList::new(0),
            _patterns: ArrayList::new(0),
            _match_arms: ArrayList::new(0),
            _type_syntaxes: ArrayList::new(0),
            _file_attributes: []
        }
    }

    micro diagnostics(self) -> [ValkyrieDiagnostic] {
        return self._diagnostics.to_array()
    }

    micro module(self) -> ValkyrieModule {
        return ValkyrieModule {
            file_attributes: self._file_attributes,
            attributes: self._attributes.to_array(),
            path: self._path,
            namespace_path: self._root_namespace,
            is_primary_namespace: self._primary_namespace,
            imports: self._imports.to_array(),
            functions: self._functions.to_array(),
            structures: self._structures.to_array(),
            unites: self._unites.to_array(),
            enum_declarations: self._enums.to_array(),
            flag_declarations: self._flags.to_array(),
            traits: self._traits.to_array(),
            trait_impls: self._trait_impls.to_array(),
            constants: self._constants.to_array(),
            expressions: self._expressions.to_array(),
            statements: self._statements.to_array(),
            blocks: self._blocks.to_array(),
            patterns: self._patterns.to_array(),
            match_arms: self._match_arms.to_array(),
            type_syntaxes: self._type_syntaxes.to_array()
        }
    }

    # 字节偏移 → 标量偏移：遍历按 CST 文档序遍历，偏移单调不减。
    micro scalar_at(mut self, byte_offset: usize) -> usize {
        if byte_offset > self._scan_byte {
            let delta: usize = byte_offset - self._scan_byte
            let consumed: usize = self._text.byte_slice(self._scan_byte, delta).length()
            self._scan_scalar = self._scan_scalar + consumed
            self._scan_byte = byte_offset
        }
        return self._scan_scalar
    }

    micro span_here(self, start_scalar: usize, stop_byte: usize) -> ValkyrieSpan {
        let stop_scalar: usize = self.scalar_at(stop_byte)
        return ValkyrieSpan { start: start_scalar, stop: stop_scalar }
    }

    micro raw_slice(self, start_byte: usize, length: usize) -> utf8 {
        if length == 0 {
            return ""
        }
        return self._text.byte_slice(start_byte, length)
    }

    micro token_of(self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, start_byte: usize) -> ValkyrieBuilderToken {
        match node {
            case Token(kind, text_length):
                let raw: utf8 = self.raw_slice(start_byte, text_length)
                return ValkyrieBuilderToken {
                    kind: kind,
                    text: valkyrie_builder_map_token_text(raw),
                    start_byte: start_byte,
                    stop_byte: start_byte + text_length,
                    raw: raw
                }
            else:
                return ValkyrieBuilderToken {
                    kind: Identifier,
                    text: "",
                    start_byte: start_byte,
                    stop_byte: start_byte,
                    raw: ""
                }
        }
    }

    # 只收集直接子项中的非 trivia Token 叶（供 token 序列节点使用）。
    micro collect_tokens(self, children: [SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>], node_start_byte: usize) -> [ValkyrieBuilderToken] {
        let mut tokens: ArrayList<ValkyrieBuilderToken> = ArrayList::new(8)
        let mut byte: usize = node_start_byte
        let mut index: usize = 0
        while index < children.length() {
            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = children⁅index⁆
            let len: usize = syntax_node_length(child)
            match child {
                case Token(kind, text_length):
                    if !valkyrie_builder_is_trivia_kind(kind) {
                        tokens.push(self.token_of(child, byte))
                    }
                else:
                    ()
            }
            byte = byte + len
            index = index + 1
        }
        return tokens.to_array()
    }

    micro push_diagnostic(mut self, diagnostic: ValkyrieDiagnostic) -> unit {
        if !self._line_starts_ready {
            self._line_starts = valkyrie_line_starts(self._text)
            self._line_starts_ready = true
        }
        let clamped: usize = if diagnostic.span.start > self._text.length() { self._text.length() } else { diagnostic.span.start }
        let position: TextPosition = valkyrie_position_from_line_starts(self._line_starts, clamped)
        let mut updated: ValkyrieDiagnostic = diagnostic
        updated.path = self._path
        updated.line = position.line
        updated.column = position.column
        self._diagnostics.push(updated)
    }

    micro push_expr(mut self, kind: ValkyrieExprKind, span: ValkyrieSpan, form: ValkyrieFunctionForm) -> i32 {
        let id: i32 = self._expressions.length() as i32
        self._expressions.push(ValkyrieExpression { kind: kind, span: span, form: form })
        return id
    }

    micro push_stmt(mut self, kind: ValkyrieStmtKind, span: ValkyrieSpan) -> i32 {
        let id: i32 = self._statements.length() as i32
        self._statements.push(ValkyrieStatement { kind: kind, span: span })
        return id
    }

    micro push_block(mut self, block: ValkyrieBlock) -> i32 {
        let id: i32 = self._blocks.length() as i32
        self._blocks.push(block)
        return id
    }

    micro push_pattern(mut self, pattern: ValkyriePattern) -> i32 {
        let id: i32 = self._patterns.length() as i32
        self._patterns.push(pattern)
        return id
    }

    micro push_type_syntax(mut self, kind: ValkyrieTypeSyntaxKind, span: ValkyrieSpan) -> i32 {
        let id: i32 = self._type_syntaxes.length() as i32
        self._type_syntaxes.push(ValkyrieTypeSyntax { kind: kind, span: span })
        return id
    }

    # ── 类型 ────────────────────────────────────────────────────

    micro render_type_syntax(self, node: i32) -> utf8 {
        if node < 0 || node as usize >= self._type_syntaxes.length() {
            return ""
        }
        let item: ValkyrieTypeSyntax = self._type_syntaxes⁅node as usize⁆
        match item.kind {
            case TyNamed { path }:
                return path
            case TyApply { base, arguments }:
                let mut result: utf8 = base ++ "<"
                let mut index: usize = 0
                while index < arguments.length() {
                    if index > 0 {
                        result = result ++ ","
                    }
                    result = result ++ self.render_type_syntax(arguments⁅index⁆)
                    index = index + 1
                }
                return result ++ ">"
            case TyPointer { writable, pointee }:
                let prefix: utf8 = if writable { "◆" } else { "◇" }
                return prefix ++ self.render_type_syntax(pointee)
            case TyReference { mutable, target }:
                if mutable {
                    return "&mut" ++ self.render_type_syntax(target)
                }
                return "&" ++ self.render_type_syntax(target)
            case TyFunction { keyword, parameters, writable, returns }:
                let mut result: utf8 = keyword ++ "("
                let mut index: usize = 0
                while index < parameters.length() {
                    if index > 0 {
                        result = result ++ ","
                    }
                    if writable⁅index⁆ { result = result ++ "mut " }
                    result = result ++ self.render_type_syntax(parameters⁅index⁆)
                    index = index + 1
                }
                result = result ++ ")"
                if returns >= 0 {
                    result = result ++ "->" ++ self.render_type_syntax(returns)
                }
                return result
            case TyArray { element }:
                return "[" ++ self.render_type_syntax(element) ++ "]"
            case TyTuple { elements }:
                if elements.length() == 0 {
                    return "unit"
                }
                let mut result: utf8 = "("
                let mut index: usize = 0
                while index < elements.length() {
                    if index > 0 {
                        result = result ++ ","
                    }
                    result = result ++ self.render_type_syntax(elements⁅index⁆)
                    index = index + 1
                }
                result = result ++ ")"
                if elements.length() == 1 {
                    return result.slice(0, result.length() - 1) ++ ",)"
                }
                return result
            case TyUnit:
                return "unit"
            case TyOptional { inner }:
                return self.render_type_syntax(inner) ++ "?"
            case TyInfer:
                return ""
            case TySyntaxError:
                return ""
            else:
                return ""
        }
    }

    # 读取 TypeArguments 节点内的子类型节点下标。
    micro build_type_arguments(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> [i32] {
        let mut ids: ArrayList<i32> = ArrayList::new(2)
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
                                    if valkyrie_syntax_is_type_kind(child_kind) {
                                        let id: i32 = self.build_type_node(child, child_byte)
                                        ids.push(id)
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
        return ids.to_array()
    }

    micro build_type_node(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> i32 {
        match node {
            case Node(kind, text_length, children):
                let start_scalar: usize = self.scalar_at(node_byte)
                let stop_byte: usize = node_byte + text_length
                match kind {
                    case TypeName:
                        let tokens: [ValkyrieBuilderToken] = self.collect_tokens(children, node_byte + 0)
                        let mut path: utf8 = ""
                        let mut index: usize = 0
                        while index < tokens.length() {
                            if valkyrie_builder_token_is_identifier(tokens⁅index⁆) {
                                if path.length() > 0 {
                                    path = path ++ "."
                                }
                                path = path ++ tokens⁅index⁆.text
                            }
                            index = index + 1
                        }
                        let span: ValkyrieSpan = self.span_here(start_scalar, stop_byte)
                        return self.push_type_syntax(TyNamed { path: path }, span)
                    case TypeApply:
                        let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                        let mut base: utf8 = ""
                        let mut arguments: [i32] = []
                        let mut running: bool = true
                        while running {
                            match cursor.peek() {
                                case Some(_):
                                    let child_byte: usize = cursor.peek_byte()
                                    let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                                    match child {
                                        case Node(child_kind, child_length, child_children):
                                            if valkyrie_syntax_is_typename_kind(child_kind) {
                                                let base_id: i32 = self.build_type_node(child, child_byte)
                                                base = self.render_type_syntax(base_id)
                                            } else if valkyrie_syntax_is_type_arguments_kind(child_kind) {
                                                arguments = self.build_type_arguments(child, child_byte)
                                            }
                                        else:
                                            ()
                                    }
                                case None:
                                    running = false
                            }
                        }
                        let span: ValkyrieSpan = self.span_here(start_scalar, stop_byte)
                        return self.push_type_syntax(TyApply { base: base, arguments: arguments }, span)
                    case TypePointer:
                        let mut writable: bool = false
                        let mut pointee: i32 = -1
                        let mut first_token: bool = true
                        let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                        let mut running: bool = true
                        while running {
                            match cursor.peek() {
                                case Some(_):
                                    let child_byte: usize = cursor.peek_byte()
                                    let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                                    match child {
                                        case Token(token_kind, token_length):
                                            if first_token {
                                                let tok: ValkyrieBuilderToken = self.token_of(child, child_byte)
                                                writable = tok.text == "◆"
                                                first_token = false
                                            }
                                        case Node(child_kind, child_length, child_children):
                                            if valkyrie_syntax_is_type_kind(child_kind) {
                                                pointee = self.build_type_node(child, child_byte)
                                            }
                                        else:
                                            ()
                                    }
                                case None:
                                    running = false
                            }
                        }
                        let span: ValkyrieSpan = self.span_here(start_scalar, stop_byte)
                        return self.push_type_syntax(TyPointer { writable: writable, pointee: pointee }, span)
                    case TypeReference:
                        let mut mutable: bool = false
                        let mut target: i32 = -1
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
                                            if tok.text == "mut" {
                                                mutable = true
                                            }
                                        case Node(child_kind, child_length, child_children):
                                            if valkyrie_syntax_is_type_kind(child_kind) {
                                                target = self.build_type_node(child, child_byte)
                                            }
                                        else:
                                            ()
                                    }
                                case None:
                                    running = false
                            }
                        }
                        let span: ValkyrieSpan = self.span_here(start_scalar, stop_byte)
                        return self.push_type_syntax(TyReference { mutable: mutable, target: target }, span)
                    case TypeFunction:
                        let mut keyword: utf8 = ""
                        let mut parameters: ArrayList<i32> = ArrayList::new(2)
                        let mut writable: ArrayList<bool> = ArrayList::new(2)
                        let mut returns: i32 = -1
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
                                            if keyword.length() == 0 && valkyrie_builder_token_is_identifier(tok) {
                                                keyword = tok.text
                                            }
                                        case Node(child_kind, child_length, child_children):
                                            if valkyrie_syntax_is_type_function_parameter_kind(child_kind) {
                                                let mut param_writable: bool = false
                                                let mut param_id: i32 = -1
                                                let mut inner_cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(child_children, child_byte)
                                                let mut inner_running: bool = true
                                                while inner_running {
                                                    match inner_cursor.peek() {
                                                        case Some(_):
                                                            let inner_byte: usize = inner_cursor.peek_byte()
                                                            let inner: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = inner_cursor.next().unwrap()
                                                            match inner {
                                                                case Token(inner_kind, inner_length):
                                                                    let inner_tok: ValkyrieBuilderToken = self.token_of(inner, inner_byte)
                                                                    if inner_tok.text == "mut" {
                                                                        param_writable = true
                                                                    }
                                                                case Node(type_kind, type_length, type_children):
                                                                    if valkyrie_syntax_is_type_kind(type_kind) {
                                                                        param_id = self.build_type_node(inner, inner_byte)
                                                                    }
                                                                else:
                                                                    ()
                                                            }
                                                        case None:
                                                            inner_running = false
                                                    }
                                                }
                                                parameters.push(param_id)
                                                writable.push(param_writable)
                                            } else if valkyrie_syntax_is_type_kind(child_kind) {
                                                returns = self.build_type_node(child, child_byte)
                                            }
                                        else:
                                            ()
                                    }
                                case None:
                                    running = false
                            }
                        }
                        let span: ValkyrieSpan = self.span_here(start_scalar, stop_byte)
                        return self.push_type_syntax(TyFunction {
                            keyword: keyword,
                            parameters: parameters.to_array(),
                            writable: writable.to_array(),
                            returns: returns
                        }, span)
                    case TypeArray:
                        let mut element: i32 = -1
                        let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                        let mut running: bool = true
                        while running {
                            match cursor.peek() {
                                case Some(_):
                                    let child_byte: usize = cursor.peek_byte()
                                    let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                                    match child {
                                        case Node(child_kind, child_length, child_children):
                                            if valkyrie_syntax_is_type_kind(child_kind) {
                                                element = self.build_type_node(child, child_byte)
                                            }
                                        else:
                                            ()
                                    }
                                case None:
                                    running = false
                            }
                        }
                        let span: ValkyrieSpan = self.span_here(start_scalar, stop_byte)
                        return self.push_type_syntax(TyArray { element: element }, span)
                    case TypeTuple:
                        let mut elements: ArrayList<i32> = ArrayList::new(2)
                        let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                        let mut running: bool = true
                        while running {
                            match cursor.peek() {
                                case Some(_):
                                    let child_byte: usize = cursor.peek_byte()
                                    let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                                    match child {
                                        case Node(child_kind, child_length, child_children):
                                            if valkyrie_syntax_is_type_kind(child_kind) {
                                                let id: i32 = self.build_type_node(child, child_byte)
                                                elements.push(id)
                                            }
                                        else:
                                            ()
                                    }
                                case None:
                                    running = false
                            }
                        }
                        let span: ValkyrieSpan = self.span_here(start_scalar, stop_byte)
                        return self.push_type_syntax(TyTuple { elements: elements.to_array() }, span)
                    case TypeUnit:
                        let span: ValkyrieSpan = self.span_here(start_scalar, stop_byte)
                        return self.push_type_syntax(TyUnit, span)
                    case TypeOptional:
                        let mut inner: i32 = -1
                        let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                        let mut running: bool = true
                        while running {
                            match cursor.peek() {
                                case Some(_):
                                    let child_byte: usize = cursor.peek_byte()
                                    let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                                    match child {
                                        case Node(child_kind, child_length, child_children):
                                            if valkyrie_syntax_is_type_kind(child_kind) {
                                                inner = self.build_type_node(child, child_byte)
                                            }
                                        else:
                                            ()
                                    }
                                case None:
                                    running = false
                            }
                        }
                        let span: ValkyrieSpan = self.span_here(start_scalar, stop_byte)
                        return self.push_type_syntax(TyOptional { inner: inner }, span)
                    else:
                        let span: ValkyrieSpan = self.span_here(start_scalar, stop_byte)
                        return -1
                }
            else:
                return -1
        }
    }
}