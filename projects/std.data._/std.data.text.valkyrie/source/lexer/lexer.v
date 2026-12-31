namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.collection.{ArrayList};
using std.data.text.{
    DataToken, TokenStream, LexScanner, TextSource, TextCursor,
    new_data_token, token_stream, token_stream_is_partitioned,
    lex_scanner, lex_scanner_bounded, text_cursor_bounded
};
using std.diagnostic.{Span};
using std.types.{Option, Some};
using std.text.{Utf8Builder};

# Valkyrie 词法合同（公共层 `std.data.text` 之上）：
# - 扫描状态全部经公共 `LexScanner`，本包只定义 Valkyrie 规则谓词。
# - 扫描产出完整覆盖源文本的无损单元列表：有效 token、trivia、EOF 与非法单元
#   各占一段，非法单元登记诊断后继续扫描，不在首错处终止。
# - token 不复制词素：只保存源引用、标量 span 与字节区间，按需从源切回。
# - 反引号同时保留原文（span/字节范围含反引号）与去定界名（文本字节范围）。
# - 引号捕获只保留原始文本（含前缀与定界引号），不解码转义。
# - 单遍向前维护行列/标量计数；不做原始令牌二次解析，不重复重扫坐标。

micro is_valkyrie_whitespace(ch: char) -> bool {
    return ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n'
}

micro is_valkyrie_digit(ch: char) -> bool {
    return ch >= '0' && ch <= '9'
}

micro is_valkyrie_identifier_start(ch: char) -> bool {
    return (ch >= 'a' && ch <= 'z')
        || (ch >= 'A' && ch <= 'Z')
        || ch == '_'
}

micro is_valkyrie_identifier_continue(ch: char) -> bool {
    return is_valkyrie_identifier_start(ch) || is_valkyrie_digit(ch)
}

micro valkyrie_chars_text(chars: [char], start: usize, stop: usize) -> utf8 {
    let mut builder: Utf8Builder = Utf8Builder::new(stop - start)
    let mut index: usize = start
    while index < stop && index < chars.length() {
        builder.append(chars⁅index⁆)
        index = index + 1
    }
    return builder.build()
}

# 无损词法结果：`tokens` 覆盖 [0, source.byte_length()) 且以 EOF 收尾；
# `stream` 是公共 `TokenStream` 的双通道划分（有效 + trivia）；
# `diagnostics` 收集全部非法单元诊断（每条对应一个 Invalid token）。
structure ValkyrieLexResult {
    stream: TokenStream<ValkyrieTokenKind>
    tokens: [ValkyrieToken]
    diagnostics: [ValkyrieDiagnostic]
}

micro valkyrie_data_token_is_trivia(token: DataToken<ValkyrieTokenKind>) -> bool {
    match token.kind {
        case Whitespace: return true
        case LineComment: return true
        case BlockComment: return true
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
    return token_stream(data_tokens.to_array(), valkyrie_data_token_is_trivia)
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
    return true
}

structure ValkyrieLexer {
    source: utf8
    scanner: LexScanner<unit>
    tokens: ArrayList<ValkyrieToken>
    diagnostics: ArrayList<ValkyrieDiagnostic>
    obs_byte: usize
    obs_scalar: usize
    obs_line: usize
    obs_column: usize
}

imply ValkyrieLexer {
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

    micro ahead_is(self, distance: usize, value: char) -> bool {
        let peeked: Option<char> = self.scanner.lookahead(distance)
        if peeked.is_some() {
            return peeked.unwrap() == value
        }
        return false
    }

    micro take(mut self, count: usize) -> unit {
        let mut index: usize = 0
        while index < count {
            self.scanner.skip_scalar()
            index = index + 1
        }
    }

    # 沿 [byte_start, byte_stop) 单遍推进标量/行列计数，并记录该令牌起始位置。
    micro advance_position(self, byte_start: usize, byte_stop: usize) -> ValkyriePositionSnapshot {
        let start_scalar: usize = self.obs_scalar
        let start_line: usize = self.obs_line
        let start_column: usize = self.obs_column
        let mut byte_cursor: usize = byte_start
        while byte_cursor < byte_stop && byte_cursor < self.source.byte_length() {
            let ch: char = self.source.character_at_byte(byte_cursor)
            let width: usize = self.source.char_width_at(byte_cursor)
            if width == 0 {
                break
            }
            byte_cursor = byte_cursor + width
            self.obs_scalar = self.obs_scalar + 1
            if ch == '\n' {
                self.obs_line = self.obs_line + 1
                self.obs_column = 1
            }
            else {
                self.obs_column = self.obs_column + 1
            }
        }
        return ValkyriePositionSnapshot {
            start_scalar: start_scalar,
            start_line: start_line,
            start_column: start_column,
            stop_scalar: self.obs_scalar,
            stop_line: self.obs_line,
            stop_column: self.obs_column
        }
    }

    micro push_token(mut self, kind: ValkyrieTokenKind, byte_start: usize, byte_stop: usize) -> unit {
        let position: ValkyriePositionSnapshot = self.advance_position(byte_start, byte_stop)
        self.tokens.push(new_valkyrie_token(
            kind, self.source,
            position.start_scalar, position.stop_scalar,
            byte_start, byte_stop,
            position.start_line, position.start_column))
    }

    micro push_keyword(mut self, keyword: ValkyrieKeyword, byte_start: usize, byte_stop: usize) -> unit {
        let position: ValkyriePositionSnapshot = self.advance_position(byte_start, byte_stop)
        self.tokens.push(new_valkyrie_keyword_token(
            keyword, self.source,
            position.start_scalar, position.stop_scalar,
            byte_start, byte_stop,
            position.start_line, position.start_column))
    }

    micro push_backtick(mut self, byte_start: usize, byte_stop: usize, content_start: usize, content_stop: usize, operator_name: bool) -> unit {
        let position: ValkyriePositionSnapshot = self.advance_position(byte_start, byte_stop)
        let token: ValkyrieToken = new_valkyrie_backtick_token(
            Identifier, self.source,
            position.start_scalar, position.stop_scalar,
            byte_start, byte_stop,
            position.start_line, position.start_column, operator_name)
        # 反引号名的文本字节范围覆盖去定界名；字节范围在构造器已默认整体，这里覆盖。
        self.tokens.push(ValkyrieToken {
            kind: token.kind,
            source: token.source,
            span: token.span,
            byte_start: token.byte_start,
            byte_stop: token.byte_stop,
            text_byte_start: content_start,
            text_byte_stop: content_stop,
            line: token.line,
            column: token.column,
            operator_name: token.operator_name,
            backtick: token.backtick,
            keyword: token.keyword
        })
    }

    micro add_diagnostic(mut self, code: utf8, message: utf8, byte_start: usize, byte_stop: usize) -> unit {
        let position: ValkyriePositionSnapshot = self.position_snapshot(byte_start)
        self.diagnostics.push(new_valkyrie_diagnostic(
            "", code, message, position.start_scalar, position.stop_scalar,
            position.start_line, position.start_column))
    }

    micro position_snapshot(self, byte_offset: usize) -> ValkyriePositionSnapshot {
        let mut byte_cursor: usize = self.obs_byte
        let mut scalar: usize = self.obs_scalar
        let mut line: usize = self.obs_line
        let mut column: usize = self.obs_column
        while byte_cursor < byte_offset && byte_cursor < self.source.byte_length() {
            let ch: char = self.source.character_at_byte(byte_cursor)
            let width: usize = self.source.char_width_at(byte_cursor)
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
        return ValkyriePositionSnapshot {
            start_scalar: scalar,
            start_line: line,
            start_column: column,
            stop_scalar: scalar,
            stop_line: line,
            stop_column: column
        }
    }

    micro finish_symbol(mut self, start: usize, count: usize) -> unit {
        self.take(count)
        self.push_token(Symbol, start, self.scanner.position())
    }

    micro scan_quote(mut self, start_byte: usize) -> unit {
        let quote: char = self.current()
        let mut run: usize = 0
        while !self.at_end() && self.current() == quote {
            self.scanner.skip_scalar()
            run = run + 1
        }
        if run == 2 as usize {
            self.push_token(Text, start_byte, self.scanner.position())
            return
        }
        let mut consecutive: usize = 0
        while !self.at_end() {
            let c: char = self.current()
            self.scanner.skip_scalar()
            if c == quote {
                consecutive = consecutive + 1
                if consecutive == run {
                    self.push_token(Text, start_byte, self.scanner.position())
                    return
                }
            }
            else {
                consecutive = 0
            }
        }
        let stop_byte: usize = self.scanner.position()
        self.push_token(Invalid, start_byte, stop_byte)
        if quote == '\u0027' {
            self.add_diagnostic("valkyrie.parse.lex_character_terminator", "unterminated character capture", start_byte, stop_byte)
        }
        else {
            self.add_diagnostic("valkyrie.parse.lex_string_terminator", "unterminated string capture", start_byte, stop_byte)
        }
    }

    micro scan_backtick(mut self, start_byte: usize) -> unit {
        self.scanner.skip_scalar()
        let content_start: usize = self.scanner.position()
        let mut ordinary_name: bool = true
        let mut first_char: bool = true
        while !self.at_end() && self.current() != '`' {
            let c: char = self.current()
            if first_char {
                if !is_valkyrie_identifier_start(c) {
                    ordinary_name = false
                }
                first_char = false
            }
            else if !is_valkyrie_identifier_continue(c) {
                ordinary_name = false
            }
            self.scanner.skip_scalar()
        }
        if self.at_end() {
            let stop_byte: usize = self.scanner.position()
            self.push_token(Invalid, start_byte, stop_byte)
            self.add_diagnostic("valkyrie.parse.lex_backtick", "unterminated backtick name", start_byte, stop_byte)
            return
        }
        let content_stop: usize = self.scanner.position()
        self.scanner.skip_scalar()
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
                    while !self.at_end() && is_valkyrie_identifier_continue(self.current()) {
                        self.scanner.skip_scalar()
                    }
                    self.push_token(Integer, start_byte, self.scanner.position())
                    return
                }
            }
        }
        while !self.at_end() && (is_valkyrie_digit(self.current()) || self.current() == '_') {
            self.scanner.skip_scalar()
        }
        if !self.at_end() && self.current() == '.' {
            let after: Option<char> = self.scanner.lookahead(1)
            if after.is_some() && is_valkyrie_digit(after.unwrap()) {
                is_float = true
                self.scanner.skip_scalar()
                while !self.at_end() && (is_valkyrie_digit(self.current()) || self.current() == '_') {
                    self.scanner.skip_scalar()
                }
            }
        }
        if !self.at_end() && (self.current() == 'e' || self.current() == 'E') {
            let after: Option<char> = self.scanner.lookahead(1)
            if after.is_some() {
                let e_next: char = after.unwrap()
                if is_valkyrie_digit(e_next) || e_next == '+' || e_next == '-' {
                    is_float = true
                    self.scanner.skip_scalar()
                    if !self.at_end() && (self.current() == '+' || self.current() == '-') {
                        self.scanner.skip_scalar()
                    }
                    while !self.at_end() && (is_valkyrie_digit(self.current()) || self.current() == '_') {
                        self.scanner.skip_scalar()
                    }
                }
            }
        }
        if !self.at_end() && self.current() == 'f' {
            let after: Option<char> = self.scanner.lookahead(1)
            if after.is_some() && is_valkyrie_digit(after.unwrap()) {
                is_float = true
            }
        }
        while !self.at_end() && is_valkyrie_identifier_continue(self.current()) {
            self.scanner.skip_scalar()
        }
        let stop_byte: usize = self.scanner.position()
        if is_float {
            self.push_token(Float, start_byte, stop_byte)
        }
        else {
            self.push_token(Integer, start_byte, stop_byte)
        }
    }

    micro scan_fragment(mut self) -> unit {
        let start_byte: usize = self.scanner.position()
        let ch: char = self.current()
        let ch_code: u32 = ch as u32

        if is_valkyrie_whitespace(ch) {
            let scanned: Option<Span> = self.scanner.scan_space(is_valkyrie_whitespace)
            if scanned.is_some() {
                self.push_token(Whitespace, start_byte, self.scanner.position())
                return
            }
        }
        if ch_code == 0xFEFF {
            self.scanner.skip_scalar()
            self.push_token(Whitespace, start_byte, self.scanner.position())
            return
        }

        # 行注释：# 与 ⍝ 到行尾（不吞换行）
        if ch == '#' || ch == '⍝' {
            if ch == '#' {
                let scanned: Option<Span> = self.scanner.scan_line_comment("#")
                if scanned.is_some() {
                    self.push_token(LineComment, start_byte, self.scanner.position())
                    return
                }
            }
            else {
                let scanned: Option<Span> = self.scanner.scan_line_comment("⍝")
                if scanned.is_some() {
                    self.push_token(LineComment, start_byte, self.scanner.position())
                    return
                }
            }
            self.scanner.skip_scalar()
            while !self.at_end() && self.current() != '\n' {
                self.scanner.skip_scalar()
            }
            self.push_token(LineComment, start_byte, self.scanner.position())
            return
        }

        # 块注释 <# ... #>，支持嵌套
        if ch == '<' && self.ahead_is(1, '#') {
            let scanned: Option<Span> = self.scanner.scan_delimited("<#", "#>")
            if scanned.is_some() {
                self.push_token(BlockComment, start_byte, self.scanner.position())
                return
            }
            while !self.at_end() {
                self.scanner.skip_scalar()
            }
            let stop_byte: usize = self.scanner.position()
            self.push_token(Invalid, start_byte, stop_byte)
            self.add_diagnostic("valkyrie.parse.lex_block_comment", "unterminated block comment", start_byte, stop_byte)
            return
        }

        if ch == '"' || ch == '\u0027' {
            self.scan_quote(start_byte)
            return
        }

        if is_valkyrie_digit(ch) {
            self.scan_number(start_byte)
            return
        }

        if ch == '`' {
            self.scan_backtick(start_byte)
            return
        }

        if is_valkyrie_identifier_start(ch) {
            let scanned: Option<Span> = self.scanner.scan_identifier(is_valkyrie_identifier_start, is_valkyrie_identifier_continue)
            if scanned.is_some() {
                let word_stop: usize = self.scanner.position()
                let next: Option<char> = self.scanner.peek()
                if next.is_some() && (next.unwrap() == '"' || next.unwrap() == '\u0027') {
                    self.scan_quote(start_byte)
                    return
                }
                let spelling: utf8 = self.scanner.slice(start_byte, word_stop)
                if spelling == "raise" {
                    self.push_keyword(Raise, start_byte, word_stop)
                }
                else {
                    self.push_token(Identifier, start_byte, word_stop)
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
            if self.ahead_is(1, '%') { self.finish_symbol(start_byte, 2) }
            else if self.ahead_is(1, '=') && self.ahead_is(2, '>') { self.finish_symbol(start_byte, 3) }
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
            if self.ahead_is(1, '>') { self.finish_symbol(start_byte, 2) }
            else if self.ahead_is(1, '=') { self.finish_symbol(start_byte, 2) }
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
        self.scanner.skip_scalar()
        let stop_byte: usize = self.scanner.position()
        if stop_byte == start_byte {
            self.scanner.skip_scalar()
        }
        let final_stop: usize = self.scanner.position()
        self.push_token(Invalid, start_byte, final_stop)
        self.add_diagnostic("valkyrie.parse.lex_unknown", "unknown lexical unit", start_byte, final_stop)
    }

    micro scan_all(mut self) -> unit {
        while !self.at_end() {
            self.scan_fragment()
        }
        let end_byte: usize = self.scanner.position()
        self.tokens.push(eof_valkyrie_token(self.source, self.obs_scalar, end_byte, self.obs_line, self.obs_column))
    }
}

structure ValkyriePositionSnapshot {
    start_scalar: usize
    start_line: usize
    start_column: usize
    stop_scalar: usize
    stop_line: usize
    stop_column: usize
}

micro lex_valkyrie_lossless(snapshot: TextSource) -> ValkyrieLexResult {
    let scanner: LexScanner<unit> = lex_scanner(snapshot, ())
    let mut runner: ValkyrieLexer = ValkyrieLexer {
        source: snapshot.text,
        scanner: scanner,
        tokens: ArrayList::new(64),
        diagnostics: ArrayList::new(0),
        obs_byte: 0,
        obs_scalar: 0,
        obs_line: 1,
        obs_column: 1
    }
    runner.scan_all()
    let tokens: [ValkyrieToken] = runner.tokens.to_array()
    let diagnostics: [ValkyrieDiagnostic] = runner.diagnostics.to_array()
    let stream: TokenStream<ValkyrieTokenKind> = valkyrie_build_token_stream(tokens)
    return ValkyrieLexResult { stream: stream, tokens: tokens, diagnostics: diagnostics }
}

# 同源有界子视图词法：仍在同一 `TextSource` 上扫描，坐标由调用方给出起始值。
micro lex_valkyrie_bounded(
    snapshot: TextSource,
    start_byte: usize,
    stop_byte: usize,
    start_scalar: usize,
    start_line: usize,
    start_column: usize
) -> ValkyrieLexResult {
    match text_cursor_bounded(snapshot, start_byte, stop_byte) {
        case Some(cursor):
            let scanner: LexScanner<unit> = lex_scanner_bounded(cursor, ())
            let mut runner: ValkyrieLexer = ValkyrieLexer {
                source: snapshot.text,
                scanner: scanner,
                tokens: ArrayList::new(16),
                diagnostics: ArrayList::new(0),
                obs_byte: start_byte,
                obs_scalar: start_scalar,
                obs_line: start_line,
                obs_column: start_column
            }
            runner.scan_all()
            let tokens: [ValkyrieToken] = runner.tokens.to_array()
            let diagnostics: [ValkyrieDiagnostic] = runner.diagnostics.to_array()
            return ValkyrieLexResult {
                stream: valkyrie_build_token_stream(tokens),
                tokens: tokens,
                diagnostics: diagnostics
            }
        case None:
            let empty: [ValkyrieToken] = [eof_valkyrie_token(snapshot.text, start_scalar, start_byte, start_line, start_column)]
            return ValkyrieLexResult {
                stream: valkyrie_build_token_stream(empty),
                tokens: empty,
                diagnostics: []
            }
    }
}

# 解析器通过公共视图读取有效通道；双通道事实保存在 `stream`。
micro lex_valkyrie_significant(lexed: ValkyrieLexResult) -> [ValkyrieToken] {
    return valkyrie_stream_significant_tokens(lexed)
}

micro lex_valkyrie_stream(snapshot: TextSource) -> ValkyrieLexResult {
    return lex_valkyrie_lossless(snapshot)
}

micro lex_valkyrie(snapshot: TextSource) -> ValkyrieParseResult<[ValkyrieToken]> {
    let lexed: ValkyrieLexResult = lex_valkyrie_lossless(snapshot)
    if lexed.diagnostics.length() > 0 {
        return Fail(lexed.diagnostics⁅0⁆)
    }
    return Fine(lex_valkyrie_significant(lexed))
}
