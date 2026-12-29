namespace std.data.text.valkyrie;

using std.data.text.{SyntaxNode, SyntaxTree, SyntaxTreeView, TextSource, new_syntax_tree_view};
using std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.types::{Option, Some, None};

micro valkyrie_builder_assignment_spelling(text: utf8) -> bool {
    return text == "=" || text == "+=" || text == "-=" || text == "*=" || text == "/=" || text == "%="
}

micro valkyrie_builder_binary_precedence(text: utf8) -> i32 {
    if text == "||" || text == "∨" { return 1 }
    if text == "&&" || text == "∧" { return 2 }
    if text == ">>" || text == "<<" { return 8 }
    if text == "==" || text == "!=" || text == "===" || text == "=!=" || text == "!==" || text == "<=>" || text == "<" || text == "<=" || text == ">" || text == ">=" { return 3 }
    if text == ".." || text == "..=" { return 4 }
    if text == "|" { return 5 }
    if text == "^" { return 6 }
    if text == "&" { return 7 }
    if text == "+" || text == "-" || text == "++" { return 9 }
    if text == "*" || text == "/" || text == "%" || text == "×" { return 10 }
    return 0
}

micro valkyrie_builder_prefix_spelling(text: utf8) -> bool {
    return text == "-" || text == "!" || text == "not"
}

micro valkyrie_builder_operator_name(raw: utf8) -> bool {
    if raw.length() < 2 || raw.byte_at(0) != 0x60 {
        return false
    }
    let inner: utf8 = raw.slice(1, raw.length() - 2)
    let chars: [char] = valkyrie_source_chars(inner)
    if chars.length() == 0 {
        return true
    }
    let mut index: usize = 0
    while index < chars.length() {
        let ch: char = chars⁅index⁆
        if index == 0 {
            if !is_valkyrie_identifier_start(ch) {
                return true
            }
        } else {
            if !is_valkyrie_identifier_continue(ch) {
                return true
            }
        }
        index = index + 1
    }
    return false
}

micro valkyrie_builder_pattern_kind_is_literal(kind: ValkyriePatternKind) -> bool {
    match kind {
        case Literal:
            return true
        else:
            return false
    }
}

micro valkyrie_builder_pattern_kind_is_variant_binding(kind: ValkyriePatternKind) -> bool {
    match kind {
        case VariantPositional:
            return true
        case VariantRecord:
            return true
        else:
            return false
    }
}

micro valkyrie_builder_node_is_identifier_token(node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>) -> bool {
    match node {
        case Token(token_kind, token_length):
            match token_kind {
                case Identifier:
                    return true
                else:
                    return false
            }
        else:
            return false
    }
}

micro valkyrie_builder_node_is_struct_literal(node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>) -> bool {
    match node {
        case Node(node_kind, node_length, node_children):
            match node_kind {
                case StructLiteral:
                    return true
                else:
                    return false
            }
        else:
            return false
    }
}

micro valkyrie_builder_token_is_field_name(tok: ValkyrieBuilderToken) -> bool {
    match tok.kind {
        case Identifier: return true
        case Integer: return true
        else: return false
    }
}

imply ValkyrieAstBuilder {
    micro member_form_from_token(self, tok: ValkyrieBuilderToken) -> ValkyrieFunctionForm {
        if valkyrie_builder_prefix_spelling(tok.text) {
            return OperatorMember
        }
        if !valkyrie_builder_operator_name(tok.raw) {
            return Ordinary
        }
        if valkyrie_builder_binary_precedence(tok.text) > 0 || valkyrie_builder_assignment_spelling(tok.text) {
            return Infix
        }
        if tok.text == "[ ]" || tok.text == "⁅ ⁆" || tok.text == "[ ]=" || tok.text == "⁅ ⁆=" {
            return Suffix
        }
        return OperatorMember
    }

    micro missing_expr(self, span: ValkyrieSpan) -> i32 {
        return self.push_expr(Missing, span, Ordinary)
    }

    micro expression_span_of(self, id: i32) -> ValkyrieSpan {
        if id < 0 || id as usize >= self._expressions.length() {
            return empty_span()
        }
        return self._expressions⁅id as usize⁆.span
    }

    micro fail_parse_at(mut self, code: utf8, message: utf8, start: usize, stop: usize) -> unit {
        let diagnostic: ValkyrieDiagnostic = new_valkyrie_diagnostic("", code, message, start, stop, 1, 1)
        self.push_diagnostic(diagnostic)
    }

    micro capture_expression(mut self, expression: i32, span: ValkyrieSpan) -> i32 {
        let block: i32 = self.push_block(ValkyrieBlock {
            statements: [],
            has_tail: true,
            tail: expression,
            span: span
        })
        let index: i32 = self._functions.length() as i32
        self._functions.push(ValkyrieFunction {
            name: IdentifierNode { name: "", span: span },
            keyword: "micro",
            form: Ordinary,
            owner_type: self._lambda_owner_type,
            namespace_path: self._namespace,
            type_parameters: self._lambda_type_parameters,
            parameters: [],
            return_type: "",
            return_type_syntax: -1,
            bounds: [],
            has_body: true,
            body_block: block,
            attributes: [],
            is_private: true,
            is_lambda: true,
            span: span
        })
        return self.push_expr(Lambda { function_index: index }, span, Ordinary)
    }

    # ── 字面量与插值 ────────────────────────────────────────────

    micro build_text_token_literal(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let stop_scalar: usize = self.scalar_at(node_byte + node_len)
        let span: ValkyrieSpan = ValkyrieSpan { start: start_scalar, stop: stop_scalar }
        let raw: utf8 = self.raw_slice(node_byte, node_len)
        let base: usize = start_scalar
        let capture_opt: Option<ValkyrieQuoteCapture> = valkyrie_parse_quote_capture(raw, base)
        match capture_opt {
            case None:
                self.fail_parse_at("valkyrie.parse.lex_string_terminator", "incomplete quoted capture", base, stop_scalar)
                return self.missing_expr(span)
            case Some(capture):
                if capture.quote_prefix.length() > 0 && capture.quote_prefix != "r" && capture.quote_prefix != "b" {
                    self.fail_parse_at("valkyrie.parse.lex_unknown_prefix", "unknown quote prefix", base, base + capture.content_start)
                    return self.missing_expr(span)
                }
                let content: utf8 = raw.slice(capture.content_start, capture.content_stop - capture.content_start)
                if capture.quote_prefix == "r" {
                    return self.push_expr(StringLiteral {
                        value: content,
                        quote: capture.quote,
                        quote_prefix: "r",
                        template: false
                    }, span, Ordinary)
                }
                let inner_start: usize = base + capture.content_start
                if capture.quote_prefix == "b" {
                    match valkyrie_decode_byte_text(content, inner_start) {
                        case Fine(decoded_byte):
                            let byte_expr: i32 = self.push_expr(StringLiteral {
                                value: decoded_byte,
                                quote: capture.quote,
                                quote_prefix: "b",
                                template: false
                            }, span, Ordinary)
                            return self.push_expr(Cast { value: byte_expr, ty: "u8" }, span, Ordinary)
                        case Fail(diagnostic):
                            self.push_diagnostic(diagnostic)
                            return self.missing_expr(span)
                    }
                }
                let chars: [char] = valkyrie_source_chars(content)
                let content_length: usize = chars.length()
                let mut scan: usize = 0
                while scan < content_length {
                    let ch: char = chars⁅scan⁆
                    if ch == '\\' {
                        scan = scan + 2
                        continue
                    }
                    if ch == '\}' {
                        self.fail_parse_at("valkyrie.parse.interpolation_close", "unmatched closing brace in quoted template", inner_start + scan, inner_start + scan + 1)
                        return self.missing_expr(span)
                    }
                    scan = scan + 1
                }
                let scanned: ValkyrieInterpolationScan = valkyrie_scan_interpolation(content, inner_start)
                if scanned.error_code.length() > 0 {
                    self.fail_parse_at(scanned.error_code, scanned.error_message, scanned.error_start, scanned.error_stop)
                    return self.missing_expr(span)
                }
                if scanned.holes.length() > 0 {
                    self.fail_parse_at("valkyrie.parse.interpolation_source_missing", "template hole requires interpolation node", inner_start, stop_scalar)
                    return self.missing_expr(span)
                }
                match valkyrie_decode_cooked_text(content, inner_start) {
                    case Fine(value):
                        return self.push_expr(StringLiteral {
                            value: value,
                            quote: capture.quote,
                            quote_prefix: "",
                            template: false
                        }, span, Ordinary)
                    case Fail(diagnostic):
                        self.push_diagnostic(diagnostic)
                        return self.missing_expr(span)
                }
        }
    }

    micro build_interpolation_node(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let raw: utf8 = self.raw_slice(node_byte, node_len)
        let capture_opt: Option<ValkyrieQuoteCapture> = valkyrie_parse_quote_capture(raw, start_scalar)
        let mut hole_nodes: [SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>] = []
        let mut hole_bytes: [usize] = []
        match node {
            case Node(kind, text_length, children):
                let mut byte: usize = node_byte
                let mut index: usize = 0
                while index < children.length() {
                    let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = children⁅index⁆
                    let length: usize = syntax_node_length(child)
                    match child {
                        case Node(child_kind, child_length, child_children):
                            hole_nodes = hole_nodes ++ [child]
                            hole_bytes = hole_bytes ++ [byte]
                        else:
                            ()
                    }
                    byte = byte + length
                    index = index + 1
                }
            else:
                ()
        }
        match capture_opt {
            case None:
                let stop_scalar: usize = self.scalar_at(node_byte + node_len)
                self.fail_parse_at("valkyrie.parse.lex_string_terminator", "incomplete quoted capture", start_scalar, stop_scalar)
                return self.missing_expr(ValkyrieSpan { start: start_scalar, stop: stop_scalar })
            case Some(capture):
                let content: utf8 = raw.slice(capture.content_start, capture.content_stop - capture.content_start)
                let inner_start: usize = start_scalar + capture.content_start
                let scanned: ValkyrieInterpolationScan = valkyrie_scan_interpolation(content, inner_start)
                if scanned.error_code.length() > 0 {
                    let stop_scalar: usize = self.scalar_at(node_byte + node_len)
                    self.fail_parse_at(scanned.error_code, scanned.error_message, scanned.error_start, scanned.error_stop)
                    return self.missing_expr(ValkyrieSpan { start: start_scalar, stop: stop_scalar })
                }
                let chars: [char] = valkyrie_source_chars(content)
                let content_length: usize = chars.length()
                let mut segments: ArrayList<i32> = ArrayList::new(4)
                let mut hole_index: usize = 0
                let mut segment_start: usize = 0
                while hole_index < scanned.holes.length() {
                    let hole: ValkyrieInterpolationHolePosition = scanned.holes⁅hole_index⁆
                    if hole.scan > segment_start {
                        let raw_segment: utf8 = content.slice(segment_start, hole.scan - segment_start)
                        match valkyrie_decode_cooked_text(raw_segment, inner_start + segment_start) {
                            case Fine(decoded_segment):
                                let segment_id: i32 = self.push_expr(StringLiteral {
                                    value: decoded_segment,
                                    quote: capture.quote,
                                    quote_prefix: "",
                                    template: true
                                }, ValkyrieSpan { start: inner_start + segment_start, stop: inner_start + hole.scan }, Ordinary)
                                segments.push(segment_id)
                            case Fail(diagnostic):
                                self.push_diagnostic(diagnostic)
                                let stop_scalar: usize = self.scalar_at(node_byte + node_len)
                                return self.missing_expr(ValkyrieSpan { start: start_scalar, stop: stop_scalar })
                        }
                    }
                    let mut hole_expr: i32 = -1
                    if hole_index < hole_nodes.length() {
                        hole_expr = self.build_expression_node(hole_nodes⁅hole_index⁆, hole_bytes⁅hole_index⁆)
                    } else {
                        self.fail_parse_at("valkyrie.parse.interpolation_expression", "missing interpolation hole", inner_start + hole.scan, inner_start + hole.close)
                        hole_expr = self.missing_expr(empty_span())
                    }
                    let hole_id: i32 = self.push_expr(InterpolationHole { value: hole_expr }, ValkyrieSpan {
                        start: inner_start + hole.scan + 1,
                        stop: inner_start + hole.close
                    }, Ordinary)
                    segments.push(hole_id)
                    segment_start = hole.close + 1
                    hole_index = hole_index + 1
                }
                if content_length > segment_start {
                    let raw_tail: utf8 = content.slice(segment_start, content_length - segment_start)
                    match valkyrie_decode_cooked_text(raw_tail, inner_start + segment_start) {
                        case Fine(decoded_tail):
                            let tail_id: i32 = self.push_expr(StringLiteral {
                                value: decoded_tail,
                                quote: capture.quote,
                                quote_prefix: "",
                                template: true
                            }, ValkyrieSpan { start: inner_start + segment_start, stop: inner_start + content_length }, Ordinary)
                            segments.push(tail_id)
                        case Fail(diagnostic):
                            self.push_diagnostic(diagnostic)
                            let stop_scalar: usize = self.scalar_at(node_byte + node_len)
                            return self.missing_expr(ValkyrieSpan { start: start_scalar, stop: stop_scalar })
                    }
                }
                let stop_scalar: usize = self.scalar_at(node_byte + node_len)
                let span: ValkyrieSpan = ValkyrieSpan { start: start_scalar, stop: stop_scalar }
                return self.push_expr(Interpolation { segments: segments.to_array() }, span, Ordinary)
        }
    }

    # ── 结构字面量 ──────────────────────────────────────────────

    micro build_struct_literal_node(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, type_name: utf8, span_start_scalar: usize, span_stop_byte: usize) -> i32 {
        let _advance_scalar: usize = self.scalar_at(node_byte)
        let mut names: ArrayList<utf8> = ArrayList::new(4)
        let mut values: ArrayList<i32> = ArrayList::new(4)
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
                                    if valkyrie_builder_token_is_identifier(tok) {
                                        names.push(tok.text)
                                    }
                                case Node(child_kind, child_length, child_children):
                                    if valkyrie_syntax_is_expression_kind(child_kind) {
                                        let value_expr: i32 = self.build_expression_node(child, child_byte)
                                        values.push(value_expr)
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
        let span: ValkyrieSpan = self.span_here(span_start_scalar, span_stop_byte)
        return self.push_expr(StructLiteral {
            type_name: type_name,
            field_names: names.to_array(),
            field_values: values.to_array()
        }, span, Ordinary)
    }

    # ── 名字表达式 ──────────────────────────────────────────────

    micro build_name_expression_node(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut path: utf8 = ""
        let mut applied: ArrayList<ValkyrieTypeAnnotation> = ArrayList::new(0)
        let mut path_form: ValkyrieFunctionForm = Ordinary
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
                                    if tok.text == "." || tok.text == "::" || tok.text == "⸬" {
                                        match cursor.peek() {
                                            case Some(next_child):
                                                match next_child {
                                                    case Token(next_kind, next_length):
                                                        let next_tok: ValkyrieBuilderToken = self.token_of(next_child, cursor.peek_byte())
                                                        if valkyrie_builder_token_is_identifier(next_tok) {
                                                            let next_consumed: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                                                            if path.length() > 0 {
                                                                path = path ++ "::"
                                                            }
                                                            path = path ++ next_tok.text
                                                            path_form = self.member_form_from_token(next_tok)
                                                        }
                                                    else:
                                                        ()
                                                }
                                            case None:
                                                ()
                                        }
                                    } else if valkyrie_builder_token_is_identifier(tok) {
                                        if path.length() > 0 {
                                            path = path ++ "::"
                                        }
                                        path = path ++ tok.text
                                        path_form = self.member_form_from_token(tok)
                                    }
                                case Node(child_kind, child_length, child_children):
                                    match child_kind {
                                        case TypeArguments:
                                            let arg_ids: [i32] = self.build_type_arguments(child, child_byte)
                                            let ta_stop_scalar: usize = self.scalar_at(child_byte + child_length)
                                            let mut qualified: bool = false
                                            match cursor.peek_at(0) {
                                                case Some(n0):
                                                    match n0 {
                                                        case Token(n0_kind, n0_length):
                                                            let t0: ValkyrieBuilderToken = self.token_of(n0, cursor.peek_byte_at(0))
                                                            if t0.text == "::" || t0.text == "⸬" {
                                                                match cursor.peek_at(1) {
                                                                    case Some(n1):
                                                                        qualified = valkyrie_builder_node_is_identifier_token(n1)
                                                                    case None:
                                                                        ()
                                                                }
                                                            }
                                                        else:
                                                            ()
                                                    }
                                                case None:
                                                    ()
                                            }
                                            let mut next_is_struct: bool = false
                                            match cursor.peek_at(0) {
                                                case Some(n0):
                                                    next_is_struct = valkyrie_builder_node_is_struct_literal(n0)
                                                case None:
                                                    ()
                                            }
                                            if qualified || next_is_struct {
                                                let owner_id: i32 = self.push_type_syntax(TyApply {
                                                    base: path,
                                                    arguments: arg_ids
                                                }, ValkyrieSpan { start: start_scalar, stop: ta_stop_scalar })
                                                path = self.render_type_syntax(owner_id)
                                                if qualified {
                                                    let mut consuming: bool = true
                                                    while consuming {
                                                        let mut got_sep: bool = false
                                                        match cursor.peek_at(0) {
                                                            case Some(n0):
                                                                match n0 {
                                                                    case Token(n0_kind, n0_length):
                                                                        let t0: ValkyrieBuilderToken = self.token_of(n0, cursor.peek_byte_at(0))
                                                                        if t0.text == "::" || t0.text == "⸬" {
                                                                            match cursor.peek_at(1) {
                                                                                case Some(n1):
                                                                                    if valkyrie_builder_node_is_identifier_token(n1) {
                                                                                        got_sep = true
                                                                                    }
                                                                                case None:
                                                                                    ()
                                                                            }
                                                                        }
                                                                    else:
                                                                        ()
                                                                }
                                                            case None:
                                                                ()
                                                        }
                                                        if !got_sep {
                                                            consuming = false
                                                            continue
                                                        }
                                                        let sep_node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                                                        let ident_byte: usize = cursor.peek_byte()
                                                        let ident_node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                                                        let ident_tok: ValkyrieBuilderToken = self.token_of(ident_node, ident_byte)
                                                        path = path ++ "::" ++ ident_tok.text
                                                        path_form = self.member_form_from_token(ident_tok)
                                                    }
                                                }
                                            } else {
                                                let _tail_scalar: usize = self.scalar_at(child_byte + child_length)
                                                let mut i: usize = 0
                                                while i < arg_ids.length() {
                                                    let arg_id: i32 = arg_ids⁅i⁆
                                                    applied.push(ValkyrieTypeAnnotation {
                                                        text: self.render_type_syntax(arg_id),
                                                        syntax: arg_id
                                                    })
                                                    i = i + 1
                                                }
                                            }
                                        case StructLiteral:
                                            return self.build_struct_literal_node(child, child_byte, path, start_scalar, node_byte + node_len)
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
        return self.push_expr(Name {
            path: path,
            applied_types: applied.to_array()
        }, span, path_form)
    }

    # ── 表达式分发 ──────────────────────────────────────────────

    micro build_expression_node(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> i32 {
        match node {
            case Node(kind, text_length, children):
                match kind {
                    case IntegerLiteral:
                        let start_scalar: usize = self.scalar_at(node_byte)
                        let tokens: [ValkyrieBuilderToken] = self.collect_tokens(children, node_byte)
                        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + text_length)
                        let value: utf8 = if tokens.length() > 0 { tokens⁅0⁆.text } else { "" }
                        return self.push_expr(IntegerLiteral { value: value }, span, Ordinary)
                    case FloatLiteral:
                        let start_scalar: usize = self.scalar_at(node_byte)
                        let tokens: [ValkyrieBuilderToken] = self.collect_tokens(children, node_byte)
                        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + text_length)
                        let value: utf8 = if tokens.length() > 0 { tokens⁅0⁆.text } else { "" }
                        return self.push_expr(FloatLiteral { value: value }, span, Ordinary)
                    case StringLiteral:
                        return self.build_text_token_literal(node, node_byte, text_length)
                    case InterpolationExpression:
                        return self.build_interpolation_node(node, node_byte, text_length)
                    case CharacterLiteral:
                        let start_scalar: usize = self.scalar_at(node_byte)
                        let tokens: [ValkyrieBuilderToken] = self.collect_tokens(children, node_byte)
                        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + text_length)
                        let value: utf8 = if tokens.length() > 0 { tokens⁅0⁆.text } else { "" }
                        return self.push_expr(StringLiteral {
                            value: value,
                            quote: '\u0027',
                            quote_prefix: "",
                            template: false
                        }, span, Ordinary)
                    case ByteLiteral:
                        let tokens: [ValkyrieBuilderToken] = self.collect_tokens(children, node_byte)
                        let mut first_is_text: bool = false
                        if tokens.length() > 0 {
                            match tokens⁅0⁆.kind {
                                case Text: first_is_text = true
                                else: ()
                            }
                        }
                        if first_is_text {
                            return self.build_text_token_literal(node, node_byte, text_length)
                        }
                        let start_scalar: usize = self.scalar_at(node_byte)
                        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + text_length)
                        let value: utf8 = if tokens.length() > 0 { tokens⁅0⁆.text } else { "" }
                        let char_expr: i32 = self.push_expr(StringLiteral {
                            value: value,
                            quote: '\u0027',
                            quote_prefix: "b",
                            template: false
                        }, span, Ordinary)
                        return self.push_expr(Cast { value: char_expr, ty: "u8" }, span, Ordinary)
                    case BoolLiteral:
                        let start_scalar: usize = self.scalar_at(node_byte)
                        let tokens: [ValkyrieBuilderToken] = self.collect_tokens(children, node_byte)
                        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + text_length)
                        let mut flag: bool = false
                        if tokens.length() > 0 && tokens⁅0⁆.text == "true" {
                            flag = true
                        }
                        return self.push_expr(BoolLiteral { value: flag }, span, Ordinary)
                    case NullLiteral:
                        let start_scalar: usize = self.scalar_at(node_byte)
                        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + text_length)
                        return self.push_expr(NullLiteral, span, Ordinary)
                    case UnitLiteral:
                        let start_scalar: usize = self.scalar_at(node_byte)
                        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + text_length)
                        return self.push_expr(UnitLiteral, span, Ordinary)
                    case MacroCall:
                        let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                        let mut running: bool = true
                        while running {
                            match cursor.peek() {
                                case Some(_):
                                    let child_byte: usize = cursor.peek_byte()
                                    let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                                    match child {
                                        case Node(child_kind, child_length, child_children):
                                            if valkyrie_syntax_is_expression_kind(child_kind) {
                                                return self.build_expression_node(child, child_byte)
                                            }
                                        else:
                                            ()
                                    }
                                case None:
                                    running = false
                            }
                        }
                        let start_scalar: usize = self.scalar_at(node_byte)
                        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + text_length)
                        return self.missing_expr(span)
                    case NameExpression:
                        return self.build_name_expression_node(node, node_byte, text_length)
                    case StructLiteral:
                        let start_scalar: usize = self.scalar_at(node_byte)
                        return self.build_struct_literal_node(node, node_byte, "", start_scalar, node_byte + text_length)
                    case GroupExpression:
                        return self.build_parenthesized_node(node, node_byte, text_length, false)
                    case TupleExpression:
                        return self.build_parenthesized_node(node, node_byte, text_length, true)
                    case ArrayLiteral:
                        let start_scalar: usize = self.scalar_at(node_byte)
                        let mut elements: ArrayList<i32> = ArrayList::new(4)
                        let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                        let mut running: bool = true
                        while running {
                            match cursor.peek() {
                                case Some(_):
                                    let child_byte: usize = cursor.peek_byte()
                                    let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                                    match child {
                                        case Node(child_kind, child_length, child_children):
                                            if valkyrie_syntax_is_expression_kind(child_kind) {
                                                elements.push(self.build_expression_node(child, child_byte))
                                            }
                                        else:
                                            ()
                                    }
                                case None:
                                    running = false
                            }
                        }
                        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + text_length)
                        return self.push_expr(ArrayLiteral { elements: elements.to_array() }, span, Ordinary)
                    case PrefixExpression:
                        return self.build_prefix_expression(node, node_byte, text_length)
                    case BinaryExpression:
                        return self.build_binary_expression(node, node_byte, text_length)
                    case CallExpression:
                        return self.build_call_expression(node, node_byte, text_length)
                    case FieldExpression:
                        return self.build_field_expression(node, node_byte, text_length)
                    case DerefExpression:
                        return self.build_deref_expression(node, node_byte, text_length)
                    case IndexExpression:
                        return self.build_index_expression(node, node_byte, text_length)
                    case CastExpression:
                        return self.build_cast_expression(node, node_byte, text_length)
                    case LocaleExpression:
                        return self.build_locale_expression(node, node_byte, text_length)
                    case LambdaExpression:
                        return self.build_lambda_expression(node, node_byte, text_length)
                    case IfExpression:
                        return self.build_if_expression(node, node_byte, text_length)
                    case MatchExpression:
                        return self.build_match_expression(node, node_byte, text_length)
                    else:
                        let start_scalar: usize = self.scalar_at(node_byte)
                        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + text_length)
                        return self.missing_expr(span)
                }
            else:
                let start_scalar: usize = self.scalar_at(node_byte)
                return self.missing_expr(ValkyrieSpan { start: start_scalar, stop: start_scalar })
        }
    }

    micro build_parenthesized_node(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize, require_tuple: bool) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut elements: ArrayList<i32> = ArrayList::new(4)
        let mut has_comma: bool = false
        let tokens: [ValkyrieBuilderToken] = match node {
            case Node(kind, text_length, children): self.collect_tokens(children, node_byte)
            else: []
        }
        let mut ti: usize = 0
        while ti < tokens.length() {
            if tokens⁅ti⁆.text == "," {
                has_comma = true
            }
            ti = ti + 1
        }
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
                                    if valkyrie_syntax_is_expression_kind(child_kind) {
                                        elements.push(self.build_expression_node(child, child_byte))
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
        if elements.length() == 0 {
            return self.push_expr(UnitLiteral, span, Ordinary)
        }
        if !require_tuple && elements.length() == 1 && !has_comma {
            return elements⁅0⁆
        }
        return self.push_expr(TupleLiteral { elements: elements.to_array() }, span, Ordinary)
    }

    micro build_prefix_expression(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut spelling: utf8 = ""
        let mut operator_span: ValkyrieSpan = empty_span()
        let mut operand: i32 = -1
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
                                    if spelling.length() == 0 {
                                        let op_start: usize = self.scalar_at(tok.start_byte)
                                        let op_span: ValkyrieSpan = self.span_here(op_start, tok.stop_byte)
                                        spelling = tok.text
                                        operator_span = op_span
                                    }
                                case Node(child_kind, child_length, child_children):
                                    if operand < 0 && valkyrie_syntax_is_expression_kind(child_kind) {
                                        operand = self.build_expression_node(child, child_byte)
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
        return self.push_expr(PrefixCall { spelling: spelling, operator_span: operator_span, operand: operand }, span, Prefix)
    }

    micro build_binary_expression(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut left: i32 = -1
        let mut right: i32 = -1
        let mut op_count: usize = 0
        let mut op_text: utf8 = ""
        let mut op_second_text: utf8 = ""
        let mut op_first_start_byte: usize = node_byte
        let mut op_first_stop_byte: usize = node_byte
        let mut op_last_stop_byte: usize = node_byte
        let mut op_tokens: [ValkyrieBuilderToken] = []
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
                                    op_tokens = op_tokens ++ [tok]
                                case Node(child_kind, child_length, child_children):
                                    if valkyrie_syntax_is_expression_kind(child_kind) {
                                        if left < 0 {
                                            left = self.build_expression_node(child, child_byte)
                                        } else if right < 0 {
                                            right = self.build_expression_node(child, child_byte)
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
        if op_tokens.length() > 0 {
            let first: ValkyrieBuilderToken = op_tokens⁅0⁆
            op_text = first.text
            op_first_start_byte = first.start_byte
            op_last_stop_byte = first.stop_byte
            if op_tokens.length() > 1 {
                let second: ValkyrieBuilderToken = op_tokens⁅1⁆
                op_second_text = second.text
                if (op_text == ">" || op_text == "<") && op_second_text == op_text && second.start_byte == first.stop_byte {
                    op_text = op_text ++ op_text
                }
                op_last_stop_byte = second.stop_byte
            }
        }
        let operator_span: ValkyrieSpan = ValkyrieSpan {
            start: self.scalar_at(op_first_start_byte),
            stop: self.scalar_at(op_last_stop_byte)
        }
        if op_text == "||" || op_text == "&&" {
            let right_span: ValkyrieSpan = self.expression_span_of(right)
            right = self.capture_expression(right, right_span)
        }
        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + node_len)
        return self.push_expr(InfixCall {
            spelling: op_text,
            operator_span: operator_span,
            left: left,
            right: right
        }, span, Infix)
    }

    micro build_call_expression(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut callee: i32 = -1
        let mut args: ArrayList<i32> = ArrayList::new(4)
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
                                    if valkyrie_syntax_is_expression_kind(child_kind) {
                                        if callee < 0 {
                                            callee = self.build_expression_node(child, child_byte)
                                        } else {
                                            args.push(self.build_expression_node(child, child_byte))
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
        return self.push_expr(Call { callee: callee, arguments: args.to_array() }, span, Ordinary)
    }

    micro build_field_expression(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut object: i32 = -1
        let mut field: utf8 = ""
        let mut field_form: ValkyrieFunctionForm = Ordinary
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
                                    if valkyrie_builder_token_is_field_name(tok) {
                                        field = tok.text
                                        field_form = self.member_form_from_token(tok)
                                    }
                                case Node(child_kind, child_length, child_children):
                                    if object < 0 && valkyrie_syntax_is_expression_kind(child_kind) {
                                        object = self.build_expression_node(child, child_byte)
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
        return self.push_expr(Field { object: object, field: field }, span, field_form)
    }

    micro build_deref_expression(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut value: i32 = -1
        let mut mutable: bool = false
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
                                    if tok.text == "◆" {
                                        mutable = true
                                    }
                                case Node(child_kind, child_length, child_children):
                                    if value < 0 && valkyrie_syntax_is_expression_kind(child_kind) {
                                        value = self.build_expression_node(child, child_byte)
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
        return self.push_expr(Deref { value: value, mutable: mutable }, span, Ordinary)
    }

    micro build_index_expression(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let tokens: [ValkyrieBuilderToken] = match node {
            case Node(kind, text_length, children): self.collect_tokens(children, node_byte)
            else: []
        }
        let mut cardinal: bool = false
        let mut ti: usize = 0
        while ti < tokens.length() {
            if tokens⁅ti⁆.text == "⁅" || tokens⁅ti⁆.text == "::" {
                cardinal = true
            }
            ti = ti + 1
        }
        let mut object: i32 = -1
        let mut index_expr: i32 = -1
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
                                    if valkyrie_syntax_is_expression_kind(child_kind) {
                                        if object < 0 {
                                            object = self.build_expression_node(child, child_byte)
                                        } else if index_expr < 0 {
                                            index_expr = self.build_expression_node(child, child_byte)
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
        return self.push_expr(Index { object: object, index: index_expr, cardinal: cardinal }, span, Ordinary)
    }

    micro build_cast_expression(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut value: i32 = -1
        let mut ty: utf8 = ""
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
                                    if value < 0 && valkyrie_syntax_is_expression_kind(child_kind) {
                                        value = self.build_expression_node(child, child_byte)
                                    } else if valkyrie_syntax_is_type_kind(child_kind) {
                                        let type_id: i32 = self.build_type_node(child, child_byte)
                                        ty = self.render_type_syntax(type_id)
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
        return self.push_expr(Cast { value: value, ty: ty }, span, Ordinary)
    }

    micro build_locale_expression(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let tokens: [ValkyrieBuilderToken] = match node {
            case Node(kind, text_length, children): self.collect_tokens(children, node_byte)
            else: []
        }
        let mut key: utf8 = ""
        let mut ti: usize = 0
        while ti < tokens.length() {
            let tok: ValkyrieBuilderToken = tokens⁅ti⁆
            if valkyrie_builder_token_is_identifier(tok) {
                if key.length() > 0 {
                    key = key ++ "."
                }
                key = key ++ tok.text
            }
            ti = ti + 1
        }
        let mut arguments: ArrayList<i32> = ArrayList::new(2)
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
                                    if valkyrie_syntax_is_expression_kind(child_kind) {
                                        arguments.push(self.build_expression_node(child, child_byte))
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
        return self.push_expr(LocaleRef { key: key, arguments: arguments.to_array() }, span, Ordinary)
    }

    micro build_lambda_expression(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut keyword: utf8 = "micro"
        let mut kw_span: ValkyrieSpan = empty_span()
        let mut parameters: ArrayList<ValkyrieParameter> = ArrayList::new(2)
        let mut return_type: utf8 = ""
        let mut return_type_syntax: i32 = -1
        let mut body_block: i32 = -1
        match node {
            case Node(kind, text_length, children):
                let mut cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(children, node_byte)
                let mut first_token_seen: bool = false
                let mut running: bool = true
                while running {
                    match cursor.peek() {
                        case Some(_):
                            let child_byte: usize = cursor.peek_byte()
                            let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = cursor.next().unwrap()
                            match child {
                                case Token(token_kind, token_length):
                                    if !first_token_seen {
                                        let tok: ValkyrieBuilderToken = self.token_of(child, child_byte)
                                        keyword = tok.text
                                        kw_span = self.token_span(tok)
                                        first_token_seen = true
                                    }
                                case Node(child_kind, child_length, child_children):
                                    match child_kind {
                                        case Parameter:
                                            parameters.push(self.build_parameter_node(child, child_byte, true))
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
                                        case Block:
                                            body_block = self.build_block_node(child, child_byte, true)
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
        let stop_scalar: usize = self.scalar_at(node_byte + node_len)
        let span: ValkyrieSpan = ValkyrieSpan { start: start_scalar, stop: stop_scalar }
        let function_index: i32 = self._functions.length() as i32
        self._functions.push(ValkyrieFunction {
            name: IdentifierNode { name: "", span: kw_span },
            keyword: keyword,
            form: Ordinary,
            owner_type: self._lambda_owner_type,
            namespace_path: self._namespace,
            type_parameters: self._lambda_type_parameters,
            parameters: parameters.to_array(),
            return_type: return_type,
            return_type_syntax: return_type_syntax,
            bounds: [],
            has_body: true,
            body_block: body_block,
            attributes: [],
            is_private: true,
            is_lambda: true,
            span: span
        })
        return self.push_expr(Lambda { function_index: function_index }, span, Ordinary)
    }

    micro build_if_expression(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let tokens: [ValkyrieBuilderToken] = match node {
            case Node(kind, text_length, children): self.collect_tokens(children, node_byte)
            else: []
        }
        let mut has_else: bool = false
        let mut ti: usize = 0
        while ti < tokens.length() {
            if tokens⁅ti⁆.text == "else" {
                has_else = true
            }
            ti = ti + 1
        }
        let mut condition: i32 = -1
        let mut then_block: i32 = -1
        let mut else_block: i32 = -1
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
                                        case Block:
                                            let block_id: i32 = self.build_block_node(child, child_byte, true)
                                            if then_block < 0 {
                                                then_block = block_id
                                            } else {
                                                else_block = block_id
                                            }
                                        case IfExpression:
                                            let nested: i32 = self.build_if_expression(child, child_byte, child_length)
                                            let nested_span: ValkyrieSpan = self.expression_span_of(nested)
                                            else_block = self.push_block(ValkyrieBlock {
                                                statements: [],
                                                has_tail: true,
                                                tail: nested,
                                                span: nested_span
                                            })
                                        else:
                                            if valkyrie_syntax_is_expression_kind(child_kind) && condition < 0 {
                                                condition = self.build_expression_node(child, child_byte)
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
        return self.push_expr(IfExpr {
            condition: condition,
            then_block: then_block,
            has_else: has_else,
            else_block: else_block
        }, span, Ordinary)
    }

    micro build_match_expression(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut scrutinee: i32 = -1
        let mut arms: ArrayList<i32> = ArrayList::new(4)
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
                                        case MatchArm:
                                            let arm_ids: [i32] = self.build_match_arm_node(child, child_byte, child_length)
                                            let mut ai: usize = 0
                                            while ai < arm_ids.length() {
                                                arms.push(arm_ids⁅ai⁆)
                                                ai = ai + 1
                                            }
                                        else:
                                            if scrutinee < 0 && valkyrie_syntax_is_expression_kind(child_kind) {
                                                scrutinee = self.build_expression_node(child, child_byte)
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
        return self.push_expr(MatchExpr { scrutinee: scrutinee, arms: arms.to_array() }, span, Ordinary)
    }

    # ── 模式与 match 分支 ───────────────────────────────────────

    micro build_pattern_node(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let tokens: [ValkyrieBuilderToken] = match node {
            case Node(kind, text_length, children): self.collect_tokens(children, node_byte)
            else: []
        }
        let mut kind: ValkyriePatternKind = VariantName
        let mut token_kind: ValkyrieTokenKind = Identifier
        let mut text: utf8 = ""
        let mut bindings_arr: [utf8] = []
        let mut fields_arr: [utf8] = []
        if tokens.length() > 0 {
            let first: ValkyrieBuilderToken = tokens⁅0⁆
            token_kind = first.kind
            text = first.text
            match first.kind {
                case Integer:
                    kind = Literal
                case Float:
                    kind = Literal
                case Text:
                    kind = Literal
                case Character:
                    kind = Literal
                case Byte:
                    kind = Literal
                case Identifier:
                    if first.text == "_" {
                        kind = Wildcard
                    } else if first.text == "true" || first.text == "false" {
                        kind = Literal
                    } else if tokens.length() > 1 && tokens⁅1⁆.text == "(" {
                        kind = VariantPositional
                    } else if tokens.length() > 1 && tokens⁅1⁆.text == "\{" {
                        kind = VariantRecord
                    } else {
                        kind = VariantName
                    }
                else:
                    kind = VariantName
            }
            if valkyrie_builder_pattern_kind_is_literal(kind) {
                let base: usize = self.scalar_at(tokens⁅0⁆.start_byte)
                let capture_opt: Option<ValkyrieQuoteCapture> = valkyrie_parse_quote_capture(text, base)
                match capture_opt {
                    case Some(capture):
                        match valkyrie_decode_quoted_token(text, base) {
                            case Fine(decoded):
                                text = decoded
                            case Fail(diagnostic):
                                self.push_diagnostic(diagnostic)
                        }
                    case None:
                        ()
                }
            }
            if valkyrie_builder_pattern_kind_is_variant_binding(kind) {
                let mut i: usize = 2
                while i < tokens.length() {
                    let tok: ValkyrieBuilderToken = tokens⁅i⁆
                    if tok.text == ")" || tok.text == "\}" {
                        break
                    }
                    if valkyrie_builder_token_is_identifier(tok) {
                        if i + 1 < tokens.length() && tokens⁅i + 1⁆.text == ":" && i + 2 < tokens.length() && valkyrie_builder_token_is_identifier(tokens⁅i + 2⁆) {
                            let field_name: utf8 = tok.text
                            let binding_name: utf8 = tokens⁅i + 2⁆.text
                            fields_arr = fields_arr ++ [field_name]
                            bindings_arr = bindings_arr ++ [binding_name]
                            i = i + 3
                        } else {
                            let item_name: utf8 = tok.text
                            bindings_arr = bindings_arr ++ [item_name]
                            fields_arr = fields_arr ++ [item_name]
                            i = i + 1
                        }
                    } else {
                        i = i + 1
                    }
                }
            }
        }
        let span: ValkyrieSpan = self.span_here(start_scalar, node_byte + node_len)
        return self.push_pattern(ValkyriePattern {
            kind: kind,
            token_kind: token_kind,
            text: text,
            bindings: bindings_arr,
            binding_fields: fields_arr,
            span: span
        })
    }

    micro build_match_arm_node(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, node_len: usize) -> [i32] {
        let arm_start_scalar: usize = self.scalar_at(node_byte)
        let mut pattern_ids: ArrayList<i32> = ArrayList::new(2)
        let mut guard: i32 = -1
        let mut body_block: i32 = -1
        let mut body_expr: i32 = -1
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
                                case Node(child_kind, child_length, child_children):
                                    match child_kind {
                                        case Pattern:
                                            pattern_ids.push(self.build_pattern_node(child, child_byte, child_length))
                                        case Block:
                                            body_block = self.build_block_node_with_start(child, child_byte, true, arm_start_scalar)
                                            let block_span: ValkyrieSpan = self._blocks⁅body_block as usize⁆.span
                                            body_expr = self.push_expr(BlockExpr { block: body_block }, block_span, Ordinary)
                                        else:
                                            if guard < 0 && valkyrie_syntax_is_expression_kind(child_kind) {
                                                guard = self.build_expression_node(child, child_byte)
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
        let arm_stop_scalar: usize = self.scalar_at(node_byte + node_len)
        let arm_span: ValkyrieSpan = ValkyrieSpan { start: arm_start_scalar, stop: arm_stop_scalar }
        let mut arms: ArrayList<i32> = ArrayList::new(2)
        if pattern_ids.length() == 0 {
            let arm_id: i32 = self._match_arms.length() as i32
            self._match_arms.push(ValkyrieMatchArm {
                pattern: -1,
                guard: -1,
                body: body_expr,
                span: arm_span
            })
            arms.push(arm_id)
        } else {
            let mut pi: usize = 0
            while pi < pattern_ids.length() {
                let arm_id: i32 = self._match_arms.length() as i32
                self._match_arms.push(ValkyrieMatchArm {
                    pattern: pattern_ids⁅pi⁆,
                    guard: guard,
                    body: body_expr,
                    span: arm_span
                })
                arms.push(arm_id)
                pi = pi + 1
            }
        }
        return arms.to_array()
    }
}

micro valkyrie_build_module_ast(path: utf8, tree: SyntaxTree<ValkyrieTokenKind, ValkyrieSyntaxKind>, source: TextSource) -> ValkyrieAstBuildResult {
    let view_opt: Option<SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>> = new_syntax_tree_view(tree, source)
    match view_opt {
        case Some(view):
            let mut builder: ValkyrieAstBuilder = ValkyrieAstBuilder::new(path, view)
            let root: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = syntax_tree_view_root(view)
            builder.build_file(root)
            let diagnostics: [ValkyrieDiagnostic] = builder.diagnostics()
            let module: ValkyrieModule = builder.module()
            return ValkyrieAstBuildResult { module: module, diagnostics: diagnostics }
        case None:
            let mut diagnostics: ArrayList<ValkyrieDiagnostic> = ArrayList::new(1)
            diagnostics.push(new_valkyrie_diagnostic(path, "valkyrie.parse.cst_view", "syntax tree view is not bound to this source", 0, 0, 1, 1))
            return ValkyrieAstBuildResult {
                module: empty_valkyrie_module(path),
                diagnostics: diagnostics.to_array()
            }
    }
}
