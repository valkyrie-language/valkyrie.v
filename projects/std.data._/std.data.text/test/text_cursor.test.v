namespace std.data.text;

using std.data.text;
using std.data.text.{Builder, LexScanner, LexScannerCheckpoint, ParserSyntaxKind, ParserTokenView, PrattExprNode, PrattOperandSpan, PrattRule, PrattRunResult, PrattTable, SyntaxBuilder, SyntaxNode, TextCursor, TextCursorCheckpoint, TokenStream, TokenStreamCheckpoint, TokenStreamCursor};
using std.collection.{ArrayList};
using std.diagnostic.{Span, new_span};
using std.data.{new_data_source_identity};
using std.types.{Option, Some, None};

micro tc_is_ident_start(ch: char) -> bool {
    return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch == '_'
}

micro tc_is_ident_continue(ch: char) -> bool {
    return tc_is_ident_start(ch) || (ch >= '0' && ch <= '9')
}

micro tc_is_space(ch: char) -> bool {
    return ch == ' ' || ch == '\n' || ch == '\t' || ch == '\r'
}

micro tc_is_digit(ch: char) -> bool {
    return ch >= '0' && ch <= '9'
}

micro tc_token_is_trivia(token: DataToken<usize>) -> bool {
    return token.kind == 0
}

# 游标反例：UTF-8 码点不可分割、越界收敛、子视图拒绝截断编码单元、
# 回溯恢复位置但保留观察事实。
[test]
micro test_text_cursor_counterexamples() -> unit {
    let source_text: utf8 = "a中😀b"
    let source: TextSource = text_source_new(new_data_source_identity(1, "text-cursor"), 0, source_text)
    if source.byte_length != 9 {
        panic("fixture byte length changed")
    }
    let mut cursor: TextCursor = text_cursor(source)
    match cursor.advance() {
        case Some(ch):
            if ch != 'a' {
                panic("first code point must be a")
            }
        case None:
            panic("first code point must exist")
    }
    if cursor.position() != 1 {
        panic("ascii code point must advance one byte")
    }
    match cursor.peek() {
        case Some(ch):
            if ch != '中' {
                panic("peek must observe the next code point")
            }
        case None:
            panic("peek must observe 中")
    }
    match cursor.advance() {
        case Some(ch):
            ()
        case None:
            panic("中 must advance")
    }
    if cursor.position() != 4 {
        panic("three-byte code point must land on boundary 4")
    }
    match cursor.advance() {
        case Some(ch):
            ()
        case None:
            panic("emoji must advance")
    }
    if cursor.position() != 8 {
        panic("four-byte code point must land on boundary 8")
    }
    let checkpoint: TextCursorCheckpoint = cursor.checkpoint()
    match cursor.advance() {
        case Some(ch):
            ()
        case None:
            panic("b must advance")
    }
    if cursor.position() != 9 || !cursor.at_end() {
        panic("cursor must reach end at boundary 9")
    }
    cursor.restore(checkpoint)
    if cursor.position() != 8 || cursor.at_end() {
        panic("restore must return to boundary 8")
    }
    if cursor.examined_end != 9 {
        panic("restore must keep observed boundary facts")
    }
    match cursor.advance() {
        case Some(ch):
            ()
        case None:
            panic("b must still advance after restore")
    }
    if !cursor.at_end() || cursor.advance().is_some() || cursor.peek().is_some() {
        panic("cursor beyond end must not consume")
    }
    if !cursor.observed_end_of_input {
        panic("end-of-input observation must be recorded")
    }
    let base: TextCursor = text_cursor(source)
    if base.bounded(0, 5).is_some() {
        panic("sub-cursor must reject splitting the four-byte code point")
    }
    if base.bounded(2, 4).is_some() {
        panic("sub-cursor must reject starting inside a code point")
    }
    if base.bounded(4, 8).is_none() {
        panic("sub-cursor must accept exact code point boundaries")
    }
    let window: TextCursor = base.bounded(0, 4).unwrap()
    if window.byte_length() != 4 || window.position() != 0 || window.bound_end != 4 {
        panic("bounded cursor geometry mismatch")
    }
}

# 扫描原语反例：标识符/空白/数字/行注释/嵌套定界与失败不消费。
[test]
micro test_lex_scanner_primitives() -> unit {
    let source_text: utf8 = "foo_1 + 42 // note\n(a(b)c)"
    let source: TextSource = text_source_new(new_data_source_identity(2, "lex-scanner"), 0, source_text)
    let mut scanner: LexScanner<usize> = lex_scanner::<usize>(source, 0)
    match scanner.scan_identifier(tc_is_ident_start, tc_is_ident_continue) {
        case Some(span):
            if span.start != 0 || span.end != 5 || scanner.slice(span.start, span.end) != "foo_1" {
                panic("identifier span mismatch")
            }
        case None:
            panic("identifier must scan")
    }
    match scanner.scan_space(tc_is_space) {
        case Some(span):
            if span.start != 5 || span.end != 6 {
                panic("space span mismatch")
            }
        case None:
            panic("space must scan")
    }
    if !scanner.scan_literal("+") || scanner.position() != 7 {
        panic("literal must advance past +")
    }
    let before_failure: usize = scanner.position()
    if scanner.scan_literal("++") || scanner.position() != before_failure {
        panic("failed literal must not move")
    }
    if scanner.scan_identifier(tc_is_ident_start, tc_is_ident_continue).is_some() || scanner.position() != 7 {
        panic("identifier on space must fail without moving")
    }
    if scanner.scan_space(tc_is_space).is_none() {
        panic("space before digits must scan")
    }
    match scanner.scan_digits(tc_is_digit) {
        case Some(span):
            if span.start != 8 || span.end != 10 {
                panic("digit span mismatch")
            }
        case None:
            panic("digits must scan")
    }
    if scanner.scan_space(tc_is_space).is_none() {
        panic("space before comment must scan")
    }
    match scanner.scan_line_comment("//") {
        case Some(span):
            if span.start != 11 || span.end != 18 || scanner.slice(span.start, span.end) != "// note" {
                panic("line comment span mismatch")
            }
        case None:
            panic("line comment must scan")
    }
    match scanner.peek() {
        case Some(ch):
            if ch != '\n' {
                panic("line comment must not swallow the newline")
            }
        case None:
            panic("newline must remain")
    }
    if !scanner.scan_literal("\n") {
        panic("newline must be consumed explicitly")
    }
    let delimited_start: usize = scanner.position()
    match scanner.scan_delimited("(", ")") {
        case Some(span):
            if span.start != delimited_start || span.end != source.byte_length {
                panic("nested delimiter span mismatch")
            }
            if scanner.slice(span.start, span.end) != "(a(b)c)" {
                panic("nested delimiter slice mismatch")
            }
        case None:
            panic("nested delimiter must scan to matching close")
    }
    let mut unclosed: LexScanner<usize> = lex_scanner::<usize>(text_source_new(new_data_source_identity(3, "unclosed"), 0, "(a(b)"), 0)
    if unclosed.scan_delimited("(", ")").is_some() || unclosed.position() != 0 {
        panic("unclosed delimiter must fail and roll back")
    }
    # 状态与位置一起进入检查点并一起回溯。
    let mut stateful: LexScanner<usize> = lex_scanner::<usize>(text_source_new(new_data_source_identity(4, "stateful"), 0, "ab"), 1)
    let state_checkpoint: LexScannerCheckpoint<usize> = stateful.checkpoint()
    stateful.set_state(9)
    let _c: Option<char> = stateful.advance()
    stateful.restore(state_checkpoint)
    if stateful.state() != 1 || stateful.position() != 0 {
        panic("checkpoint must restore scanner state and position")
    }
}

# 词法流反例：两通道划分、trivia 通道可按区间取回、游标按通道前进。
[test]
micro test_token_stream_channels() -> unit {
    let tokens: [DataToken<usize>] = [
        new_data_token::<usize>(0, 0, 1),
        new_data_token::<usize>(7, 1, 4),
        new_data_token::<usize>(0, 4, 5),
        new_data_token::<usize>(8, 5, 6),
        new_data_token::<usize>(7, 6, 7)
    ]
    let stream: TokenStream<usize> = token_stream::<usize>(tokens, tc_token_is_trivia)
    if !token_stream_is_partitioned(stream) {
        panic("channels must partition all slots")
    }
    if token_stream_significant_length(stream) != 3 || token_stream_trivia_length(stream) != 2 {
        panic("channel counts mismatch")
    }
    let significant: [DataToken<usize>] = token_stream_significant_tokens(stream)
    if significant⁅0⁆.span.start != 1 || significant⁅1⁆.span.start != 5 || significant⁅2⁆.span.start != 6 {
        panic("significant channel order mismatch")
    }
    let trivia: [DataToken<usize>] = token_stream_trivia_tokens(stream)
    if trivia.length() != 2 || trivia⁅0⁆.span.start != 0 || trivia⁅1⁆.span.start != 4 {
        panic("trivia channel order mismatch")
    }
    let inner_trivia: [DataToken<usize>] = token_stream_trivia_in(stream, new_span(4, 6))
    if inner_trivia.length() != 1 || inner_trivia⁅0⁆.span.start != 4 {
        panic("trivia in span mismatch")
    }
    let mut cursor: TokenStreamCursor<usize> = token_stream_cursor(stream)
    match cursor.next_significant() {
        case Some(token):
            if token.span.start != 1 {
                panic("first significant token must skip leading trivia")
            }
        case None:
            panic("significant channel must have a token")
    }
    let checkpoint: TokenStreamCheckpoint = cursor.checkpoint()
    match cursor.next_significant() {
        case Some(token):
            if token.span.start != 5 {
                panic("second significant token mismatch")
            }
        case None:
            panic("second significant token must exist")
    }
    cursor.restore(checkpoint)
    match cursor.next_trivia() {
        case Some(token):
            if token.span.start != 4 {
                panic("next trivia from slot 2 must find slot 2")
            }
        case None:
            panic("trivia must exist from checkpoint slot")
    }
    let sliced: [DataToken<usize>] = cursor.slice(1, 3)
    if sliced.length() != 2 || sliced⁅0⁆.span.start != 1 || sliced⁅1⁆.span.start != 4 {
        panic("slice must preserve contiguous order")
    }
}

structure TcPrattToken {
    kind: usize
    length: usize
}

micro tc_pratt_spelling(token: TcPrattToken) -> utf8 {
    return "t"
}

micro tc_pratt_length(token: TcPrattToken) -> usize {
    return token.length
}

micro tc_pratt_is_keyword(token: TcPrattToken) -> bool {
    return false
}

micro tc_pratt_is_symbol(token: TcPrattToken) -> bool {
    return false
}

micro tc_pratt_is_end(token: TcPrattToken) -> bool {
    return false
}

micro tc_pratt_classify(token: TcPrattToken) -> usize {
    return token.kind
}

micro tc_pratt_token_kind(token: TcPrattToken) -> usize {
    return token.kind
}

class TcPrattContext {
    consumed: usize
}

imply TcPrattContext {
    micro note_consumed(mut self) -> unit {
        self.consumed = self.consumed + 1
    }
}

micro tc_pratt_bind_kind(kind: ParserSyntaxKind) -> usize {
    return kind.index
}

micro tc_pratt_parse_operand(context: TcPrattContext, input: ParserTokenView<TcPrattToken, usize>, position: usize) -> Option<PrattOperandSpan> {
    if position >= input.tokens.length() {
        return None
    }
    let token: TcPrattToken = input.tokens⁅position⁆
    if token.kind != 9 {
        return None
    }
    context.note_consumed()
    return Some(PrattOperandSpan {
        stop: position + 1,
        examined_end: position + 1
    })
}

micro tc_pratt_emit_operand(context: TcPrattContext, mut builder: SyntaxBuilder<usize, usize>, node: PrattExprNode, start: usize, stop: usize) -> unit {
    builder.begin_node(30)
    let mut index: usize = start
    while index < stop {
        builder.token_leaf(7, 1)
        index = index + 1
    }
    builder.finish_node()
}

micro tc_pratt_tokens(kinds: [usize]) -> [TcPrattToken] {
    let mut result: ArrayList<TcPrattToken> = ArrayList::new(kinds.length())
    let mut index: usize = 0
    while index < kinds.length() {
        result.push(TcPrattToken { kind: kinds⁅index⁆, length: 1 })
        index = index + 1
    }
    return result.to_array()
}

micro tc_pratt_table() -> PrattTable {
    return pratt_table([
        PrattRule { kind: 3, left_power: 0, right_power: 0, prefix_power: 80, syntax: ParserSyntaxKind { index: 30 } },
        PrattRule { kind: 1, left_power: 50, right_power: 51, prefix_power: 0, syntax: ParserSyntaxKind { index: 11 } },
        PrattRule { kind: 2, left_power: 60, right_power: 61, prefix_power: 0, syntax: ParserSyntaxKind { index: 12 } },
        PrattRule { kind: 4, left_power: 70, right_power: 70, prefix_power: 0, syntax: ParserSyntaxKind { index: 13 } }
    ])
}

# Pratt 执行循环反例：优先级、前缀绑定高于中缀、左/右结合与绿树事件发射。
[test]
micro test_pratt_expression_loop_and_events() -> unit {
    let table: PrattTable = tc_pratt_table()
    let mixed: [TcPrattToken] = tc_pratt_tokens([3, 9, 1, 9, 2, 9])
    let language: TcPrattContext = TcPrattContext { consumed: 0 }
    let mixed_view: ParserTokenView<TcPrattToken, usize> = parser_token_view::<TcPrattToken, usize>(
        mixed, tc_pratt_token_kind, tc_pratt_spelling, tc_pratt_length, tc_pratt_is_keyword, tc_pratt_is_symbol, tc_pratt_is_end, true
    )
    let mixed_result: PrattRunResult = run_pratt_expression::<TcPrattToken, usize, usize, TcPrattContext>(
        table, mixed_view, tc_pratt_classify, tc_pratt_bind_kind, language, tc_pratt_parse_operand, 0, 0, new_data_settings(64, 0)
    )
    if !mixed_result.ok || mixed_result.next != 6 || language.consumed != 3 {
        panic("mixed expression must parse three atoms")
    }
    match mixed_result.expression {
        case Some(expression):
            if expression.nodes.length() != 6 {
                panic("mixed expression node count mismatch")
            }
            # 根是 `+`；其左是前缀 `-a`，右是 `b * c`。
            match expression.nodes⁅expression.root as usize⁆ {
                case PrattInfix { syntax, operator, left, right, start, stop }:
                    if syntax.index != 11 || operator != 2 || left != 1 || right != 4 || start != 0 || stop != 6 {
                        panic("mixed root shape mismatch")
                    }
                case PrattAtom { start, stop }:
                    panic("root must be infix")
                case PrattPrefix { syntax, operator, operand, start, stop }:
                    panic("root must be infix")
            }
            match expression.nodes⁅1⁆ {
                case PrattPrefix { syntax, operator, operand, start, stop }:
                    if syntax.index != 30 || operator != 0 || operand != 0 || start != 0 || stop != 2 {
                        panic("prefix node shape mismatch")
                    }
                case PrattAtom { start, stop }:
                    panic("node 1 must be prefix")
                case PrattInfix { syntax, operator, left, right, start, stop }:
                    panic("node 1 must be prefix")
            }
            let mut builder: SyntaxBuilder<usize, usize> = SyntaxBuilder::new()
            pratt_emit_expression::<usize, usize, TcPrattContext>(builder, expression, language, tc_pratt_emit_operand)
            match builder.build() {
                case Some(tree):
                    if syntax_node_length(tree.root) != 6 || !syntax_tree_is_valid(tree) {
                        panic("pratt tree must cover every token length")
                    }
                case None:
                    panic("pratt tree must have a root")
            }
        case None:
            panic("mixed expression must produce node table")
    }

    # 左结合：a + b + c 的根右操作数是原子 c。
    let left_assoc: [TcPrattToken] = tc_pratt_tokens([9, 1, 9, 1, 9])
    let left_view: ParserTokenView<TcPrattToken, usize> = parser_token_view::<TcPrattToken, usize>(
        left_assoc, tc_pratt_token_kind, tc_pratt_spelling, tc_pratt_length, tc_pratt_is_keyword, tc_pratt_is_symbol, tc_pratt_is_end, true
    )
    let left_result: PrattRunResult = run_pratt_expression::<TcPrattToken, usize, usize, TcPrattContext>(
        table, left_view, tc_pratt_classify, tc_pratt_bind_kind, language, tc_pratt_parse_operand, 0, 0, new_data_settings(64, 0)
    )
    match left_result.expression {
        case Some(expression):
            match expression.nodes⁅expression.root as usize⁆ {
                case PrattInfix { syntax, operator, left, right, start, stop }:
                    if operator != 3 || right < 0 {
                        panic("left associative root mismatch")
                    }
                    match expression.nodes⁅right as usize⁆ {
                        case PrattAtom { start, stop }:
                            if start != 4 || stop != 5 {
                                panic("left associative root right must be the last atom")
                            }
                        case PrattPrefix { syntax, operator, operand, start, stop }:
                            panic("left associative right must be atom")
                        case PrattInfix { syntax, operator, left, right, start, stop }:
                            panic("left associative right must be atom")
                    }
                case PrattAtom { start, stop }:
                    panic("left associative root must be infix")
                case PrattPrefix { syntax, operator, operand, start, stop }:
                    panic("left associative root must be infix")
            }
        case None:
            panic("left associative expression must parse")
    }

    # 右结合：a ^ b ^ c 的根右操作数本身是 ^。
    let right_assoc: [TcPrattToken] = tc_pratt_tokens([9, 4, 9, 4, 9])
    let right_view: ParserTokenView<TcPrattToken, usize> = parser_token_view::<TcPrattToken, usize>(
        right_assoc, tc_pratt_token_kind, tc_pratt_spelling, tc_pratt_length, tc_pratt_is_keyword, tc_pratt_is_symbol, tc_pratt_is_end, true
    )
    let right_result: PrattRunResult = run_pratt_expression::<TcPrattToken, usize, usize, TcPrattContext>(
        table, right_view, tc_pratt_classify, tc_pratt_bind_kind, language, tc_pratt_parse_operand, 0, 0, new_data_settings(64, 0)
    )
    match right_result.expression {
        case Some(expression):
            match expression.nodes⁅expression.root as usize⁆ {
                case PrattInfix { syntax, operator, left, right, start, stop }:
                    match expression.nodes⁅right as usize⁆ {
                        case PrattInfix { syntax, operator, left, right, start, stop }:
                            if operator != 3 {
                                panic("right associative nested operator mismatch")
                            }
                        case PrattAtom { start, stop }:
                            panic("right associative root right must be infix")
                        case PrattPrefix { syntax, operator, operand, start, stop }:
                            panic("right associative root right must be infix")
                    }
                case PrattAtom { start, stop }:
                    panic("right associative root must be infix")
                case PrattPrefix { syntax, operator, operand, start, stop }:
                    panic("right associative root must be infix")
            }
        case None:
            panic("right associative expression must parse")
    }

    # 原子缺席必须失败，不能吞掉运算符。
    let broken: [TcPrattToken] = tc_pratt_tokens([9, 1])
    let broken_view: ParserTokenView<TcPrattToken, usize> = parser_token_view::<TcPrattToken, usize>(
        broken, tc_pratt_token_kind, tc_pratt_spelling, tc_pratt_length, tc_pratt_is_keyword, tc_pratt_is_symbol, tc_pratt_is_end, true
    )
    let broken_result: PrattRunResult = run_pratt_expression::<TcPrattToken, usize, usize, TcPrattContext>(
        table, broken_view, tc_pratt_classify, tc_pratt_bind_kind, language, tc_pratt_parse_operand, 0, 0, new_data_settings(64, 0)
    )
    if broken_result.ok || broken_result.expression.is_some() || broken_result.next != 0 {
        panic("missing rhs atom must fail")
    }
}

# 无损覆盖反例：宽度必须连续求和等于父宽度，Missing 必须零宽。
[test]
micro test_cst_children_cover_counterexamples() -> unit {
    let first: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(7, 5)
    let second: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(8, 7)
    let covered: SyntaxNode<usize, usize> = new_syntax_node::<usize, usize>(1, 12, [first, second])
    if !syntax_node_validate_lengths::<usize, usize>(covered) || syntax_node_length::<usize, usize>(covered) != 12 {
        panic("adjacent children must cover parent length")
    }
    let short: SyntaxNode<usize, usize> = new_syntax_node::<usize, usize>(1, 12, [
        new_syntax_token::<usize, usize>(7, 5),
        new_syntax_token::<usize, usize>(8, 6)
    ])
    if syntax_node_validate_lengths::<usize, usize>(short) {
        panic("children shorter than parent must not validate")
    }
    let missing: SyntaxNode<usize, usize> = new_syntax_missing::<usize, usize>(0, "absent")
    let tail: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(8, 7)
    let with_missing: SyntaxNode<usize, usize> = new_syntax_node::<usize, usize>(1, 12, [
        new_syntax_token::<usize, usize>(7, 5), missing, tail
    ])
    if !syntax_node_validate_lengths::<usize, usize>(with_missing) {
        panic("zero-width missing placeholder must preserve length coverage")
    }
    let bad_missing: SyntaxNode<usize, usize> = new_syntax_missing::<usize, usize>(1, "illegal")
    if syntax_node_validate_lengths::<usize, usize>(bad_missing) {
        panic("non-zero-width missing node must not validate")
    }
}

[test]
micro skip_scalar_preserves_bounded_observations() -> unit {
    let source: TextSource = text_source_new(new_data_source_identity(17, "scalar-skip"), 0, "a中😀\u0000z")
    let mut cursor: TextCursor = text_cursor_bounded(source, 1, 9).unwrap()
    let start: TextCursorCheckpoint = cursor.checkpoint()
    if !cursor.skip_scalar() || cursor.position() != 4 || cursor.examined_end != 4 {
        panic("skip must observe and consume the three-byte scalar")
    }
    if !cursor.skip_scalar() || cursor.position() != 8 || cursor.examined_end != 8 {
        panic("skip must observe and consume the four-byte scalar")
    }
    if !cursor.skip_scalar() || cursor.position() != 9 || cursor.observed_end_of_input {
        panic("NUL consumes one byte without implying EOF")
    }
    if cursor.skip_scalar() || !cursor.observed_end_of_input || cursor.examined_end != 9 {
        panic("skip at the window boundary must not observe the following byte")
    }
    cursor.restore(start)
    if cursor.advance().unwrap() != '中' || cursor.position() != 4 || cursor.examined_end != 9 || !cursor.observed_end_of_input {
        panic("restore must retain observations, and advance still returns the scalar")
    }
}
