namespace std.data.text.valkyrie;

using std.collection.{ArrayList};
using std.types.{Option, Some, None};
using std.data.text.{SyntaxBuilder, TokenStream};

using std.data.text.valkyrie;

# 引用字符串词法单元只保留原文；非插值字符串走统一解码。
# 插值洞从同一 TextSource 的有界词法视图切出（同一套 ValkyrieLexer 规则、
# 绝对 span），洞内直接复用正式表达式规则，不保留第二套简化文法。

micro valkyrie_char_bytes_before(text: utf8, char_index: usize) -> usize {
    let mut byte_index: usize = 0
    let mut char_cursor: usize = 0
    while char_cursor < char_index && byte_index < text.byte_length() {
        let byte: u8 = text.byte_at(byte_index)
        if byte < 0x80 { byte_index = byte_index + 1 }
        else if (byte & 0xE0) == 0xC0 { byte_index = byte_index + 2 }
        else if (byte & 0xF0) == 0xE0 { byte_index = byte_index + 3 }
        else { byte_index = byte_index + 4 }
        char_cursor = char_cursor + 1
    }
    return byte_index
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

    micro parse_interpolation_hole_tokens(mut self, token: ValkyrieToken, raw: utf8, capture: ValkyrieQuoteCapture, content: utf8, scan: usize, close: usize) -> i32 {
        match self._snapshot {
            case None:
                self.fail_offset("valkyrie.parse.interpolation_source_missing", "string interpolation requires a source snapshot", token.span.start, token.span.stop)
                return -1
            case Some(snapshot):
                let content_byte_base: usize = valkyrie_char_bytes_before(raw, capture.content_start)
                let hole_start_byte: usize = token.byte_start + content_byte_base + valkyrie_char_bytes_before(content, scan + 1)
                let hole_stop_byte: usize = token.byte_start + content_byte_base + valkyrie_char_bytes_before(content, close)
                let hole_scalar: usize = token.span.start + capture.content_start + scan + 1
                let lexed: ValkyrieLexResult = lex_valkyrie_bounded(snapshot, hole_start_byte, hole_stop_byte, hole_scalar, token.line, token.column)
                if lexed.diagnostics.length() > 0 {
                    self.fail_parse_diagnostic(lexed.diagnostics⁅0⁆)
                    return -1
                }
                let saved_stream: TokenStream<ValkyrieTokenKind> = self._stream
                let saved_rich_tokens: [ValkyrieToken] = self._rich_tokens
                let saved_cursor: usize = self._cursor
                let saved_builder: SyntaxBuilder<ValkyrieTokenKind, ValkyrieSyntaxKind> = self._builder
                let saved_emitted_rich: i32 = self._emitted_rich
                self._stream = lexed.stream
                self._rich_tokens = lexed.tokens
                self._cursor = 0
                self._builder = SyntaxBuilder::new()
                self._emitted_rich = -1
                if self.at_end() {
                    self._stream = saved_stream
                    self._rich_tokens = saved_rich_tokens
                    self._cursor = saved_cursor
                    self._builder = saved_builder
                    self._emitted_rich = saved_emitted_rich
                    self.fail_offset("valkyrie.parse.interpolation_expression", "empty interpolation hole", token.span.start, token.span.stop)
                    return -1
                }
                let parsed_expr: i32 = self.parse_expression(0)
                let failed_in_hole: bool = self._failed || parsed_expr < 0
                let mut trailing_start: usize = 0
                let mut trailing_stop: usize = 0
                let mut has_trailing: bool = false
                if !failed_in_hole && !self.at_end() {
                    let extra: ValkyrieToken = self.current()
                    trailing_start = extra.span.start
                    trailing_stop = extra.span.stop
                    has_trailing = true
                }
                self._stream = saved_stream
                self._rich_tokens = saved_rich_tokens
                self._cursor = saved_cursor
                self._builder = saved_builder
                self._emitted_rich = saved_emitted_rich
                if has_trailing {
                    self._failed = false
                    self.fail_offset("valkyrie.parse.interpolation_expression", "unexpected token in interpolation hole", trailing_start, trailing_stop)
                    return -1
                }
                if failed_in_hole {
                    return -1
                }
                return parsed_expr
        }
    }

    micro parse_text_expression(mut self, tok: ValkyrieToken) -> i32 {
        let raw: utf8 = valkyrie_token_text(tok)
        let base: usize = tok.span.start
        let capture_match: Option<ValkyrieQuoteCapture> = valkyrie_parse_quote_capture(raw, base)
        if capture_match.is_none() {
            self.fail_offset("valkyrie.parse.lex_string_terminator", "incomplete quoted capture", tok.span.start, tok.span.stop)
            return -1
        }
        let capture: ValkyrieQuoteCapture = capture_match.unwrap()
        if capture.quote_prefix.length() > 0 && capture.quote_prefix != "r" && capture.quote_prefix != "b" {
            self.fail_offset("valkyrie.parse.lex_unknown_prefix", "unknown quote prefix", tok.span.start, tok.span.start + capture.content_start)
            return -1
        }
        let raw_content_length: usize = capture.content_stop - capture.content_start
        let content: utf8 = raw.slice(capture.content_start, raw_content_length)
        if capture.quote_prefix == "r" {
            return self.push_expression(
                StringLiteral { value: content, quote: capture.quote, quote_prefix: "r", template: false },
                tok.span)
        }
        if capture.quote_prefix == "b" {
            match valkyrie_decode_byte_text(content, tok.span.start + capture.content_start) {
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
        let chars: [char] = valkyrie_source_chars(content)
        let content_length: usize = chars.length()
        let inner_start: usize = tok.span.start + capture.content_start
        let mut segments: ArrayList<i32> = ArrayList::new(0)
        let mut has_hole: bool = false
        let mut segment_start: usize = 0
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
                let mut depth: i32 = 1
                let mut close: usize = scan + 1
                while close < content_length && depth > 0 {
                    let inner_ch: char = chars⁅close⁆
                    if (inner_ch == '<' && close + 1 < content_length && chars⁅close + 1⁆ == '#') {
                        close = valkyrie_skip_block_comment(chars, close, content_length)
                        continue
                    }
                    if inner_ch == '#' || inner_ch == '⍝' {
                        close = valkyrie_skip_line_comment(chars, close, content_length)
                        continue
                    }
                    if inner_ch == '"' || inner_ch == '\u0027' {
                        close = valkyrie_skip_quote_capture(chars, close, content_length)
                        continue
                    }
                    if inner_ch == '\{' {
                        depth = depth + 1
                    } else if inner_ch == '\}' {
                        depth = depth - 1
                        if depth == 0 {
                            break
                        }
                    }
                    close = close + 1
                }
                if depth != 0 || close >= content_length {
                    self.fail_offset("valkyrie.parse.interpolation_close", "unclosed interpolation hole", inner_start + scan, inner_start + content_length)
                    return -1
                }
                let segment_bytes_start: usize = valkyrie_char_bytes_before(content, segment_start)
                let segment_bytes_stop: usize = valkyrie_char_bytes_before(content, scan)
                if segment_bytes_stop > segment_bytes_start {
                    let raw_segment: utf8 = content.byte_slice(segment_bytes_start, segment_bytes_stop - segment_bytes_start)
                    match valkyrie_decode_cooked_text(raw_segment, inner_start + segment_start) {
                        case Fine(decoded_segment):
                            let segment_id: i32 = self.push_expression(
                                StringLiteral { value: decoded_segment, quote: capture.quote, quote_prefix: "", template: true },
                                ValkyrieSpan { start: inner_start + segment_start, stop: inner_start + scan })
                            segments.push(segment_id)
                        case Fail(diagnostic):
                            self.fail_parse_diagnostic(diagnostic)
                            return -1
                    }
                }
                let hole_expr: i32 = self.parse_interpolation_hole_tokens(tok, raw, capture, content, scan, close)
                if self._failed || hole_expr < 0 {
                    return -1
                }
                let hole_id: i32 = self.push_expression(
                    InterpolationHole { value: hole_expr },
                    ValkyrieSpan { start: inner_start + scan + 1, stop: inner_start + close })
                segments.push(hole_id)
                has_hole = true
                scan = close + 1
                segment_start = scan
                continue
            }
            scan = scan + 1 as usize
        }
        if !has_hole {
            match valkyrie_decode_cooked_text(content, inner_start) {
                case Fine(value):
                    return self.push_expression(
                        StringLiteral { value: value, quote: capture.quote, quote_prefix: "", template: false },
                        tok.span)
                case Fail(diagnostic):
                    self.fail_parse_diagnostic(diagnostic)
                    return -1
            }
        }
        let tail_bytes_start: usize = valkyrie_char_bytes_before(content, segment_start)
        let tail_bytes_stop: usize = content.byte_length()
        if tail_bytes_stop > tail_bytes_start {
            let raw_tail: utf8 = content.byte_slice(tail_bytes_start, tail_bytes_stop - tail_bytes_start)
            match valkyrie_decode_cooked_text(raw_tail, inner_start + segment_start) {
                case Fine(decoded_tail):
                    let tail_id: i32 = self.push_expression(
                        StringLiteral { value: decoded_tail, quote: capture.quote, quote_prefix: "", template: true },
                        ValkyrieSpan { start: inner_start + segment_start, stop: inner_start + content_length })
                    segments.push(tail_id)
                case Fail(diagnostic):
                    self.fail_parse_diagnostic(diagnostic)
                    return -1
            }
        }
        return self.push_expression(
            Interpolation { segments: segments.to_array() },
            tok.span)
    }
}