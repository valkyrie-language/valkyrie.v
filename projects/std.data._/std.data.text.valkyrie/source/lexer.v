namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.data.text;
using std.diagnostic::{Span, new_span};
using std.types::{Option, Some};
using std.text::{Utf8ByteIndicator, Utf8Builder};

# Valkyrie 词法合同（公共层 `std.data.text` 之上）：
# - 扫描状态全部经公共 `LexScanner`，本包只定义 Valkyrie 规则谓词。
# - 扫描产出完整覆盖源文本的无损单元列表：有效 token、trivia、EOF 与非法单元
#   各占一段，非法单元登记诊断后继续扫描，不在首错处终止。
# - token 不复制词素：只保存源引用、码点 span 与字节区间，按需从源切回。
# - 反引号同时保留原文（span/字节范围含反引号）与去定界名（文本字节范围）。
# - 引号捕获只保留原始文本（含前缀与定界引号），不解码转义。

micro is_val_whitespace(ch: char) -> bool {
    return ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n'
}

micro is_val_digit(ch: char) -> bool {
    return ch >= '0' && ch <= '9'
}

micro is_val_identifier_start(ch: char) -> bool {
    return (ch >= 'a' && ch <= 'z')
        || (ch >= 'A' && ch <= 'Z')
        || ch == '_'
}

micro is_val_identifier_continue(ch: char) -> bool {
    return is_val_identifier_start(ch) || is_val_digit(ch)
}

micro val_source_chars(source: utf8) -> [char] {
    let mut iter: Utf8ByteIndicator = byte_indicates(source)
    let mut chars: ArrayList<char> = ArrayList::new(0)
    let mut running: bool = true
    while running {
        match iter.next() {
            case Some(item):
                chars.push(item.1)
            case None:
                running = false
        }
    }
    return chars.to_array()
}

micro val_chars_text(chars: [char], start: usize, stop: usize) -> utf8 {
    let mut builder: Utf8Builder = Utf8Builder::new(stop - start)
    let mut index: usize = start
    while index < stop && index < chars.length() {
        builder.append(chars⁅index⁆)
        index = index + 1
    }
    return builder.build()
}

micro val_lex_error(code: utf8, start: usize, stop: usize, line: usize, column: usize) -> ValkyrieDiagnostic {
    return new_valkyrie_diagnostic_with_arguments("", code, [], start, stop, line, column)
}

structure ValRawToken {
    kind: ValkyrieTokenKind
    byte_start: usize
    byte_stop: usize
    text_byte_start: usize
    text_byte_stop: usize
    operator_name: bool
    backtick: bool
    examined_stop: usize
    observed_eof: bool
}

structure ValRawDiagnostic {
    code: utf8
    message: utf8
    byte_start: usize
    byte_stop: usize
}

# 无损词法结果：`tokens` 覆盖 [0, source.byte_length()) 且以 EOF 收尾；
# `stream` 是公共 `TokenStream` 的双通道划分（有效 + trivia）；
# `diagnostics` 收集全部非法单元诊断（每条对应一个 Invalid token）。
structure ValkyrieLexResult {
    stream: TokenStream<ValkyrieTokenKind>
    tokens: [ValkyrieToken]
    diagnostics: [ValkyrieDiagnostic]
}

micro val_token_data_is_trivia(token: DataToken<ValkyrieTokenKind>) -> bool {
    match token.kind {
        case Whitespace: return true
        case LineComment: return true
        case BlockComment: return true
        case TemplateFragment: return true
        else: return false
    }
}

micro valkyrie_build_token_stream(rich_tokens: [ValkyrieToken]) -> TokenStream<ValkyrieTokenKind> {
    let mut data_tokens: ArrayList<DataToken<ValkyrieTokenKind>> = ArrayList::new(rich_tokens.length())
    let mut index: usize = 0
    while index < rich_tokens.length() {
        let token: ValkyrieToken = rich_tokens⁅index⁆
        data_tokens.push(new_data_token(token.kind, token.span.start, token.span.stop))
        index = index + 1
    }
    return token_stream(data_tokens.to_array(), val_token_data_is_trivia)
}

micro valkyrie_stream_significant_tokens(lexed: ValkyrieLexResult) -> [ValkyrieToken] {
    let mut tokens: ArrayList<ValkyrieToken> = ArrayList::new(lexed.stream.significant_slots.length())
    let mut index: usize = 0
    while index < lexed.stream.significant_slots.length() {
        let slot: usize = lexed.stream.significant_slots⁅index⁆
        if slot < lexed.tokens.length() {
            tokens.push(lexed.tokens⁅slot⁆)
        }
        index = index + 1
    }
    return tokens.to_array()
}

micro valkyrie_stream_trivia_tokens(lexed: ValkyrieLexResult) -> [ValkyrieToken] {
    let mut tokens: ArrayList<ValkyrieToken> = ArrayList::new(lexed.stream.trivia_slots.length())
    let mut index: usize = 0
    while index < lexed.stream.trivia_slots.length() {
        let slot: usize = lexed.stream.trivia_slots⁅index⁆
        if slot < lexed.tokens.length() {
            tokens.push(lexed.tokens⁅slot⁆)
        }
        index = index + 1
    }
    return tokens.to_array()
}

micro valkyrie_stream_is_partitioned(lexed: ValkyrieLexResult) -> bool {
    if lexed.stream.tokens.length() != lexed.tokens.length() {
        return false
    }
    if !token_stream_is_partitioned::<ValkyrieTokenKind>(lexed.stream) {
        return false
    }
    let mut index: usize = 0
    while index < lexed.tokens.length() {
        let rich: ValkyrieToken = lexed.tokens⁅index⁆
        let data: DataToken<ValkyrieTokenKind> = lexed.stream.tokens⁅index⁆
        if !val_token_kind_same(rich.kind, data.kind) || rich.span.start != data.span.start || rich.span.stop != data.span.end {
            return false
        }
        index = index + 1
    }
    return true
}

micro val_bytes_equal(source: utf8, start: usize, stop: usize, expected: utf8) -> bool {
    if stop < start || stop - start != expected.byte_length() {
        return false
    }
    let mut offset: usize = 0
    while start + offset < stop {
        if source.byte_at(start + offset) != expected.byte_at(offset) {
            return false
        }
        offset = offset + 1
    }
    return true
}

structure ValLexRunner {
    source: utf8
    scanner: LexScanner<usize>
    raw: ArrayList<ValRawToken>
    diagnostics: ArrayList<ValRawDiagnostic>
    cache: Option<TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode>>
    observed_byte: usize
    observed_scalar: usize
    observed_line: usize
    observed_column: usize
}

imply ValLexRunner {
    micro at_end(self) -> bool {
        return self.scanner.at_end()
    }

    micro current(self) -> char {
        let peeked: Option<char> = self.scanner.peek()
        if peeked.is_some() {
            return peeked.unwrap()
        }
        return '\u0000'
    }

    micro ahead_is(mut self, distance: usize, value: char) -> bool {
        let peeked: Option<char> = self.scanner.lookahead(distance)
        if peeked.is_some() {
            return peeked.unwrap() == value
        }
        return false
    }

    micro take(mut self, count: usize) -> unit {
        let mut index: usize = 0
        while index < count {
            self.scanner.advance()
            index = index + 1
        }
    }

    micro examined_stop_after(self, stop: usize) -> usize {
        let total: usize = self.source.byte_length()
        let candidate: usize = stop + 4
        if candidate > total {
            return total
        }
        return candidate
    }

    micro push_raw(mut self, kind: ValkyrieTokenKind, start: usize, stop: usize) -> unit {
        self.raw.push(ValRawToken {
            kind: kind,
            byte_start: start,
            byte_stop: stop,
            text_byte_start: start,
            text_byte_stop: stop,
            operator_name: false,
            backtick: false,
            examined_stop: self.examined_stop_after(stop),
            observed_eof: stop >= self.source.byte_length()
        })
    }

    micro push_backtick(mut self, start: usize, stop: usize, content_start: usize, content_stop: usize, operator_name: bool) -> unit {
        self.raw.push(ValRawToken {
            kind: Identifier,
            byte_start: start,
            byte_stop: stop,
            text_byte_start: content_start,
            text_byte_stop: content_stop,
            operator_name: operator_name,
            backtick: true,
            examined_stop: self.examined_stop_after(stop),
            observed_eof: stop >= self.source.byte_length()
        })
    }

    micro add_diagnostic(mut self, code: utf8, message: utf8, start: usize, stop: usize) -> unit {
        self.diagnostics.push(ValRawDiagnostic {
            code: code,
            message: message,
            byte_start: start,
            byte_stop: stop
        })
    }

    micro finish_symbol(mut self, start: usize, count: usize) -> unit {
        self.take(count)
        self.push_raw(Symbol, start, self.scanner.position())
    }

    micro scan_quote(mut self, start_byte: usize) -> unit {
        let quote: char = self.current()
        let mut run: usize = 0
        while !self.at_end() && self.current() == quote {
            self.scanner.advance()
            run = run + 1
        }
        if run == 2 as usize {
            self.push_raw(Text, start_byte, self.scanner.position())
            return
        }
        let mut consecutive: usize = 0
        while !self.at_end() {
            let c: char = self.current()
            self.scanner.advance()
            if c == quote {
                consecutive = consecutive + 1
                if consecutive == run {
                    self.push_raw(Text, start_byte, self.scanner.position())
                    return
                }
            }
            else {
                consecutive = 0
            }
        }
        let stop_byte: usize = self.scanner.position()
        self.push_raw(Invalid, start_byte, stop_byte)
        if quote == '\u0027' {
            self.add_diagnostic("valkyrie.parse.lex_character_terminator", "unterminated character capture", start_byte, stop_byte)
        }
        else {
            self.add_diagnostic("valkyrie.parse.lex_string_terminator", "unterminated string capture", start_byte, stop_byte)
        }
    }

    micro scan_backtick(mut self, start_byte: usize) -> unit {
        self.scanner.advance()
        let content_start: usize = self.scanner.position()
        let mut ordinary_name: bool = true
        let mut first_char: bool = true
        while !self.at_end() && self.current() != '`' {
            let c: char = self.current()
            if first_char {
                if !is_val_identifier_start(c) {
                    ordinary_name = false
                }
                first_char = false
            }
            else if !is_val_identifier_continue(c) {
                ordinary_name = false
            }
            self.scanner.advance()
        }
        if self.at_end() {
            let stop_byte: usize = self.scanner.position()
            self.push_raw(Invalid, start_byte, stop_byte)
            self.add_diagnostic("valkyrie.parse.lex_backtick", "unterminated backtick name", start_byte, stop_byte)
            return
        }
        let content_stop: usize = self.scanner.position()
        self.scanner.advance()
        let stop_byte: usize = self.scanner.position()
        self.push_backtick(start_byte, stop_byte, content_start, content_stop, first_char || !ordinary_name)
    }

    micro scan_number(mut self, start_byte: usize) -> unit {
        let first: char = self.current()
        let mut is_float: bool = false
        if first == '0' {
            let marker: Option<char> = self.scanner.lookahead(1)
            if marker.is_some() {
                let m: char = marker.unwrap()
                if m == 'x' || m == 'X' || m == 'b' || m == 'B' || m == 'o' || m == 'O' {
                    self.take(2)
                    while !self.at_end() && is_val_identifier_continue(self.current()) {
                        self.scanner.advance()
                    }
                    self.push_raw(Integer, start_byte, self.scanner.position())
                    return
                }
            }
        }
        while !self.at_end() && (is_val_digit(self.current()) || self.current() == '_') {
            self.scanner.advance()
        }
        if !self.at_end() && self.current() == '.' {
            let after: Option<char> = self.scanner.lookahead(1)
            if after.is_some() && is_val_digit(after.unwrap()) {
                is_float = true
                self.scanner.advance()
                while !self.at_end() && (is_val_digit(self.current()) || self.current() == '_') {
                    self.scanner.advance()
                }
            }
        }
        if !self.at_end() && (self.current() == 'e' || self.current() == 'E') {
            let after: Option<char> = self.scanner.lookahead(1)
            if after.is_some() {
                let e_next: char = after.unwrap()
                if is_val_digit(e_next) || e_next == '+' || e_next == '-' {
                    is_float = true
                    self.scanner.advance()
                    if !self.at_end() && (self.current() == '+' || self.current() == '-') {
                        self.scanner.advance()
                    }
                    while !self.at_end() && (is_val_digit(self.current()) || self.current() == '_') {
                        self.scanner.advance()
                    }
                }
            }
        }
        if !self.at_end() && self.current() == 'f' {
            let after: Option<char> = self.scanner.lookahead(1)
            if after.is_some() && is_val_digit(after.unwrap()) {
                is_float = true
            }
        }
        while !self.at_end() && is_val_identifier_continue(self.current()) {
            self.scanner.advance()
        }
        let stop_byte: usize = self.scanner.position()
        if is_float {
            self.push_raw(Float, start_byte, stop_byte)
        }
        else {
            self.push_raw(Integer, start_byte, stop_byte)
        }
    }

    micro scan_fragment(mut self) -> unit {
        let start_byte: usize = self.scanner.position()
        let ch: char = self.current()
        let ch_code: u32 = ch as u32

        if is_val_whitespace(ch) {
            let scanned: Option<Span> = self.scanner.scan_space(is_val_whitespace)
            if scanned.is_some() {
                self.push_raw(Whitespace, start_byte, self.scanner.position())
                return
            }
        }
        if ch_code == 0xFEFF {
            self.scanner.advance()
            self.push_raw(Whitespace, start_byte, self.scanner.position())
            return
        }

        # 行注释：# 与 ⍝ 到行尾（不吞换行）
        if ch == '#' || ch == '⍝' {
            if ch == '#' {
                let scanned: Option<Span> = self.scanner.scan_line_comment("#")
                if scanned.is_some() {
                    self.push_raw(LineComment, start_byte, self.scanner.position())
                    return
                }
            }
            else {
                let scanned: Option<Span> = self.scanner.scan_line_comment("⍝")
                if scanned.is_some() {
                    self.push_raw(LineComment, start_byte, self.scanner.position())
                    return
                }
            }
            self.scanner.advance()
            while !self.at_end() && self.current() != '\n' {
                self.scanner.advance()
            }
            self.push_raw(LineComment, start_byte, self.scanner.position())
            return
        }

        # 块注释 <# ... #>，支持嵌套
        if ch == '<' && self.ahead_is(1, '#') {
            let scanned: Option<Span> = self.scanner.scan_delimited("<#", "#>")
            if scanned.is_some() {
                self.push_raw(BlockComment, start_byte, self.scanner.position())
                return
            }
            while !self.at_end() {
                self.scanner.advance()
            }
            let stop_byte: usize = self.scanner.position()
            self.push_raw(Invalid, start_byte, stop_byte)
            self.add_diagnostic("valkyrie.parse.lex_block_comment", "unterminated block comment", start_byte, stop_byte)
            return
        }

        # 模板片段 <% ... %> 作为 trivia 保留
        if ch == '<' && self.ahead_is(1, '%') {
            let scanned: Option<Span> = self.scanner.scan_delimited("<%", "%>")
            if scanned.is_some() {
                self.push_raw(TemplateFragment, start_byte, self.scanner.position())
                return
            }
            while !self.at_end() {
                self.scanner.advance()
            }
            let stop_byte: usize = self.scanner.position()
            self.push_raw(Invalid, start_byte, stop_byte)
            self.add_diagnostic("valkyrie.parse.lex_template_terminator", "unterminated template fragment", start_byte, stop_byte)
            return
        }

        if ch == '"' || ch == '\u0027' {
            self.scan_quote(start_byte)
            return
        }

        if is_val_digit(ch) {
            self.scan_number(start_byte)
            return
        }

        if ch == '`' {
            self.scan_backtick(start_byte)
            return
        }

        if is_val_identifier_start(ch) {
            let scanned: Option<Span> = self.scanner.scan_identifier(is_val_identifier_start, is_val_identifier_continue)
            if scanned.is_some() {
                let word_stop: usize = self.scanner.position()
                let next: Option<char> = self.scanner.peek()
                if next.is_some() && (next.unwrap() == '"' || next.unwrap() == '\u0027') {
                    self.scan_quote(start_byte)
                    return
                }
                if val_bytes_equal(self.source, start_byte, word_stop, "raise") {
                    self.push_raw(RAISE_KEYWORD, start_byte, word_stop)
                }
                else {
                    self.push_raw(Identifier, start_byte, word_stop)
                }
                return
            }
        }

        # 多字符与单字符符号
        if ch == '-' {
            if self.ahead_is(1, '>') { self.finish_symbol(start_byte, 2) }
            else if self.ahead_is(1, '=') { self.finish_symbol(start_byte, 2) }
            else { self.finish_symbol(start_byte, 1) }
            return
        }
        if ch == '=' {
            if self.ahead_is(1, '=') {
                if self.ahead_is(2, '=') { self.finish_symbol(start_byte, 3) }
                else { self.finish_symbol(start_byte, 2) }
            }
            else if self.ahead_is(1, '!') && self.ahead_is(2, '=') { self.finish_symbol(start_byte, 3) }
            else if self.ahead_is(1, '>') { self.finish_symbol(start_byte, 2) }
            else { self.finish_symbol(start_byte, 1) }
            return
        }
        if ch == '!' {
            if self.ahead_is(1, '=') {
                if self.ahead_is(2, '=') { self.finish_symbol(start_byte, 3) }
                else { self.finish_symbol(start_byte, 2) }
            }
            else { self.finish_symbol(start_byte, 1) }
            return
        }
        if ch == '<' {
            if self.ahead_is(1, '=') && self.ahead_is(2, '>') { self.finish_symbol(start_byte, 3) }
            else if self.ahead_is(1, '=') { self.finish_symbol(start_byte, 2) }
            else { self.finish_symbol(start_byte, 1) }
            return
        }
        if ch == '>' {
            if self.ahead_is(1, '=') { self.finish_symbol(start_byte, 2) }
            else { self.finish_symbol(start_byte, 1) }
            return
        }
        if ch == '&' {
            if self.ahead_is(1, '&') { self.finish_symbol(start_byte, 2) }
            else { self.finish_symbol(start_byte, 1) }
            return
        }
        if ch == '|' {
            if self.ahead_is(1, '|') { self.finish_symbol(start_byte, 2) }
            else { self.finish_symbol(start_byte, 1) }
            return
        }
        if ch == '+' {
            if self.ahead_is(1, '+') { self.finish_symbol(start_byte, 2) }
            else if self.ahead_is(1, '=') { self.finish_symbol(start_byte, 2) }
            else { self.finish_symbol(start_byte, 1) }
            return
        }
        if ch == '*' {
            if self.ahead_is(1, '=') { self.finish_symbol(start_byte, 2) }
            else { self.finish_symbol(start_byte, 1) }
            return
        }
        if ch == '/' {
            if self.ahead_is(1, '=') { self.finish_symbol(start_byte, 2) }
            else { self.finish_symbol(start_byte, 1) }
            return
        }
        if ch == '%' {
            if self.ahead_is(1, '=') { self.finish_symbol(start_byte, 2) }
            else { self.finish_symbol(start_byte, 1) }
            return
        }
        if ch == '.' {
            if self.ahead_is(1, '.') {
                if self.ahead_is(2, '=') { self.finish_symbol(start_byte, 3) }
                else { self.finish_symbol(start_byte, 2) }
            }
            else { self.finish_symbol(start_byte, 1) }
            return
        }
        if ch == ':' {
            if self.ahead_is(1, ':') { self.finish_symbol(start_byte, 2) }
            else { self.finish_symbol(start_byte, 1) }
            return
        }
        if ch == '⸬' || ch == '×' || ch == '∧' || ch == '∨' {
            self.finish_symbol(start_byte, 1)
            return
        }
        if ch == '(' || ch == ')' || ch == '\{' || ch == '\}' || ch == '[' || ch == ']'
            || ch == ',' || ch == ';' || ch == '?' || ch == '@' || ch == '~' || ch == '^'
            || ch == '⁅' || ch == '⁆' || ch == '⟨' || ch == '⟩' || ch == '※'
            || ch == '◇' || ch == '◆' || ch == '′' || ch == '§' {
            self.finish_symbol(start_byte, 1)
            return
        }

        # 非法单元：产出 Invalid token，登记诊断，然后恢复扫描。
        self.scanner.advance()
        let stop_byte: usize = self.scanner.position()
        if stop_byte == start_byte {
            self.scanner.advance()
        }
        let final_stop: usize = self.scanner.position()
        self.push_raw(Invalid, start_byte, final_stop)
        self.add_diagnostic("valkyrie.parse.lex_unknown", "unknown lexical unit", start_byte, final_stop)
    }

    micro advance_observed_to(mut self, target: usize) -> TextPosition {
        while self.observed_byte < target && self.observed_byte < self.source.byte_length() {
            let ch: char = self.source.character_at_byte(self.observed_byte)
            let width: usize = self.source.char_width_at(self.observed_byte)
            if width == 0 {
                break
            }
            self.observed_byte = self.observed_byte + width
            self.observed_scalar = self.observed_scalar + 1
            if ch == '\n' {
                self.observed_line = self.observed_line + 1
                self.observed_column = 1
            }
            else {
                self.observed_column = self.observed_column + 1
            }
        }
        return TextPosition { line: self.observed_line, column: self.observed_column }
    }

    micro fragment_matches(self, fragment: LexerCacheFragment<ValkyrieToken, ValkyrieLexerCheckpoint>) -> bool {
        let previous: ValkyrieLexerCheckpoint = fragment.entry_state
        if previous.byte_offset != self.scanner.position() {
            return false
        }
        if fragment.tokens.length() == 0 {
            return false
        }
        let examined_end: usize = fragment.examined.end
        if examined_end > self.source.byte_length() || examined_end > previous.source.byte_length() {
            return false
        }
        if fragment.observed_end_of_input && examined_end != self.source.byte_length() {
            return false
        }
        let mut offset: usize = previous.byte_offset
        while offset < examined_end {
            if previous.source.byte_at(offset) != self.source.byte_at(offset) {
                return false
            }
            offset = offset + 1
        }
        return true
    }

    micro scan_all(mut self) -> unit {
        while !self.at_end() {
            let start_byte: usize = self.scanner.position()
            let mut reused: bool = false
            if self.cache.is_some() {
                let active: TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode> = self.cache.unwrap()
                let candidate: Option<LexerCacheFragment<ValkyrieToken, ValkyrieLexerCheckpoint>> = active.lookup_lexer_fragment(start_byte)
                if candidate.is_some() && self.fragment_matches(candidate.unwrap()) {
                    let fragment: LexerCacheFragment<ValkyrieToken, ValkyrieLexerCheckpoint> = candidate.unwrap()
                    if fragment.tokens.length() > 0 {
                        let mut token_index: usize = 0
                        while token_index < fragment.tokens.length() {
                            let cached: ValkyrieToken = fragment.tokens⁅token_index⁆
                            self.raw.push(ValRawToken {
                                kind: cached.kind,
                                byte_start: cached.byte_start,
                                byte_stop: cached.byte_stop,
                                text_byte_start: cached.text_byte_start,
                                text_byte_stop: cached.text_byte_stop,
                                operator_name: cached.operator_name,
                                backtick: cached.backtick,
                                examined_stop: cached.byte_stop,
                                observed_eof: false
                            })
                            token_index = token_index + 1
                        }
                        self.scanner.restore(fragment.exit_state.scanner)
                        self.advance_observed_to(self.scanner.position())
                        reused = true
                    }
                }
            }
            if reused {
                continue
            }
            let start_pos: TextPosition = self.advance_observed_to(start_byte)
            let start_scalar: usize = self.observed_scalar
            let entry_scanner: LexScannerCheckpoint<usize> = self.scanner.checkpoint()
            let diagnostics_before: usize = self.diagnostics.length()
            let raw_before: usize = self.raw.length()
            self.scan_fragment()
            let exit_byte: usize = self.scanner.position()
            let exit_scanner: LexScannerCheckpoint<usize> = self.scanner.checkpoint()
            let exit_pos: TextPosition = self.advance_observed_to(exit_byte)
            let exit_scalar: usize = self.observed_scalar
            if self.cache.is_some() && self.diagnostics.length() == diagnostics_before && self.raw.length() == raw_before + 1 {
                let mut active: TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode> = self.cache.unwrap()
                let raw: ValRawToken = self.raw⁅raw_before⁆
                let cached_token: ValkyrieToken = ValkyrieToken {
                    kind: raw.kind,
                    source: self.source,
                    span: ValkyrieSpan { start: start_scalar, stop: exit_scalar },
                    byte_start: raw.byte_start,
                    byte_stop: raw.byte_stop,
                    text_byte_start: raw.text_byte_start,
                    text_byte_stop: raw.text_byte_stop,
                    line: start_pos.line,
                    column: start_pos.column,
                    operator_name: raw.operator_name,
                    backtick: raw.backtick
                }
                let entry: ValkyrieLexerCheckpoint = ValkyrieLexerCheckpoint {
                    source: self.source,
                    byte_offset: start_byte,
                    position: start_scalar,
                    line: start_pos.line,
                    column: start_pos.column,
                    scanner: entry_scanner
                }
                let exit: ValkyrieLexerCheckpoint = ValkyrieLexerCheckpoint {
                    source: self.source,
                    byte_offset: exit_byte,
                    position: exit_scalar,
                    line: exit_pos.line,
                    column: exit_pos.column,
                    scanner: exit_scanner
                }
                let fragment: LexerCacheFragment<ValkyrieToken, ValkyrieLexerCheckpoint> = LexerCacheFragment {
                    entry_state: entry,
                    exit_state: exit,
                    tokens: [cached_token],
                    consumed: new_span(start_byte, exit_byte),
                    examined: new_span(start_byte, raw.examined_stop),
                    observed_end_of_input: raw.observed_eof
                }
                active.store_lexer_fragment(start_byte, fragment)
            }
        }
        let end_byte: usize = self.scanner.position()
        self.advance_observed_to(end_byte)
        self.push_raw(EndOfFile, end_byte, end_byte)
    }
}

micro val_position_for_byte(source: utf8, target: usize) -> TextPosition {
    let mut byte_cursor: usize = 0
    let mut line: usize = 1
    let mut column: usize = 1
    while byte_cursor < target && byte_cursor < source.byte_length() {
        let ch: char = source.character_at_byte(byte_cursor)
        let width: usize = source.char_width_at(byte_cursor)
        if width == 0 {
            break
        }
        byte_cursor = byte_cursor + width
        if ch == '\n' {
            line = line + 1
            column = 1
        }
        else {
            column = column + 1
        }
    }
    return TextPosition { line: line, column: column }
}

micro val_scalar_for_byte(source: utf8, target: usize) -> usize {
    let mut byte_cursor: usize = 0
    let mut scalar: usize = 0
    while byte_cursor < target && byte_cursor < source.byte_length() {
        let width: usize = source.char_width_at(byte_cursor)
        if width == 0 {
            break
        }
        byte_cursor = byte_cursor + width
        scalar = scalar + 1
    }
    return scalar
}

micro val_resolve_tokens(source: utf8, raw_tokens: [ValRawToken]) -> [ValkyrieToken] {
    let mut tokens: ArrayList<ValkyrieToken> = ArrayList::new(raw_tokens.length())
    let mut byte_cursor: usize = 0
    let mut scalar: usize = 0
    let mut line: usize = 1
    let mut column: usize = 1
    let mut index: usize = 0
    while index < raw_tokens.length() {
        let raw: ValRawToken = raw_tokens⁅index⁆
        while byte_cursor < raw.byte_start && byte_cursor < source.byte_length() {
            let ch: char = source.character_at_byte(byte_cursor)
            let width: usize = source.char_width_at(byte_cursor)
            if width == 0 {
                break
            }
            byte_cursor = byte_cursor + width
            scalar = scalar + 1
            if ch == '\n' {
                line = line + 1
                column = 1
            }
            else {
                column = column + 1
            }
        }
        let start_scalar: usize = scalar
        let start_line: usize = line
        let start_column: usize = column
        while byte_cursor < raw.byte_stop && byte_cursor < source.byte_length() {
            let ch: char = source.character_at_byte(byte_cursor)
            let width: usize = source.char_width_at(byte_cursor)
            if width == 0 {
                break
            }
            byte_cursor = byte_cursor + width
            scalar = scalar + 1
            if ch == '\n' {
                line = line + 1
                column = 1
            }
            else {
                column = column + 1
            }
        }
        let stop_scalar: usize = scalar
        tokens.push(ValkyrieToken {
            kind: raw.kind,
            source: source,
            span: ValkyrieSpan { start: start_scalar, stop: stop_scalar },
            byte_start: raw.byte_start,
            byte_stop: raw.byte_stop,
            text_byte_start: raw.text_byte_start,
            text_byte_stop: raw.text_byte_stop,
            line: start_line,
            column: start_column,
            operator_name: raw.operator_name,
            backtick: raw.backtick
        })
        index = index + 1
    }
    return tokens.to_array()
}

micro val_resolve_diagnostics(source: utf8, raw_diagnostics: [ValRawDiagnostic]) -> [ValkyrieDiagnostic] {
    let mut diagnostics: ArrayList<ValkyrieDiagnostic> = ArrayList::new(raw_diagnostics.length())
    let mut index: usize = 0
    while index < raw_diagnostics.length() {
        let raw: ValRawDiagnostic = raw_diagnostics⁅index⁆
        let start_scalar: usize = val_scalar_for_byte(source, raw.byte_start)
        let stop_scalar: usize = val_scalar_for_byte(source, raw.byte_stop)
        let position: TextPosition = val_position_for_byte(source, raw.byte_start)
        diagnostics.push(new_valkyrie_diagnostic(
            "", raw.code, raw.message, start_scalar, stop_scalar, position.line, position.column))
        index = index + 1
    }
    return diagnostics.to_array()
}

micro lex_valkyrie_lossless_cached(
    source: utf8,
    cache: Option<TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode>>
) -> ValkyrieLexResult {
    let scanner: LexScanner<usize> = lex_scanner(source, 0 as usize)
    let raw_tokens: ArrayList<ValRawToken> = ArrayList::new(64)
    let raw_diagnostics: ArrayList<ValRawDiagnostic> = ArrayList::new(0)
    let mut runner: ValLexRunner = ValLexRunner {
        source: source,
        scanner: scanner,
        raw: raw_tokens,
        diagnostics: raw_diagnostics,
        cache: cache,
        observed_byte: 0,
        observed_scalar: 0,
        observed_line: 1,
        observed_column: 1
    }
    runner.scan_all()
    let tokens: [ValkyrieToken] = val_resolve_tokens(source, runner.raw.to_array())
    let diagnostics: [ValkyrieDiagnostic] = val_resolve_diagnostics(source, runner.diagnostics.to_array())
    let stream: TokenStream<ValkyrieTokenKind> = valkyrie_build_token_stream(tokens)
    return ValkyrieLexResult { stream: stream, tokens: tokens, diagnostics: diagnostics }
}

micro lex_valkyrie_lossless(source: utf8) -> ValkyrieLexResult {
    let cache: Option<TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode>> = None
    return lex_valkyrie_lossless_cached(source, cache)
}

# 旧递归下降解析器通过公共视图读取有效通道；双通道事实保存在 `stream`。
micro lex_valkyrie_significant(source: utf8, lexed: ValkyrieLexResult) -> [ValkyrieToken] {
    return valkyrie_stream_significant_tokens(lexed)
}

# Safe checkpoints occur outside quotes and comments, with no pending token.
structure ValkyrieLexerCheckpoint {
    source: utf8
    byte_offset: usize
    position: usize
    line: usize
    column: usize
    scanner: LexScannerCheckpoint<usize>
}

micro val_token_kind_same(left: ValkyrieTokenKind, right: ValkyrieTokenKind) -> bool {
    match left {
        case Identifier:
            match right { case Identifier: return true else: return false }
        case Integer:
            match right { case Integer: return true else: return false }
        case Float:
            match right { case Float: return true else: return false }
        case Text:
            match right { case Text: return true else: return false }
        case Character:
            match right { case Character: return true else: return false }
        case Byte:
            match right { case Byte: return true else: return false }
        case Symbol:
            match right { case Symbol: return true else: return false }
        case EndOfFile:
            match right { case EndOfFile: return true else: return false }
        case RAISE_KEYWORD:
            match right { case RAISE_KEYWORD: return true else: return false }
        case Whitespace:
            match right { case Whitespace: return true else: return false }
        case LineComment:
            match right { case LineComment: return true else: return false }
        case BlockComment:
            match right { case BlockComment: return true else: return false }
        case TemplateFragment:
            match right { case TemplateFragment: return true else: return false }
        case Invalid:
            match right { case Invalid: return true else: return false }
    }
    return false
}

micro lex_valkyrie_stream(source: utf8) -> ValkyrieLexResult {
    return lex_valkyrie_lossless(source)
}

micro lex_valkyrie_stream_with_cache(
    source: utf8,
    cache: Option<TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode>>
) -> ValkyrieLexResult {
    return lex_valkyrie_lossless_cached(source, cache)
}

micro lex_valkyrie_with_cache(
    source: utf8,
    cache: Option<TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode>>
) -> ValkyrieParseResult<[ValkyrieToken]> {
    let lexed: ValkyrieLexResult = lex_valkyrie_lossless_cached(source, cache)
    if lexed.diagnostics.length() > 0 {
        return Fail(lexed.diagnostics⁅0⁆)
    }
    return Fine(valkyrie_stream_significant_tokens(lexed))
}

micro lex_valkyrie(source: utf8) -> ValkyrieParseResult<[ValkyrieToken]> {
    let lexed: ValkyrieLexResult = lex_valkyrie_lossless(source)
    if lexed.diagnostics.length() > 0 {
        return Fail(lexed.diagnostics⁅0⁆)
    }
    return Fine(lex_valkyrie_significant(source, lexed))
}