namespace std.data.text.valkyrie;

using std.collection.{ArrayList};
using std.types.{Option, Some, None};
using std.data.text.{SyntaxBuilder, TokenStream};

using std.data.text.valkyrie;

# 引用字符串词法单元只保留原文；非插值字符串走统一解码。
# 插值洞从同一 TextSource 的有界词法视图切出（同一套 ValkyrieLexer 规则、
# 绝对 span），洞内直接复用正式表达式规则并产出子 CST，挂回 InterpolationExpression：
# 文本 token 被拆成 gap 叶（含外层定界与 `{`/`}`）与洞内词素叶，逐字节回放无损。

structure ValkyrieInterpolationHolePosition {
    scan: usize
    close: usize
}

structure ValkyrieInterpolationScan {
    holes: [ValkyrieInterpolationHolePosition]
    error_code: utf8
    error_message: utf8
    error_start: usize
    error_stop: usize
}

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

# 模板内容扫描：定位每个洞的 `{` 与配对 `}`（相对内容的码点下标），并报告
# 未配对的 `}` / 未闭合的洞；Parser 与 Builder 共用这一份扫描语义。
micro valkyrie_scan_interpolation(content: utf8, inner_start: usize) -> ValkyrieInterpolationScan {
    let chars: [char] = valkyrie_source_chars(content)
    let content_length: usize = chars.length()
    let mut holes: ArrayList<ValkyrieInterpolationHolePosition> = ArrayList::new(0)
    let mut scan: usize = 0 as usize
    while scan < content_length {
        let ch: char = chars⁅scan⁆
        if ch == '\\' {
            scan = scan + 2 as usize
            continue
        }
        if ch == '\}' {
            return ValkyrieInterpolationScan {
                holes: holes.to_array(),
                error_code: "valkyrie.parse.interpolation_close",
                error_message: "unmatched closing brace in quoted template",
                error_start: inner_start + scan,
                error_stop: inner_start + scan + 1
            }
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
                return ValkyrieInterpolationScan {
                    holes: holes.to_array(),
                    error_code: "valkyrie.parse.interpolation_close",
                    error_message: "unclosed interpolation hole",
                    error_start: inner_start + scan,
                    error_stop: inner_start + content_length
                }
            }
            holes.push(ValkyrieInterpolationHolePosition { scan: scan, close: close })
            scan = close + 1
            continue
        }
        scan = scan + 1 as usize
    }
    return ValkyrieInterpolationScan {
        holes: holes.to_array(),
        error_code: "",
        error_message: "",
        error_start: 0,
        error_stop: 0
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

    # 从有界词法视图解析一个插值洞：事件直接落入外层 Builder 的当前帧（InterpolationExpression），
    # 保留洞内 token 的真实字节长度与子 CST 节点，不丢弃内部结构。
    micro parse_interpolation_hole_tokens(mut self, token: ValkyrieToken, raw: utf8, capture: ValkyrieQuoteCapture, content: utf8, scan: usize, close: usize) -> bool {
        match self._snapshot {
            case None:
                self.fail_offset("valkyrie.parse.interpolation_source_missing", "string interpolation requires a source snapshot", token.span.start, token.span.stop)
                return false
            case Some(snapshot):
                let content_byte_base: usize = valkyrie_char_bytes_before(raw, capture.content_start)
                let hole_start_byte: usize = token.byte_start + content_byte_base + valkyrie_char_bytes_before(content, scan + 1)
                let hole_stop_byte: usize = token.byte_start + content_byte_base + valkyrie_char_bytes_before(content, close)
                let hole_scalar: usize = token.span.start + capture.content_start + scan + 1
                let lexed: ValkyrieLexResult = lex_valkyrie_bounded(snapshot, hole_start_byte, hole_stop_byte, hole_scalar, token.line, token.column)
                if lexed.diagnostics.length() > 0 {
                    self.fail_parse_diagnostic(lexed.diagnostics⁅0⁆)
                    return false
                }
                let saved_stream: TokenStream<ValkyrieTokenKind> = self._stream
                let saved_rich_tokens: [ValkyrieToken] = self._rich_tokens
                let saved_cursor: usize = self._cursor
                let saved_emitted_rich: i32 = self._emitted_rich
                self._stream = lexed.stream
                self._rich_tokens = lexed.tokens
                self._cursor = 0
                self._emitted_rich = -1
                if self.at_end() {
                    self._stream = saved_stream
                    self._rich_tokens = saved_rich_tokens
                    self._cursor = saved_cursor
                    self._emitted_rich = saved_emitted_rich
                    self.fail_offset("valkyrie.parse.interpolation_expression", "empty interpolation hole", token.span.start, token.span.stop)
                    return false
                }
                self.parse_expression(0)
                let failed_in_hole: bool = self._failed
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
                self._emitted_rich = saved_emitted_rich
                if has_trailing {
                    self._failed = false
                    self.fail_offset("valkyrie.parse.interpolation_expression", "unexpected token in interpolation hole", trailing_start, trailing_stop)
                    return false
                }
                if failed_in_hole {
                    return false
                }
                return true
        }
    }

    # 插值文本 token 的消费：补齐前置 trivia 叶后越过该 token（不挂整叶，
    # 由 gap 叶与洞内词素叶分段覆盖其全部字节）。
    micro consume_text_token_for_interpolation(mut self, tok: ValkyrieToken) -> unit {
        let slot: usize = self.rich_slot(self._cursor)
        let mut r: usize = if self._emitted_rich < 0 { 0 as usize } else { self._emitted_rich as usize + 1 }
        while r < slot {
            let intervening: ValkyrieToken = self._rich_tokens⁅r⁆
            self._builder.token_leaf(intervening.kind, intervening.byte_stop - intervening.byte_start)
            r = r + 1
        }
        self._cursor = self._cursor + 1
        self._emitted_rich = slot as i32
    }

    micro parse_text_expression(mut self, tok: ValkyrieToken) -> unit {
        let raw: utf8 = valkyrie_token_text(tok)
        let base: usize = tok.span.start
        let capture_match: Option<ValkyrieQuoteCapture> = valkyrie_parse_quote_capture(raw, base)
        if capture_match.is_none() {
            self.fail_offset("valkyrie.parse.lex_string_terminator", "incomplete quoted capture", tok.span.start, tok.span.stop)
            return
        }
        let capture: ValkyrieQuoteCapture = capture_match.unwrap()
        if capture.quote_prefix.length() > 0 && capture.quote_prefix != "r" && capture.quote_prefix != "b" {
            self.fail_offset("valkyrie.parse.lex_unknown_prefix", "unknown quote prefix", tok.span.start, tok.span.start + capture.content_start)
            return
        }
        let raw_content_length: usize = capture.content_stop - capture.content_start
        let content: utf8 = raw.slice(capture.content_start, raw_content_length)
        if capture.quote_prefix == "r" {
            self._builder.begin_node(StringLiteral)
            self.advance()
            self._builder.finish_node()
            return
        }
        if capture.quote_prefix == "b" {
            self._builder.begin_node(ByteLiteral)
            self.advance()
            self._builder.finish_node()
            return
        }
        let inner_start: usize = tok.span.start + capture.content_start
        let scanned: ValkyrieInterpolationScan = valkyrie_scan_interpolation(content, inner_start)
        if scanned.error_code.length() > 0 {
            self.fail_offset(scanned.error_code, scanned.error_message, scanned.error_start, scanned.error_stop)
            return
        }
        if scanned.holes.length() == 0 {
            self._builder.begin_node(StringLiteral)
            self.advance()
            self._builder.finish_node()
            return
        }
        self._builder.begin_node(InterpolationExpression)
        self.consume_text_token_for_interpolation(tok)
        let content_byte_base: usize = tok.byte_start + valkyrie_char_bytes_before(raw, capture.content_start)
        let mut emitted_byte: usize = tok.byte_start
        let mut hole_index: usize = 0
        while hole_index < scanned.holes.length() {
            let hole: ValkyrieInterpolationHolePosition = scanned.holes⁅hole_index⁆
            let hole_start_byte: usize = content_byte_base + valkyrie_char_bytes_before(content, hole.scan + 1)
            let hole_stop_byte: usize = content_byte_base + valkyrie_char_bytes_before(content, hole.close)
            if hole_start_byte > emitted_byte {
                self._builder.token_leaf(tok.kind, hole_start_byte - emitted_byte)
            }
            if !self.parse_interpolation_hole_tokens(tok, raw, capture, content, hole.scan, hole.close) {
                return
            }
            emitted_byte = hole_stop_byte
            hole_index = hole_index + 1
        }
        if tok.byte_stop > emitted_byte {
            self._builder.token_leaf(tok.kind, tok.byte_stop - emitted_byte)
        }
        self._builder.finish_node()
    }
}