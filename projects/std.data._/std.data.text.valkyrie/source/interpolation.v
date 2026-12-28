namespace std.data.text.valkyrie;

using std.types::{Option};

using std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.data.text.{TokenStream};
using std.text::{Utf8Builder};

# 字符串插值脱糖：把 `"前缀{表达式}后缀"` 改写为文本段与
# `表达式.display()` 调用经 `++` 左结合连接，匹配 Rust 种子的语言合同。
# 文本段在语法层保留原始捕获，由统一解码实现 `val_decode_cooked_text` 解码一次；
# `\{` / `\}` 为字面花括号，`\uXXXX` 解码得到的括号不再参与模板解析。
# 插值边界由共享词法规则处理注释、内层引号捕获与嵌套花括号；空表达式、缺结束
# 括号、裸结束括号与残余 token 一律结构化报错。

micro val_shift_tokens(tokens: [ValkyrieToken], offset: usize, base_line: usize, base_column: usize) -> [ValkyrieToken] {
    let mut result: ArrayList<ValkyrieToken> = ArrayList::new(tokens.length())
    let mut index: usize = 0
    while index < tokens.length() {
        let token: ValkyrieToken = tokens⁅index⁆
        let line: usize = if token.line <= 1 as usize { base_line } else { base_line + token.line - 1 as usize }
        let column: usize = if token.line <= 1 as usize { base_column + token.column - 1 as usize } else { token.column }
        result.push(ValkyrieToken {
            kind: token.kind,
            source: token.source,
            span: ValkyrieSpan {
                start: token.span.start + offset,
                stop: token.span.stop + offset
            },
            byte_start: token.byte_start,
            byte_stop: token.byte_stop,
            text_byte_start: token.text_byte_start,
            text_byte_stop: token.text_byte_stop,
            line: line,
            column: column,
            operator_name: token.operator_name,
            backtick: token.backtick
        })
        index = index + 1
    }
    return result.to_array()
}

micro val_shift_lex_result(lexed: ValkyrieLexResult, offset: usize, base_line: usize, base_column: usize) -> ValkyrieLexResult {
    let shifted_tokens: [ValkyrieToken] = val_shift_tokens(lexed.tokens, offset, base_line, base_column)
    let shifted_stream: TokenStream<ValkyrieTokenKind> = valkyrie_build_token_stream(shifted_tokens)
    return ValkyrieLexResult {
        stream: shifted_stream,
        tokens: shifted_tokens,
        diagnostics: lexed.diagnostics
    }
}

imply ValkyrieParser {
    micro fail_offset(mut self, code: utf8, message: utf8, start: usize, stop: usize) -> unit {
        if self._failed {
            return
        }
        self._failed = true
        let position: TextPosition = self.position_at(start)
        self._diagnostic = new_valkyrie_diagnostic(self._path, code, message, start, stop, position.line, position.column)
    }

    micro fail_parse_diagnostic(mut self, diagnostic: ValkyrieDiagnostic) -> unit {
        if self._failed {
            return
        }
        let position: TextPosition = self.position_at(diagnostic.span.start)
        let mut updated: ValkyrieDiagnostic = diagnostic
        updated.path = self._path
        updated.line = position.line
        updated.column = position.column
        self._diagnostic = updated
        self._failed = true
    }

    # 用普通词法规则寻找与 `{` 配对的 `}`：行注释、嵌套块注释、内层引号捕获与
    # 嵌套花括号都按词法单位跳过，不直接数括号。未找到返回 -1。
    micro scan_interpolation_close(self, chars: [char], from: usize, stop: usize) -> i32 {
        let mut depth: i32 = 1
        let mut cursor: usize = from
        while cursor < stop {
            let ch: char = chars⁅cursor⁆
            if ch == '#' || ch == '⍝' {
                cursor = val_skip_line_comment(chars, cursor, stop)
                continue
            }
            if ch == '<' && (cursor + 1 as usize) < stop && chars⁅cursor + 1 as usize⁆ == '#' {
                cursor = val_skip_block_comment(chars, cursor, stop)
                continue
            }
            if ch == '"' || ch == '\u0027' {
                cursor = val_skip_quote_capture(chars, cursor, stop)
                continue
            }
            if ch == '\{' {
                depth = depth + 1
                cursor = cursor + 1
                continue
            }
            if ch == '\}' {
                depth = depth - 1
                if depth == 0 {
                    return cursor as i32
                }
                cursor = cursor + 1
                continue
            }
            cursor = cursor + 1
        }
        return -1
    }

    micro parse_interpolation_expression(mut self, expr_text: utf8, start_pos: usize, stop_pos: usize, fallback_span: ValkyrieSpan) -> i32 {
        let substring: utf8 = expr_text
        let lexed: ValkyrieLexResult = lex_valkyrie_lossless(substring)
        if lexed.diagnostics.length() > 0 {
            let diagnostic: ValkyrieDiagnostic = lexed.diagnostics⁅0⁆
            let shifted_span: ValkyrieSpan = ValkyrieSpan {
                start: diagnostic.span.start + start_pos,
                stop: diagnostic.span.stop + start_pos
            }
            let position: TextPosition = self.position_at(shifted_span.start)
            self._failed = true
            self._diagnostic = ValkyrieDiagnostic {
                owner: diagnostic.owner,
                path: self._path,
                code: diagnostic.code,
                message: diagnostic.message,
                arguments: diagnostic.arguments,
                span: shifted_span,
                line: position.line,
                column: position.column
            }
            return -1
        }
        let base_position: TextPosition = self.position_at(start_pos)
        let shifted_result: ValkyrieLexResult = val_shift_lex_result(lexed, start_pos, base_position.line, base_position.column)
        if shifted_result.stream.significant_slots.length() <= 1 as usize {
            self.fail_offset("valkyrie.parse.interpolation_empty", "interpolation expression is empty", start_pos, stop_pos)
            return -1
        }
        let saved_stream: TokenStream<ValkyrieTokenKind> = self._stream
        let saved_rich_tokens: [ValkyrieToken] = self._rich_tokens
        let saved_cursor: usize = self._cursor
        self._stream = shifted_result.stream
        self._rich_tokens = shifted_result.tokens
        self._cursor = 0
        let expr: i32 = self.parse_expression(1)
        let failed: bool = self._failed
        if !failed {
            let leftover: bool = !self.at_end()
            if leftover {
                let current_token: ValkyrieToken = self.current()
                self.fail_with_arguments(current_token, "valkyrie.parse.interpolation_leftover", [])
                self._diagnostic.message = "unexpected tokens after interpolation expression"
            }
        }
        let failed_after: bool = self._failed
        self._stream = saved_stream
        self._rich_tokens = saved_rich_tokens
        self._cursor = saved_cursor
        if failed || failed_after {
            return -1
        }
        return expr
    }

    micro push_decoded_segment(mut self, start: usize, stop: usize, segment_text: utf8, quote: char) -> i32 {
        match val_decode_cooked_text(segment_text, start) {
            case Fine(value):
                return self.push_expression(
                    StringLiteral { value: value, quote: quote, quote_prefix: "", template: true },
                    ValkyrieSpan { start: start, stop: stop })
            case Fail(diagnostic):
                self.fail_parse_diagnostic(diagnostic)
                return -1
        }
    }

    micro parse_text_expression(mut self, tok: ValkyrieToken) -> i32 {
        let raw: utf8 = valkyrie_token_text(tok)
        let base: usize = tok.span.start
        let capture_match: Option<ValQuoteCapture> = val_parse_quote_capture(raw, base)
        if capture_match.is_none() {
            self.fail_offset("valkyrie.parse.lex_string_terminator", "incomplete quoted capture", tok.span.start, tok.span.stop)
            return -1
        }
        let capture: ValQuoteCapture = capture_match.unwrap()
        if capture.quote_prefix.length() > 0 && capture.quote_prefix != "r" && capture.quote_prefix != "b" {
            self.fail_offset("valkyrie.parse.lex_unknown_prefix", "unknown quote prefix", tok.span.start, tok.span.start + capture.content_start)
            return -1
        }
        let raw_content_length: usize = capture.content_stop - capture.content_start
        # 正文一律从 token 自带的局部文本提取：整源 Utf8Text.slice 会先全量数标量，
        # 每个字面量重扫全文件是 O(N×K) 热点。诊断与 span 仍使用绝对坐标。
        let content: utf8 = raw.slice(capture.content_start, raw_content_length)
        if capture.quote_prefix == "r" {
            return self.push_expression(
                StringLiteral { value: content, quote: capture.quote, quote_prefix: "r", template: false },
                tok.span)
        }
        if capture.quote_prefix == "b" {
            match val_decode_byte_text(content, tok.span.start + capture.content_start) {
                case Fine(decoded_byte):
                    let byte_expr: i32 = self.push_expression(
                        StringLiteral { value: decoded_byte, quote: capture.quote, quote_prefix: "b", template: false },
                        tok.span)
                    return self.push_expression(Cast { value: byte_expr, ty: "u8" }, tok.span)
                case Fail(diagnostic):
                    self.fail_parse_diagnostic(diagnostic)
                    return -1
            }
        }
        let chars: [char] = val_source_chars(content)
        let content_length: usize = chars.length()
        let inner_start: usize = tok.span.start + capture.content_start
        let inner_stop: usize = tok.span.start + capture.content_stop
        let mut has_interpolation: bool = false
        let mut scan: usize = 0 as usize
        while scan < content_length {
            let ch: char = chars⁅scan⁆
            if ch == '\\' {
                scan = scan + 2 as usize
                continue
            }
            if ch == '\}' {
                self.fail_offset("valkyrie.parse.interpolation_close", "unmatched closing brace in quoted template", inner_start + scan, inner_start + scan + 1 as usize)
                return -1
            }
            if ch == '\{' {
                let close: i32 = self.scan_interpolation_close(chars, scan + 1 as usize, content_length)
                if close < 0 {
                    self.fail_offset("valkyrie.parse.interpolation_unclosed", "interpolation expression is missing a closing brace", inner_start + scan, inner_start + scan + 1 as usize)
                    return -1
                }
                has_interpolation = true
                scan = close as usize + 1 as usize
                continue
            }
            scan = scan + 1 as usize
        }
        if !has_interpolation {
            match val_decode_cooked_text(content, inner_start) {
                case Fine(value):
                    return self.push_expression(
                        StringLiteral { value: value, quote: capture.quote, quote_prefix: "", template: false },
                        tok.span)
                case Fail(diagnostic):
                    self.fail_parse_diagnostic(diagnostic)
                    return -1
            }
        }
        let mut segments: ArrayList<i32> = ArrayList::new(0)
        let mut segment_start: usize = 0 as usize
        let mut index: usize = 0 as usize
        while index < content_length {
            let ch: char = chars⁅index⁆
            if ch == '\\' {
                index = index + 2 as usize
                continue
            }
            if ch == '\{' {
                if index > segment_start {
                    let text_expr: i32 = self.push_decoded_segment(inner_start + segment_start, inner_start + index, content.slice(segment_start, index - segment_start), capture.quote)
                    if self._failed {
                        return -1
                    }
                    segments.push(text_expr)
                }
                let close: i32 = self.scan_interpolation_close(chars, index + 1 as usize, content_length)
                let expr_id: i32 = self.parse_interpolation_expression(content.slice(index + 1 as usize, close as usize - index - 1 as usize), inner_start + index + 1 as usize, inner_start + close as usize, tok.span)
                if self._failed {
                    return -1
                }
                let expr_span: ValkyrieSpan = self.expression_span(expr_id)
                let hole_expr: i32 = self.push_expression(InterpolationHole { value: expr_id }, expr_span)
                segments.push(hole_expr)
                index = close as usize + 1 as usize
                segment_start = index
                continue
            }
            index = index + 1 as usize
        }
        if segment_start < content_length {
            let tail_expr: i32 = self.push_decoded_segment(inner_start + segment_start, inner_start + content_length, content.slice(segment_start, content_length - segment_start), capture.quote)
            if self._failed {
                return -1
            }
            segments.push(tail_expr)
        }
        if segments.length() == 0 as usize {
            return self.push_expression(
                StringLiteral { value: "", quote: capture.quote, quote_prefix: "", template: true },
                tok.span)
        }
        return self.push_expression(Interpolation { segments: segments.to_array() }, tok.span)
    }
}
