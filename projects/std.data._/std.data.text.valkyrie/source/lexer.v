namespace std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.text::{Utf8ByteIndicator, byte_indicates, Utf8Builder};

# Valkyrie 词法合同：
# - 单向前看游标 `ValLexCursor` 持有唯一未消费码点；span 均为一基码点区间。
# - 注释与空白作为 trivia 跳过，不进入 token 流。
# - 字符串解码转义；raw 字符串 `r"..."` 不处理转义。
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

micro val_lex_error(code: utf8, message: utf8, start: usize, stop: usize, line: usize, column: usize) -> ValkyrieDiagnostic {
    return new_valkyrie_diagnostic("", code, message, start, stop, line, column)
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

    micro lex_string(mut self, start: usize, start_line: usize, start_col: usize) -> ValkyrieParseResult<utf8> {
        self.advance()
        let mut builder: Utf8Builder = Utf8Builder::new(16)
        let nl: char = '\n'
        let cr: char = '\r'
        let tab: char = '\t'
        while !self.at_end() {
            let c: char = self.advance()
            if c == '''"''' {
                return Fine(builder.build())
            }
            if c == '\\' {
                if self.at_end() {
                    return Fail(val_lex_error("VAL_LEX_ESCAPE", "字符串转义缺少后续字符", start, self.position, start_line, start_col))
                }
                let esc: char = self.advance()
                if esc == 'n' {
                    builder.append(nl)
                }
                else if esc == 'r' {
                    builder.append(cr)
                }
                else if esc == 't' {
                    builder.append(tab)
                }
                else {
                    builder.append(esc)
                }
            }
            else {
                builder.append(c)
            }
        }
        return Fail(val_lex_error("VAL_LEX_STRING", "字符串缺少结束引号", start, self.position, start_line, start_col))
    }

    micro lex_character(mut self, start: usize, start_line: usize, start_col: usize) -> ValkyrieParseResult<utf8> {
        self.advance()
        let mut builder: Utf8Builder = Utf8Builder::new(4)
        let nl: char = '\n'
        let cr: char = '\r'
        let tab: char = '\t'
        # 三单引号字符字面量：`'''"'''` 表示双引号字符本身。
        if self.position + 1 < self.chars.length() && self.chars⁅self.position⁆ == '\'' && self.chars⁅self.position + 1⁆ == '\'' {
            self.advance()
            self.advance()
            while !self.at_end() {
                if self.position + 2 < self.chars.length() && self.chars⁅self.position⁆ == '\'' && self.chars⁅self.position + 1⁆ == '\'' && self.chars⁅self.position + 2⁆ == '\'' {
                    self.advance()
                    self.advance()
                    self.advance()
                    return Fine(builder.build())
                }
                builder.append(self.advance())
            }
            return Fail(val_lex_error("VAL_LEX_CHARACTER", "字符字面量缺少结束三单引号", start, self.position, start_line, start_col))
        }
        let mut closed: bool = false
        while !self.at_end() && !closed {
            let c: char = self.advance()
            if c == '\'' {
                closed = true
            }
            else if c == '\\' {
                if self.at_end() {
                    return Fail(val_lex_error("VAL_LEX_ESCAPE", "字符字面量转义缺少后续字符", start, self.position, start_line, start_col))
                }
                let esc: char = self.advance()
                if esc == 'n' {
                    builder.append(nl)
                }
                else if esc == 'r' {
                    builder.append(cr)
                }
                else if esc == 't' {
                    builder.append(tab)
                }
                else {
                    builder.append(esc)
                }
            }
            else {
                builder.append(c)
            }
        }
        if !closed {
            return Fail(val_lex_error("VAL_LEX_CHARACTER", "字符字面量缺少结束单引号", start, self.position, start_line, start_col))
        }
        return Fine(builder.build())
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
                return Fail(val_lex_error("VAL_LEX_BLOCK_COMMENT", "块注释缺少结束标记 #>", start, cursor.position, start_line, start_col))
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

        if ch == '''"''' {
            match cursor.lex_string(start, start_line, start_col) {
                case Fine(text):
                    tokens.push(new_val_token(Text, text, start, cursor.position, start_line, start_col))
                    continue
                case Fail(diagnostic):
                    return Fail(diagnostic)
            }
        }

        if ch == '\'' {
            match cursor.lex_character(start, start_line, start_col) {
                case Fine(text):
                    tokens.push(new_val_token(Character, text, start, cursor.position, start_line, start_col))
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
                let is_range: bool = after_dot.is_some() && after_dot.unwrap() == '.'
                if !is_range {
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
                return Fail(val_lex_error("VAL_LEX_BACKTICK", "反引号标识符缺少结束反引号", start, cursor.position, start_line, start_col))
            }
            tokens.push(new_val_token(Identifier, builder.build(), start, cursor.position, start_line, start_col))
            continue
        }

        if is_val_identifier_start(ch) {
            cursor.advance()
            if ch == 'b' && cursor.peek_is('\'') {
                match cursor.lex_character(start, start_line, start_col) {
                    case Fine(text):
                        tokens.push(new_val_token(Byte, text, start, cursor.position, start_line, start_col))
                        continue
                    case Fail(diagnostic):
                        return Fail(diagnostic)
                }
            }
            if ch == 'r' && cursor.peek_is('"') {
                cursor.advance()
                let mut builder: Utf8Builder = Utf8Builder::new(16)
                let mut closed: bool = false
                while !cursor.at_end() && !closed {
                    let c: char = cursor.advance()
                    if c == '''"''' {
                        closed = true
                    }
                    else {
                        builder.append(c)
                    }
                }
                if !closed {
                    return Fail(val_lex_error("VAL_LEX_RAW_STRING", "raw 字符串缺少结束引号", start, cursor.position, start_line, start_col))
                }
                tokens.push(new_val_token(Text, builder.build(), start, cursor.position, start_line, start_col))
                continue
            }
            while !cursor.at_end() && is_val_identifier_continue(cursor.peek().unwrap()) {
                cursor.advance()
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

        if ch == '(' || ch == ')' || ch == '{' || ch == '}' || ch == '[' || ch == ']'
            || ch == ',' || ch == ';' || ch == '?' || ch == '@' || ch == '~' || ch == '^'
            || ch == '⁅' || ch == '⁆' || ch == '⟨' || ch == '⟩' || ch == '※'
            || ch == '◇' || ch == '◆' || ch == '′' || ch == '§' {
            let symbol_text: utf8 = val_chars_text(cursor.chars, start, start + 1)
            cursor.advance()
            tokens.push(new_val_token(Symbol, symbol_text, start, cursor.position, start_line, start_col))
            continue
        }

        return Fail(val_lex_error("VAL_LEX_UNKNOWN", "存在无法识别的 Valkyrie 字符", start, cursor.position, start_line, start_col))
    }

    tokens.push(eof_val_token(cursor.position, cursor.line, cursor.column))
    return Fine(tokens.to_array())
}
