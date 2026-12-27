namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.collection::{ArrayList, ArrayStorage};
using std.data.text;
using std.diagnostic::{new_span};
using std.text::{Utf8ByteIndicator, byte_indicates, Utf8Builder, Utf8Text};

# Valkyrie 词法合同：
# - 游标保留字节偏移和当前码点；span 使用零基半开码点区间。
# - 注释与空白作为 trivia 跳过，不进入 token 流。
# - 引号捕获只记录原始文本（含前缀与定界引号），不解码转义、不决定 char/文本类型。
# - 多引号按等长引号串配对；两连引号是空字面量；反斜杠不延迟结束引号。
# - 约定符号之外的非 ASCII 字符在词法阶段结构化失败，并带行列位置。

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

structure ValLexCursor {
    source: utf8
    byte_offset: usize
    byte_length: usize
    examined_end: usize
    observed_end_of_input: bool
    width: usize
    current: char
    position: usize
    line: usize
    column: usize
}

private micro val_lex_cursor_new(source: utf8) -> ValLexCursor {
    let length: usize = source.byte_length()
    return ValLexCursor {
        source: source,
        byte_offset: 0,
        byte_length: length,
        examined_end: 0,
        observed_end_of_input: false,
        width: source.char_width_at(0),
        current: if length > 0 { source.character_at_byte(0) } else { '\u0000' },
        position: 0,
        line: 1,
        column: 1
    }
}

# Both ends come from advancing the cursor across complete scalars.
private micro val_lexeme(source: utf8, start: usize, stop: usize) -> utf8 {
    if start == stop {
        return ""
    }
    let mut copy: ArrayStorage<u8> = ArrayStorage::with_capacity(stop - start)
    let mut offset: usize = start
    while offset < stop {
        copy.initialize(source.byte_at(offset))
        offset = offset + 1
    }
    return Utf8Text::from_bytes_unchecked(copy.finalize())
}

imply ValLexCursor {
    micro at_end(self) -> bool {
        return self.byte_offset == self.byte_length
    }

    micro peek_is(self, ch: char) -> bool {
        return !self.at_end() && self.current == ch
    }

    private micro observe_bytes(mut self, end: usize) -> unit {
        if end > self.examined_end {
            self.examined_end = end
        }
    }

    micro peek_after(mut self) -> Option<char> {
        let offset: usize = self.byte_offset + self.width
        if offset >= self.byte_length {
            self.observed_end_of_input = true
            self.observe_bytes(self.byte_length)
            return None
        }
        self.observe_bytes(offset + self.source.char_width_at(offset))
        return Some(self.source.character_at_byte(offset))
    }

    # Only called for compound ASCII punctuation.
    micro next_ascii_is(mut self, distance: usize, value: char) -> bool {
        let offset: usize = self.byte_offset + distance
        if offset >= self.byte_length {
            self.observed_end_of_input = true
            self.observe_bytes(self.byte_length)
            return false
        }
        self.observe_bytes(offset + 1)
        return self.source.byte_at(offset) == value as u8
    }

    micro advance(mut self) -> char {
        let ch: char = self.current
        self.byte_offset = self.byte_offset + self.width
        self.position = self.position + 1
        if !self.at_end() {
            self.current = self.source.character_at_byte(self.byte_offset)
            self.width = self.source.char_width_at(self.byte_offset)
            self.observe_bytes(self.byte_offset + self.width)
        }
        else {
            self.width = 0
            self.observed_end_of_input = true
        }
        if ch == '\n' {
            self.line = self.line + 1
            self.column = 1
        }
        else {
            self.column = self.column + 1
        }
        return ch
    }

    # 盲定界捕获：光标停在开头引号字符上（前缀已由调用方消费并计入 start）。
    # 两连引号特判为空字面量；其余按等长引号串配对，反斜杠不延迟结束引号。
    micro lex_quote(mut self, start: usize, start_byte: usize, start_line: usize, start_col: usize) -> ValkyrieParseResult<utf8> {
        let quote: char = self.current
        let mut run: usize = 0
        while self.peek_is(quote) {
            self.advance()
            run = run + 1
        }
        if run == 2 as usize {
            return Fine(val_lexeme(self.source, start_byte, self.byte_offset))
        }
        let mut consecutive: usize = 0
        while !self.at_end() {
            let c: char = self.advance()
            if c == quote {
                consecutive = consecutive + 1
                if consecutive == run {
                    return Fine(val_lexeme(self.source, start_byte, self.byte_offset))
                }
            }
            else {
                consecutive = 0
            }
        }
        if quote == '\u0027' {
            return Fail(val_lex_error("valkyrie.parse.lex_character_terminator", start, self.position, start_line, start_col))
        }
        return Fail(val_lex_error("valkyrie.parse.lex_string_terminator", start, self.position, start_line, start_col))
    }
}

imply ValLexCursor {
    micro scan_valkyrie_fragment(mut self) -> ValkyrieParseResult<Option<ValkyrieToken>> {
        let start: usize = self.position
        let start_byte: usize = self.byte_offset
        let start_line: usize = self.line
        let start_col: usize = self.column
        let ch: char = self.current

        if is_val_whitespace(ch) {
            self.advance()
            return Fine(None)
        }
        let ch_code: u32 = ch as u32
        if ch_code == 0xFEFF {
            self.advance()
            return Fine(None)
        }

        # 行注释：# 与 ⍝ 到行尾
        if ch == '#' || ch == '⍝' {
            self.advance()
            while !self.at_end() && !self.peek_is('\n') {
                self.advance()
            }
            return Fine(None)
        }

        # 块注释 <# ... #>，支持嵌套
        if ch == '<' && self.next_ascii_is(1, '#') {
            self.advance()
            self.advance()
            let mut depth: i32 = 1
            while !self.at_end() && depth > 0 {
                if self.peek_is('<') && self.next_ascii_is(1, '#') {
                    self.advance()
                    self.advance()
                    depth = depth + 1
                }
                else if self.peek_is('#') && self.next_ascii_is(1, '>') {
                    self.advance()
                    self.advance()
                    depth = depth - 1
                }
                else {
                    self.advance()
                }
            }
            if depth > 0 {
                return Fail(val_lex_error("valkyrie.parse.lex_block_comment", start, self.position, start_line, start_col))
            }
            return Fine(None)
        }

        if ch == '<' && self.next_ascii_is(1, '%') {
            self.advance()
            self.advance()
            let mut closed: bool = false
            while !self.at_end() && !closed {
                if self.peek_is('%') && self.next_ascii_is(1, '>') {
                    self.advance()
                    self.advance()
                    closed = true
                }
                else {
                    self.advance()
                }
            }
            return Fine(None)
        }

        if ch == '"' || ch == '\u0027' {
            match self.lex_quote(start, start_byte, start_line, start_col) {
                case Fine(text):
                    return Fine(Some(new_valkyrie_token(Text, text, start, self.position, start_line, start_col)))
                case Fail(diagnostic):
                    return Fail(diagnostic)
            }
        }

        if is_val_digit(ch) {
            let mut is_float: bool = false
            if ch == '0' && self.peek_after().is_some() {
                let marker: char = self.peek_after().unwrap()
                if marker == 'x' || marker == 'X' || marker == 'b' || marker == 'B' || marker == 'o' || marker == 'O' {
                    self.advance()
                    self.advance()
                    # Keep the suffix with its radix literal. An f here can be a digit.
                    while !self.at_end() && is_val_identifier_continue(self.current) {
                        self.advance()
                    }
                    let text: utf8 = val_lexeme(self.source, start_byte, self.byte_offset)
                    return Fine(Some(new_valkyrie_token(Integer, text, start, self.position, start_line, start_col)))
                }
            }
            while !self.at_end() && (is_val_digit(self.current) || self.peek_is('_')) {
                self.advance()
            }
            if !self.at_end() && self.peek_is('.') {
                let after_dot: Option<char> = self.peek_after()
                let after_is_digit: bool = after_dot.is_some() && is_val_digit(after_dot.unwrap())
                if after_is_digit {
                    is_float = true
                    self.advance()
                    while !self.at_end() && (is_val_digit(self.current) || self.peek_is('_')) {
                        self.advance()
                    }
                }
            }
            if !self.at_end() && (self.peek_is('e') || self.peek_is('E')) {
                let after_e: Option<char> = self.peek_after()
                let mut has_exponent: bool = false
                if after_e.is_some() {
                    let e_next: char = after_e.unwrap()
                    if is_val_digit(e_next) || e_next == '+' || e_next == '-' {
                        has_exponent = true
                    }
                }
                if has_exponent {
                    is_float = true
                    self.advance()
                    if !self.at_end() && (self.peek_is('+') || self.peek_is('-')) {
                        self.advance()
                    }
                    while !self.at_end() && (is_val_digit(self.current) || self.peek_is('_')) {
                        self.advance()
                    }
                }
            }
            if self.peek_is('f') && self.peek_after().is_some() && is_val_digit(self.peek_after().unwrap()) {
                is_float = true
            }
            while !self.at_end() && is_val_identifier_continue(self.current) {
                self.advance()
            }
            let number_text: utf8 = val_lexeme(self.source, start_byte, self.byte_offset)
            if is_float {
                return Fine(Some(new_valkyrie_token(Float, number_text, start, self.position, start_line, start_col)))
            }
            else {
                return Fine(Some(new_valkyrie_token(Integer, number_text, start, self.position, start_line, start_col)))
            }
        }

        if ch == '`' {
            self.advance()
            let content_start: usize = self.byte_offset
            let mut ordinary_name: bool = true
            let mut first_char: bool = true
            while !self.at_end() && !self.peek_is('`') {
                if first_char {
                    if !is_val_identifier_start(self.current) {
                        ordinary_name = false
                    }
                    first_char = false
                }
                else if !is_val_identifier_continue(self.current) {
                    ordinary_name = false
                }
                self.advance()
            }
            if self.at_end() {
                return Fail(val_lex_error("valkyrie.parse.lex_backtick", start, self.position, start_line, start_col))
            }
            let text: utf8 = val_lexeme(self.source, content_start, self.byte_offset)
            self.advance()
            if first_char || !ordinary_name {
                return Fine(Some(new_valkyrie_operator_token(Identifier, text, start, self.position, start_line, start_col)))
            }
            return Fine(Some(new_valkyrie_token(Identifier, text, start, self.position, start_line, start_col)))
        }

        if is_val_identifier_start(ch) {
            self.advance()
            while !self.at_end() && is_val_identifier_continue(self.current) {
                self.advance()
            }
            # 紧邻引号的标识符是引号捕获的前缀（`r`、`b` 或未知前缀），
            # 前缀语义由前端解释，词法只把前缀与定界串一起保留。
            if self.peek_is('"') || self.peek_is('\u0027') {
                match self.lex_quote(start, start_byte, start_line, start_col) {
                    case Fine(text):
                        return Fine(Some(new_valkyrie_token(Text, text, start, self.position, start_line, start_col)))
                    case Fail(diagnostic):
                        return Fail(diagnostic)
                }
            }
            let text: utf8 = val_lexeme(self.source, start_byte, self.byte_offset)
            if text == "raise" {
                return Fine(Some(new_valkyrie_token(RAISE_KEYWORD, text, start, self.position, start_line, start_col)))
            }
            return Fine(Some(new_valkyrie_token(Identifier, text, start, self.position, start_line, start_col)))
        }

        # 多字符与单字符符号
        if ch == '-' {
            if self.next_ascii_is(1, '>') {
                self.advance()
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "->", start, self.position, start_line, start_col)))
            }
            else if self.next_ascii_is(1, '=') {
                self.advance()
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "-=", start, self.position, start_line, start_col)))
            }
            else {
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "-", start, self.position, start_line, start_col)))
            }
        }

        if ch == '=' {
            if self.next_ascii_is(1, '=') {
                if self.next_ascii_is(2, '=') {
                    self.advance()
                    self.advance()
                    self.advance()
                    return Fine(Some(new_valkyrie_token(Symbol, "===", start, self.position, start_line, start_col)))
                }
                else {
                    self.advance()
                    self.advance()
                    return Fine(Some(new_valkyrie_token(Symbol, "==", start, self.position, start_line, start_col)))
                }
            }
            else if self.next_ascii_is(1, '!')
                && self.next_ascii_is(2, '=') {
                self.advance()
                self.advance()
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "=!=", start, self.position, start_line, start_col)))
            }
            else if self.next_ascii_is(1, '>') {
                self.advance()
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "=>", start, self.position, start_line, start_col)))
            }
            else {
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "=", start, self.position, start_line, start_col)))
            }
        }

        if ch == '!' {
            if self.next_ascii_is(1, '=') {
                if self.next_ascii_is(2, '=') {
                    self.advance()
                    self.advance()
                    self.advance()
                    return Fine(Some(new_valkyrie_token(Symbol, "!==", start, self.position, start_line, start_col)))
                }
                else {
                    self.advance()
                    self.advance()
                    return Fine(Some(new_valkyrie_token(Symbol, "!=", start, self.position, start_line, start_col)))
                }
            }
            else {
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "!", start, self.position, start_line, start_col)))
            }
        }

        if ch == '<' {
            if self.next_ascii_is(1, '=') && self.next_ascii_is(2, '>') {
                self.advance()
                self.advance()
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "<=>", start, self.position, start_line, start_col)))
            }
            if self.next_ascii_is(1, '=') {
                self.advance()
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "<=", start, self.position, start_line, start_col)))
            }
            else {
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "<", start, self.position, start_line, start_col)))
            }
        }

        if ch == '>' {
            if self.next_ascii_is(1, '=') {
                self.advance()
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, ">=", start, self.position, start_line, start_col)))
            }
            else {
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, ">", start, self.position, start_line, start_col)))
            }
        }

        if ch == '&' {
            if self.next_ascii_is(1, '&') {
                self.advance()
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "&&", start, self.position, start_line, start_col)))
            }
            else {
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "&", start, self.position, start_line, start_col)))
            }
        }

        if ch == '|' {
            if self.next_ascii_is(1, '|') {
                self.advance()
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "||", start, self.position, start_line, start_col)))
            }
            else {
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "|", start, self.position, start_line, start_col)))
            }
        }

        if ch == '+' {
            if self.next_ascii_is(1, '+') {
                self.advance()
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "++", start, self.position, start_line, start_col)))
            }
            else if self.next_ascii_is(1, '=') {
                self.advance()
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "+=", start, self.position, start_line, start_col)))
            }
            else {
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "+", start, self.position, start_line, start_col)))
            }
        }

        if ch == '*' {
            if self.next_ascii_is(1, '=') {
                self.advance()
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "*=", start, self.position, start_line, start_col)))
            }
            else {
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "*", start, self.position, start_line, start_col)))
            }
        }

        if ch == '/' {
            if self.next_ascii_is(1, '=') {
                self.advance()
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "/=", start, self.position, start_line, start_col)))
            }
            else {
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "/", start, self.position, start_line, start_col)))
            }
        }

        if ch == '%' {
            if self.next_ascii_is(1, '=') {
                self.advance()
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "%=", start, self.position, start_line, start_col)))
            }
            else {
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "%", start, self.position, start_line, start_col)))
            }
        }

        if ch == '.' {
            if self.next_ascii_is(1, '.') {
                if self.next_ascii_is(2, '=') {
                    self.advance()
                    self.advance()
                    self.advance()
                    return Fine(Some(new_valkyrie_token(Symbol, "..=", start, self.position, start_line, start_col)))
                }
                self.advance()
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "..", start, self.position, start_line, start_col)))
            }
            else {
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, ".", start, self.position, start_line, start_col)))
            }
        }

        if ch == ':' {
            if self.next_ascii_is(1, ':') {
                self.advance()
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, "::", start, self.position, start_line, start_col)))
            }
            else {
                self.advance()
                return Fine(Some(new_valkyrie_token(Symbol, ":", start, self.position, start_line, start_col)))
            }
        }

        if ch == '⸬' {
            self.advance()
            return Fine(Some(new_valkyrie_token(Symbol, "::", start, self.position, start_line, start_col)))
        }

        if ch == '×' {
            self.advance()
            return Fine(Some(new_valkyrie_token(Symbol, "×", start, self.position, start_line, start_col)))
        }

        if ch == '∧' {
            self.advance()
            return Fine(Some(new_valkyrie_token(Symbol, "&&", start, self.position, start_line, start_col)))
        }

        if ch == '∨' {
            self.advance()
            return Fine(Some(new_valkyrie_token(Symbol, "||", start, self.position, start_line, start_col)))
        }

        if ch == '(' || ch == ')' || ch == '\{' || ch == '\}' || ch == '[' || ch == ']'
            || ch == ',' || ch == ';' || ch == '?' || ch == '@' || ch == '~' || ch == '^'
            || ch == '⁅' || ch == '⁆' || ch == '⟨' || ch == '⟩' || ch == '※'
            || ch == '◇' || ch == '◆' || ch == '′' || ch == '§' {
            self.advance()
            let symbol_text: utf8 = val_lexeme(self.source, start_byte, self.byte_offset)
            return Fine(Some(new_valkyrie_token(Symbol, symbol_text, start, self.position, start_line, start_col)))
        }

        return Fail(val_lex_error("valkyrie.parse.lex_unknown", start, start + 1, start_line, start_col))
    }
}

# Safe checkpoints occur outside quotes and comments, with no pending token.
structure ValkyrieLexerCheckpoint {
    source: utf8
    byte_offset: usize
    position: usize
    line: usize
    column: usize
}

private micro valkyrie_lexer_checkpoint(cursor: ValLexCursor) -> ValkyrieLexerCheckpoint {
    return ValkyrieLexerCheckpoint {
        source: cursor.source, byte_offset: cursor.byte_offset, position: cursor.position,
        line: cursor.line, column: cursor.column
    }
}

private micro valkyrie_lexer_observation_matches(cursor: ValLexCursor, fragment: LexerCacheFragment<ValkyrieToken, ValkyrieLexerCheckpoint>) -> bool {
    let previous: ValkyrieLexerCheckpoint = fragment.entry_state
    if previous.byte_offset != cursor.byte_offset || previous.position != cursor.position
        || previous.line != cursor.line || previous.column != cursor.column {
        return false
    }
    let examined_end: usize = fragment.examined.end
    if examined_end > cursor.byte_length || (fragment.observed_end_of_input && examined_end != cursor.byte_length) {
        return false
    }
    let mut offset: usize = cursor.byte_offset
    while offset < examined_end {
        if previous.source.byte_at(offset) != cursor.source.byte_at(offset) {
            return false
        }
        offset = offset + 1
    }
    return true
}

imply ValLexCursor {
    private micro restore_checkpoint(mut self, checkpoint: ValkyrieLexerCheckpoint) -> unit {
        self.byte_offset = checkpoint.byte_offset
        self.position = checkpoint.position
        self.line = checkpoint.line
        self.column = checkpoint.column
        self.width = self.source.char_width_at(self.byte_offset)
        if !self.at_end() {
            self.current = self.source.character_at_byte(self.byte_offset)
        }
    }
}

micro lex_valkyrie(source: utf8) -> ValkyrieParseResult<[ValkyrieToken]> {
    let cache: Option<TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode>> = None
    return lex_valkyrie_with_cache(source, cache)
}

micro lex_valkyrie_with_cache(
    source: utf8, cache: Option<TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode>>
) -> ValkyrieParseResult<[ValkyrieToken]> {
    let mut tokens: ArrayList<ValkyrieToken> = ArrayList::new(64)
    let mut cursor: ValLexCursor = val_lex_cursor_new(source)
    while !cursor.at_end() {
        cursor.examined_end = cursor.byte_offset + cursor.width
        cursor.observed_end_of_input = false
        let entry: ValkyrieLexerCheckpoint = valkyrie_lexer_checkpoint(cursor)
        if cache.is_some() {
            let active: TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode> = cache.unwrap()
            let candidate: Option<LexerCacheFragment<ValkyrieToken, ValkyrieLexerCheckpoint>> = active.lookup_lexer_fragment(entry.byte_offset)
            if candidate.is_some() {
                let fragment: LexerCacheFragment<ValkyrieToken, ValkyrieLexerCheckpoint> = candidate.unwrap()
                if valkyrie_lexer_observation_matches(cursor, fragment) {
                    if fragment.tokens.length() > 0 {
                        tokens.push(fragment.tokens⁅0⁆)
                    }
                    cursor.restore_checkpoint(fragment.exit_state)
                    continue
                }
            }
        }
        match cursor.scan_valkyrie_fragment() {
            case Fine(token):
                let mut fragment_tokens: [ValkyrieToken] = []
                if token.is_some() {
                    let item: ValkyrieToken = token.unwrap()
                    tokens.push(item)
                    if cache.is_some() {
                        fragment_tokens = [item]
                    }
                }
                if cache.is_some() {
                    let mut active: TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode> = cache.unwrap()
                    let saved: LexerCacheFragment<ValkyrieToken, ValkyrieLexerCheckpoint> = LexerCacheFragment {
                        entry_state: entry, exit_state: valkyrie_lexer_checkpoint(cursor), tokens: fragment_tokens,
                        consumed: new_span(entry.byte_offset, cursor.byte_offset),
                        examined: new_span(entry.byte_offset, cursor.examined_end),
                        observed_end_of_input: cursor.observed_end_of_input
                    }
                    active.store_lexer_fragment(entry.byte_offset, saved)
                }
            case Fail(diagnostic):
                return Fail(diagnostic)
        }
    }
    tokens.push(eof_valkyrie_token(cursor.position, cursor.line, cursor.column))
    return Fine(tokens.to_array())
}
