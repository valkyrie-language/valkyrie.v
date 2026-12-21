namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.text::{Utf8ByteIndicator, byte_indicates, Utf8Builder};

# Valkyrie 词法合同：
# - 单向前看游标 `ValLexCursor` 持有唯一未消费码点；span 均为一基码点区间。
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

micro is_val_hex_digit(ch: char) -> bool {
    return is_val_digit(ch) || (ch >= 'a' && ch <= 'f') || (ch >= 'A' && ch <= 'F')
}

micro is_val_identifier_start(ch: char) -> bool {
    return (ch >= 'a' && ch <= 'z')
        || (ch >= 'A' && ch <= 'Z')
        || ch == '_'
}

micro is_val_identifier_continue(ch: char) -> bool {
    return is_val_identifier_start(ch) || is_val_digit(ch)
}

structure ValLexCursor {
    chars: [char]
    position: usize
    line: usize
    column: usize
}

micro val_lex_cursor_new(source: utf8) -> ValLexCursor {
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
    return ValLexCursor {
        chars: chars.to_array(),
        position: 0,
        line: 1,
        column: 1
    }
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

imply ValLexCursor {
    micro at_end(self) -> bool {
        return self.position >= self.chars.length()
    }

    micro peek(self) -> Option<char> {
        if self.position >= self.chars.length() {
            return None
        }
        return Some(self.chars⁅self.position⁆)
    }

    micro peek_is(self, ch: char) -> bool {
        return self.position < self.chars.length() && self.chars⁅self.position⁆ == ch
    }

    micro peek_after(self) -> Option<char> {
        if self.position + 1 >= self.chars.length() {
            return None
        }
        return Some(self.chars⁅self.position + 1⁆)
    }

    micro peek_offset(self, offset: usize) -> Option<char> {
        if self.position + offset >= self.chars.length() {
            return None
        }
        return Some(self.chars⁅self.position + offset⁆)
    }

    micro advance(mut self) -> char {
        let ch: char = self.chars⁅self.position⁆
        self.position = self.position + 1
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
    micro lex_quote(mut self, start: usize, start_line: usize, start_col: usize) -> ValkyrieParseResult<utf8> {
        let quote: char = self.peek().unwrap()
        let run: usize = val_quote_run_length(self.chars, self.position, self.chars.length(), quote)
        let mut consumed: usize = 0
        while consumed < run {
            self.advance()
            consumed = consumed + 1
        }
        if run == 2 as usize {
            return Fine(val_chars_text(self.chars, start, self.position))
        }
        let mut consecutive: usize = 0
        while !self.at_end() {
            let c: char = self.advance()
            if c == quote {
                consecutive = consecutive + 1
                if consecutive == run {
                    return Fine(val_chars_text(self.chars, start, self.position))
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

micro lex_valkyrie(source: utf8) -> ValkyrieParseResult<[ValToken]> {
    let mut tokens: ArrayList<ValToken> = ArrayList::new(64)
    let mut cursor: ValLexCursor = val_lex_cursor_new(source)

    while !cursor.at_end() {
        let start: usize = cursor.position
        let start_line: usize = cursor.line
        let start_col: usize = cursor.column
        let ch: char = cursor.peek().unwrap()

        if is_val_whitespace(ch) {
            cursor.advance()
            continue
        }
        let ch_code: u32 = ch as u32
        if ch_code == 0xFEFF {
            cursor.advance()
            continue
        }

        # 行注释：# 与 ⍝ 到行尾
        if ch == '#' || ch == '⍝' {
            cursor.advance()
            while !cursor.at_end() && !cursor.peek_is('\n') {
                cursor.advance()
            }
            continue
        }

        # 块注释 <# ... #>，支持嵌套
        if ch == '<' && cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '#' {
            cursor.advance()
            cursor.advance()
            let mut depth: i32 = 1
            while !cursor.at_end() && depth > 0 {
                if cursor.peek_is('<') && cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '#' {
                    cursor.advance()
                    cursor.advance()
                    depth = depth + 1
                }
                else if cursor.peek_is('#') && cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '>' {
                    cursor.advance()
                    cursor.advance()
                    depth = depth - 1
                }
                else {
                    cursor.advance()
                }
            }
            if depth > 0 {
                return Fail(val_lex_error("valkyrie.parse.lex_block_comment", start, cursor.position, start_line, start_col))
            }
            continue
        }

        if ch == '<' && cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '%' {
            cursor.advance()
            cursor.advance()
            let mut closed: bool = false
            while !cursor.at_end() && !closed {
                if cursor.peek_is('%') && cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '>' {
                    cursor.advance()
                    cursor.advance()
                    closed = true
                }
                else {
                    cursor.advance()
                }
            }
            continue
        }

        if ch == '"' || ch == '\u0027' {
            match cursor.lex_quote(start, start_line, start_col) {
                case Fine(text):
                    tokens.push(new_val_token(Text, text, start, cursor.position, start_line, start_col))
                    continue
                case Fail(diagnostic):
                    return Fail(diagnostic)
            }
        }

        if is_val_digit(ch) {
            let mut is_float: bool = false
            if ch == '0' && cursor.peek_after().is_some() {
                let marker: char = cursor.peek_after().unwrap()
                if marker == 'x' || marker == 'X' || marker == 'b' || marker == 'B' || marker == 'o' || marker == 'O' {
                    cursor.advance()
                    cursor.advance()
                    while !cursor.at_end() && (is_val_hex_digit(cursor.peek().unwrap()) || cursor.peek_is('_')) {
                        cursor.advance()
                    }
                    let text: utf8 = val_chars_text(cursor.chars, start, cursor.position)
                    tokens.push(new_val_token(Integer, text, start, cursor.position, start_line, start_col))
                    continue
                }
            }
            while !cursor.at_end() && (is_val_digit(cursor.peek().unwrap()) || cursor.peek_is('_')) {
                cursor.advance()
            }
            if !cursor.at_end() && cursor.peek_is('.') {
                let after_dot: Option<char> = cursor.peek_after()
                let after_is_digit: bool = after_dot.is_some() && is_val_digit(after_dot.unwrap())
                if after_is_digit {
                    is_float = true
                    cursor.advance()
                    while !cursor.at_end() && (is_val_digit(cursor.peek().unwrap()) || cursor.peek_is('_')) {
                        cursor.advance()
                    }
                }
            }
            if !cursor.at_end() && (cursor.peek_is('e') || cursor.peek_is('E')) {
                let after_e: Option<char> = cursor.peek_after()
                let mut has_exponent: bool = false
                if after_e.is_some() {
                    let e_next: char = after_e.unwrap()
                    if is_val_digit(e_next) || e_next == '+' || e_next == '-' {
                        has_exponent = true
                    }
                }
                if has_exponent {
                    is_float = true
                    cursor.advance()
                    if !cursor.at_end() && (cursor.peek_is('+') || cursor.peek_is('-')) {
                        cursor.advance()
                    }
                    while !cursor.at_end() && (is_val_digit(cursor.peek().unwrap()) || cursor.peek_is('_')) {
                        cursor.advance()
                    }
                }
            }
            while !cursor.at_end() && (is_val_identifier_continue(cursor.peek().unwrap())) {
                cursor.advance()
            }
            let number_text: utf8 = val_chars_text(cursor.chars, start, cursor.position)
            if is_float {
                tokens.push(new_val_token(Float, number_text, start, cursor.position, start_line, start_col))
            }
            else {
                tokens.push(new_val_token(Integer, number_text, start, cursor.position, start_line, start_col))
            }
            continue
        }

        if ch == '`' {
            cursor.advance()
            let mut builder: Utf8Builder = Utf8Builder::new(4)
            let mut closed: bool = false
            while !cursor.at_end() && !closed {
                let c: char = cursor.advance()
                if c == '`' {
                    closed = true
                }
                else {
                    builder.append(c)
                }
            }
            if !closed {
                return Fail(val_lex_error("valkyrie.parse.lex_backtick", start, cursor.position, start_line, start_col))
            }
            tokens.push(new_val_token(Identifier, builder.build(), start, cursor.position, start_line, start_col))
            continue
        }

        if is_val_identifier_start(ch) {
            cursor.advance()
            while !cursor.at_end() && is_val_identifier_continue(cursor.peek().unwrap()) {
                cursor.advance()
            }
            # 紧邻引号的标识符是引号捕获的前缀（`r`、`b` 或未知前缀），
            # 前缀语义由前端解释，词法只把前缀与定界串一起保留。
            if cursor.peek_is('"') || cursor.peek_is('\u0027') {
                match cursor.lex_quote(start, start_line, start_col) {
                    case Fine(text):
                        tokens.push(new_val_token(Text, text, start, cursor.position, start_line, start_col))
                        continue
                    case Fail(diagnostic):
                        return Fail(diagnostic)
                }
            }
            let text: utf8 = val_chars_text(cursor.chars, start, cursor.position)
            tokens.push(new_val_token(Identifier, text, start, cursor.position, start_line, start_col))
            continue
        }

        # 多字符与单字符符号
        if ch == '-' {
            if cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '>' {
                cursor.advance()
                cursor.advance()
                tokens.push(new_val_token(Symbol, "->", start, cursor.position, start_line, start_col))
            }
            else if cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '=' {
                cursor.advance()
                cursor.advance()
                tokens.push(new_val_token(Symbol, "-=", start, cursor.position, start_line, start_col))
            }
            else {
                cursor.advance()
                tokens.push(new_val_token(Symbol, "-", start, cursor.position, start_line, start_col))
            }
            continue
        }

        if ch == '=' {
            if cursor.peek_offset(1).is_some() && cursor.peek_offset(1).unwrap() == '=' {
                if cursor.peek_offset(2).is_some() && cursor.peek_offset(2).unwrap() == '=' {
                    cursor.advance()
                    cursor.advance()
                    cursor.advance()
                    tokens.push(new_val_token(Symbol, "===", start, cursor.position, start_line, start_col))
                }
                else {
                    cursor.advance()
                    cursor.advance()
                    tokens.push(new_val_token(Symbol, "==", start, cursor.position, start_line, start_col))
                }
            }
            else if cursor.peek_offset(1).is_some() && cursor.peek_offset(1).unwrap() == '!'
                && cursor.peek_offset(2).is_some() && cursor.peek_offset(2).unwrap() == '=' {
                cursor.advance()
                cursor.advance()
                cursor.advance()
                tokens.push(new_val_token(Symbol, "=!=", start, cursor.position, start_line, start_col))
            }
            else if cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '>' {
                cursor.advance()
                cursor.advance()
                tokens.push(new_val_token(Symbol, "=>", start, cursor.position, start_line, start_col))
            }
            else {
                cursor.advance()
                tokens.push(new_val_token(Symbol, "=", start, cursor.position, start_line, start_col))
            }
            continue
        }

        if ch == '!' {
            if cursor.peek_offset(1).is_some() && cursor.peek_offset(1).unwrap() == '=' {
                if cursor.peek_offset(2).is_some() && cursor.peek_offset(2).unwrap() == '=' {
                    cursor.advance()
                    cursor.advance()
                    cursor.advance()
                    tokens.push(new_val_token(Symbol, "!==", start, cursor.position, start_line, start_col))
                }
                else {
                    cursor.advance()
                    cursor.advance()
                    tokens.push(new_val_token(Symbol, "!=", start, cursor.position, start_line, start_col))
                }
            }
            else {
                cursor.advance()
                tokens.push(new_val_token(Symbol, "!", start, cursor.position, start_line, start_col))
            }
            continue
        }

        if ch == '<' {
            if cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '=' {
                cursor.advance()
                cursor.advance()
                tokens.push(new_val_token(Symbol, "<=", start, cursor.position, start_line, start_col))
            }
            else {
                cursor.advance()
                tokens.push(new_val_token(Symbol, "<", start, cursor.position, start_line, start_col))
            }
            continue
        }

        if ch == '>' {
            if cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '=' {
                cursor.advance()
                cursor.advance()
                tokens.push(new_val_token(Symbol, ">=", start, cursor.position, start_line, start_col))
            }
            else {
                cursor.advance()
                tokens.push(new_val_token(Symbol, ">", start, cursor.position, start_line, start_col))
            }
            continue
        }

        if ch == '&' {
            if cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '&' {
                cursor.advance()
                cursor.advance()
                tokens.push(new_val_token(Symbol, "&&", start, cursor.position, start_line, start_col))
            }
            else {
                cursor.advance()
                tokens.push(new_val_token(Symbol, "&", start, cursor.position, start_line, start_col))
            }
            continue
        }

        if ch == '|' {
            if cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '|' {
                cursor.advance()
                cursor.advance()
                tokens.push(new_val_token(Symbol, "||", start, cursor.position, start_line, start_col))
            }
            else {
                cursor.advance()
                tokens.push(new_val_token(Symbol, "|", start, cursor.position, start_line, start_col))
            }
            continue
        }

        if ch == '+' {
            if cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '+' {
                cursor.advance()
                cursor.advance()
                tokens.push(new_val_token(Symbol, "++", start, cursor.position, start_line, start_col))
            }
            else if cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '=' {
                cursor.advance()
                cursor.advance()
                tokens.push(new_val_token(Symbol, "+=", start, cursor.position, start_line, start_col))
            }
            else {
                cursor.advance()
                tokens.push(new_val_token(Symbol, "+", start, cursor.position, start_line, start_col))
            }
            continue
        }

        if ch == '*' {
            if cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '=' {
                cursor.advance()
                cursor.advance()
                tokens.push(new_val_token(Symbol, "*=", start, cursor.position, start_line, start_col))
            }
            else {
                cursor.advance()
                tokens.push(new_val_token(Symbol, "*", start, cursor.position, start_line, start_col))
            }
            continue
        }

        if ch == '/' {
            if cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '=' {
                cursor.advance()
                cursor.advance()
                tokens.push(new_val_token(Symbol, "/=", start, cursor.position, start_line, start_col))
            }
            else {
                cursor.advance()
                tokens.push(new_val_token(Symbol, "/", start, cursor.position, start_line, start_col))
            }
            continue
        }

        if ch == '%' {
            if cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '=' {
                cursor.advance()
                cursor.advance()
                tokens.push(new_val_token(Symbol, "%=", start, cursor.position, start_line, start_col))
            }
            else {
                cursor.advance()
                tokens.push(new_val_token(Symbol, "%", start, cursor.position, start_line, start_col))
            }
            continue
        }

        if ch == '.' {
            if cursor.peek_after().is_some() && cursor.peek_after().unwrap() == '.' {
                cursor.advance()
                cursor.advance()
                tokens.push(new_val_token(Symbol, "..", start, cursor.position, start_line, start_col))
            }
            else {
                cursor.advance()
                tokens.push(new_val_token(Symbol, ".", start, cursor.position, start_line, start_col))
            }
            continue
        }

        if ch == ':' {
            if cursor.peek_after().is_some() && cursor.peek_after().unwrap() == ':' {
                cursor.advance()
                cursor.advance()
                tokens.push(new_val_token(Symbol, "::", start, cursor.position, start_line, start_col))
            }
            else {
                cursor.advance()
                tokens.push(new_val_token(Symbol, ":", start, cursor.position, start_line, start_col))
            }
            continue
        }

        if ch == '⸬' {
            cursor.advance()
            tokens.push(new_val_token(Symbol, "::", start, cursor.position, start_line, start_col))
            continue
        }

        if ch == '×' {
            cursor.advance()
            tokens.push(new_val_token(Symbol, "*", start, cursor.position, start_line, start_col))
            continue
        }

        if ch == '∧' {
            cursor.advance()
            tokens.push(new_val_token(Symbol, "&&", start, cursor.position, start_line, start_col))
            continue
        }

        if ch == '∨' {
            cursor.advance()
            tokens.push(new_val_token(Symbol, "||", start, cursor.position, start_line, start_col))
            continue
        }

        if ch == '(' || ch == ')' || ch == '\{' || ch == '\}' || ch == '[' || ch == ']'
            || ch == ',' || ch == ';' || ch == '?' || ch == '@' || ch == '~' || ch == '^'
            || ch == '⁅' || ch == '⁆' || ch == '⟨' || ch == '⟩' || ch == '※'
            || ch == '◇' || ch == '◆' || ch == '′' || ch == '§' {
            let symbol_text: utf8 = val_chars_text(cursor.chars, start, start + 1)
            cursor.advance()
            tokens.push(new_val_token(Symbol, symbol_text, start, cursor.position, start_line, start_col))
            continue
        }

        return Fail(val_lex_error("valkyrie.parse.lex_unknown", start, cursor.position, start_line, start_col))
    }

    tokens.push(eof_val_token(cursor.position, cursor.line, cursor.column))
    return Fine(tokens.to_array())
}
