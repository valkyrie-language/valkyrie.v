namespace std.data.text.valkyrie;

using std.data.text.{SyntaxNode, SyntaxTree, SyntaxTreeView, TextSource, new_syntax_tree_view};
using std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.types::{Option, Some, None};

imply ValkyrieAstBuilder {
    micro build_block_node(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, accepts_tail: bool) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        return self.build_block_node_with_start(node, node_byte, accepts_tail, start_scalar)
    }

    micro build_block_node_with_start(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, accepts_tail: bool, start_scalar: usize) -> i32 {
        let node_len: usize = syntax_node_length(node)
        let _advance_scalar: usize = self.scalar_at(node_byte)
        let mut stmt_ids: ArrayList<i32> = ArrayList::new(8)
        let mut has_tail: bool = false
        let mut tail: i32 = -1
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
                                        case LetStatement:
                                            stmt_ids.push(self.build_let_statement(child, child_byte))
                                        case ReturnStatement:
                                            stmt_ids.push(self.build_return_statement(child, child_byte))
                                        case IfStatement:
                                            stmt_ids.push(self.build_if_statement(child, child_byte))
                                        case WhileStatement:
                                            stmt_ids.push(self.build_while_statement(child, child_byte))
                                        case LoopInStatement:
                                            stmt_ids.push(self.build_loop_in_statement(child, child_byte))
                                        case BreakStatement:
                                            stmt_ids.push(self.build_break_statement(child, child_byte, false))
                                        case ContinueStatement:
                                            stmt_ids.push(self.build_break_statement(child, child_byte, true))
                                        case RaiseStatement:
                                            stmt_ids.push(self.build_raise_statement(child, child_byte))
                                        case AssignmentStatement:
                                            stmt_ids.push(self.build_assignment_statement(child, child_byte))
                                        case ExpressionStatement:
                                            let stmt_start: usize = self.scalar_at(child_byte)
                                            let mut expr_id: i32 = -1
                                            let mut inner_cursor: ValkyrieChildCursor = ValkyrieChildCursor::new(child_children, child_byte)
                                            let mut inner_running: bool = true
                                            let mut has_semi: bool = false
                                            let tokens: [ValkyrieBuilderToken] = self.collect_tokens(child_children, child_byte)
                                            let mut ti: usize = 0
                                            while ti < tokens.length() {
                                                if tokens⁅ti⁆.text == ";" {
                                                    has_semi = true
                                                }
                                                ti = ti + 1
                                            }
                                            while inner_running {
                                                match inner_cursor.peek() {
                                                    case Some(_):
                                                        let item_byte: usize = inner_cursor.peek_byte()
                                                        let item: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = inner_cursor.next().unwrap()
                                                        match item {
                                                            case Node(item_kind, item_length, item_children):
                                                                if expr_id < 0 && valkyrie_syntax_is_expression_kind(item_kind) {
                                                                    expr_id = self.build_expression_node(item, item_byte)
                                                                }
                                                            else:
                                                                ()
                                                        }
                                                    case None:
                                                        inner_running = false
                                                }
                                            }
                                            let stmt_stop: usize = self.scalar_at(child_byte + child_length)
                                            if !has_semi && accepts_tail && !has_tail {
                                                tail = expr_id
                                                has_tail = true
                                            } else {
                                                let stmt_span: ValkyrieSpan = ValkyrieSpan { start: stmt_start, stop: stmt_stop }
                                                stmt_ids.push(self.push_stmt(Expr { expr: expr_id }, stmt_span))
                                            }
                                        case IfExpression:
                                            let expr_id: i32 = self.build_expression_node(child, child_byte)
                                            if accepts_tail && !has_tail {
                                                tail = expr_id
                                                has_tail = true
                                            }
                                        case MacroInsertionPoint:
                                            ()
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
        let block_span: ValkyrieSpan = ValkyrieSpan { start: start_scalar, stop: stop_scalar }
        return self.push_block(ValkyrieBlock {
            statements: stmt_ids.to_array(),
            has_tail: has_tail,
            tail: tail,
            span: block_span
        })
    }

    micro build_let_statement(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> i32 {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut is_mutable: bool = false
        let mut name: utf8 = ""
        let mut name_seen: bool = false
        let mut keyword_seen: bool = false
        let mut ty: utf8 = ""
        let mut has_type: bool = false
        let mut has_init: bool = false
        let mut init: i32 = -1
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
                                    if valkyrie_builder_token_is_identifier(tok) && !keyword_seen {
                                        keyword_seen = true
                                    } else if valkyrie_builder_token_is_identifier(tok) && tok.text == "mut" && !name_seen {
                                        is_mutable = true
                                    } else if valkyrie_builder_token_is_identifier(tok) && !name_seen {
                                        name = tok.text
                                        name_seen = true
                                    } else if tok.text == ":" {
                                        has_type = true
                                    } else if tok.text == "=" {
                                        has_init = true
                                    }
                                case Node(child_kind, child_length, child_children):
                                    if valkyrie_syntax_is_type_kind(child_kind) {
                                        let type_id: i32 = self.build_type_node(child, child_byte)
                                        ty = self.render_type_syntax(type_id)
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
        return self.push_stmt(Let {
            is_mutable: is_mutable,
            name: name,
            ty: ty,
            has_type: has_type,
            has_init: has_init,
            init: init
        }, span)
    }

    micro build_return_statement(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> i32 {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut has_value: bool = false
        let mut value: i32 = -1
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
                                        value = self.build_expression_node(child, child_byte)
                                        has_value = true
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
        return self.push_stmt(Return { has_value: has_value, value: value }, span)
    }

    micro build_raise_statement(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> i32 {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let tokens: [ValkyrieBuilderToken] = match node {
            case Node(kind, text_length, children): self.collect_tokens(children, node_byte)
            else: []
        }
        let mut span_stop_byte: usize = node_byte + node_len
        if tokens.length() > 0 {
            let last: ValkyrieBuilderToken = tokens⁅tokens.length() - 1⁆
            if last.text == ";" {
                span_stop_byte = last.start_byte
            }
        }
        let mut payload: i32 = -1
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
                                    if payload < 0 && valkyrie_syntax_is_expression_kind(child_kind) {
                                        payload = self.build_expression_node(child, child_byte)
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
        let span: ValkyrieSpan = self.span_here(start_scalar, span_stop_byte)
        return self.push_stmt(Raise { value: payload }, span)
    }

    micro build_if_statement(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> i32 {
        let node_len: usize = syntax_node_length(node)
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
                                            let block_id: i32 = self.build_block_node(child, child_byte, false)
                                            if then_block < 0 {
                                                then_block = block_id
                                            } else {
                                                else_block = block_id
                                            }
                                        case IfStatement:
                                            let nested_stmt: i32 = self.build_if_statement(child, child_byte)
                                            let nested_span: ValkyrieSpan = self._statements⁅nested_stmt as usize⁆.span
                                            let mut nested_ids: [i32] = []
                                            nested_ids = valkyrie_push(nested_ids, nested_stmt)
                                            else_block = self.push_block(ValkyrieBlock {
                                                statements: nested_ids,
                                                has_tail: false,
                                                tail: -1,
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
        return self.push_stmt(If {
            condition: condition,
            then_block: then_block,
            has_else: has_else,
            else_block: else_block
        }, span)
    }

    micro build_while_statement(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> i32 {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut condition: i32 = -1
        let mut body: i32 = -1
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
                                            body = self.build_block_node(child, child_byte, false)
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
        return self.push_stmt(While { condition: condition, body: body }, span)
    }

    micro build_loop_in_statement(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> i32 {
        let node_len: usize = syntax_node_length(node)
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut name: utf8 = ""
        let mut identifier_count: usize = 0
        let mut iterable: i32 = -1
        let mut body: i32 = -1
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
                                        if identifier_count == 1 {
                                            name = tok.text
                                        }
                                        identifier_count = identifier_count + 1
                                    }
                                case Node(child_kind, child_length, child_children):
                                    match child_kind {
                                        case Block:
                                            body = self.build_block_node(child, child_byte, false)
                                        else:
                                            if valkyrie_syntax_is_expression_kind(child_kind) && iterable < 0 {
                                                iterable = self.build_expression_node(child, child_byte)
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
        return self.push_stmt(LoopIn { name: name, iterable: iterable, body: body }, span)
    }

    micro build_break_statement(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize, is_continue: bool) -> i32 {
        let tokens: [ValkyrieBuilderToken] = match node {
            case Node(kind, text_length, children): self.collect_tokens(children, node_byte)
            else: []
        }
        let start_scalar: usize = self.scalar_at(node_byte)
        let mut stop_byte: usize = node_byte
        if tokens.length() > 0 {
            stop_byte = tokens⁅0⁆.stop_byte
        }
        let span: ValkyrieSpan = self.span_here(start_scalar, stop_byte)
        if is_continue {
            return self.push_stmt(Continue, span)
        }
        return self.push_stmt(Break, span)
    }

    micro build_assignment_statement(mut self, node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>, node_byte: usize) -> i32 {
        let start_scalar: usize = self.scalar_at(node_byte)
        let tokens: [ValkyrieBuilderToken] = match node {
            case Node(kind, text_length, children): self.collect_tokens(children, node_byte)
            else: []
        }
        let mut op_tok: ValkyrieBuilderToken = ValkyrieBuilderToken {
            kind: Symbol,
            text: "=",
            start_byte: node_byte,
            stop_byte: node_byte,
            raw: ""
        }
        let mut ti: usize = 0
        while ti < tokens.length() {
            let text: utf8 = tokens⁅ti⁆.text
            if text == "=" || text == "+=" || text == "-=" || text == "*=" || text == "/=" || text == "%=" {
                op_tok = tokens⁅ti⁆
            }
            ti = ti + 1
        }
        let mut lhs: i32 = -1
        let mut rhs: i32 = -1
        let mut rhs_stop_byte: usize = node_byte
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
                                    if valkyrie_syntax_is_expression_kind(child_kind) {
                                        if lhs < 0 {
                                            lhs = self.build_expression_node(child, child_byte)
                                        } else if rhs < 0 {
                                            rhs = self.build_expression_node(child, child_byte)
                                            rhs_stop_byte = child_byte + child_len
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
        let span: ValkyrieSpan = self.span_here(start_scalar, rhs_stop_byte)
        if op_tok.text == "=" {
            return self.push_stmt(Assign { target: lhs, value: rhs }, span)
        }
        let op_span: ValkyrieSpan = self.token_span(op_tok)
        let call: i32 = self.push_expr(InfixCall {
            spelling: op_tok.text,
            operator_span: op_span,
            left: lhs,
            right: rhs
        }, span, Infix)
        return self.push_stmt(Expr { expr: call }, span)
    }
}