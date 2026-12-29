namespace std.data.text;

using std.data.text.{TextSource, TextCursor, TextCursorCheckpoint};
using std.data.{DataOrigin};
using std.diagnostic.{Span, new_span};
using std.types.{Option, Some, None};

# 有状态扫描器：在公共有界游标之上提供检查点、回溯与可组合扫描原语。
#
# - `State` 归格式包所有（例如插值/字符串模式），公共层不枚举任何格式状态；
#   检查点同时保存游标位置与格式状态，回溯恢复两者。
# - 可组合原语只依赖调用方给的字符谓词或定界字面量，不内置任何语言关键字。
structure LexScannerCheckpoint<State> {
    cursor: TextCursorCheckpoint
    state: State
}

class LexScanner<State> {
    _cursor: TextCursor
    _state: State
}

micro lex_scanner<State>(source: TextSource, state: State) -> LexScanner<State> {
    return LexScanner {
        _cursor: text_cursor(source),
        _state: state
    }
}

micro lex_scanner_from_cursor<State>(cursor: TextCursor, state: State) -> LexScanner<State> {
    return LexScanner {
        _cursor: cursor,
        _state: state
    }
}

micro lex_scanner_bounded<State>(cursor: TextCursor, state: State) -> LexScanner<State> {
    return LexScanner {
        _cursor: cursor,
        _state: state
    }
}

imply LexScanner<State> {
    micro cursor(self) -> TextCursor {
        return self._cursor
    }

    micro state(self) -> State {
        return self._state
    }

    micro set_state(mut self, state: State) -> unit {
        self._state = state
    }

    micro position(self) -> usize {
        return self._cursor.position()
    }

    micro at_end(self) -> bool {
        return self._cursor.at_end()
    }

    micro remaining(self) -> usize {
        return self._cursor.remaining()
    }

    micro peek(mut self) -> Option<char> {
        return self._cursor.peek()
    }

    micro lookahead(mut self, distance: usize) -> Option<char> {
        return self._cursor.lookahead(distance)
    }

    micro advance(mut self) -> Option<char> {
        return self._cursor.advance()
    }

    micro checkpoint(self) -> LexScannerCheckpoint<State> {
        return LexScannerCheckpoint {
            cursor: self._cursor.checkpoint(),
            state: self._state
        }
    }

    micro restore(mut self, checkpoint: LexScannerCheckpoint<State>) -> unit {
        self._cursor.restore(checkpoint.cursor)
        self._state = checkpoint.state
    }

    # 连续切片：从记录的位置到当前位置的源区间。
    micro span_from(self, start: usize) -> Span {
        return new_span(start, self.position())
    }

    # 交付给格式层的原位置绑定来源修订与带单位范围；非法范围返回 None。
    micro origin_from(self, start: usize) -> Option<DataOrigin> {
        return self._cursor.origin(start, self.position())
    }

    # 按源字节偏移取连续切片 [start, stop)；越界或倒序返回空串，不收敛。
    micro slice(self, start: usize, stop: usize) -> utf8 {
        let length: usize = self._cursor.source.byte_length()
        if stop < start || stop > length || start > length {
            return ""
        }
        return self._cursor.source.byte_slice(start, stop - start)
    }

    # 消费满足谓词的连续码点，返回消费字节数。
    micro scan_while(mut self, accept: micro(char) -> bool) -> usize {
        let start: usize = self.position()
        let mut running: bool = true
        while running {
            match self._cursor.peek() {
                case Some(ch):
                    if accept(ch) {
                        match self._cursor.advance() {
                            case Some(consumed):
                                ()
                            case None:
                                running = false
                        }
                    }
                    else {
                        running = false
                    }
                case None:
                    running = false
            }
        }
        return self.position() - start
    }

    # 精确匹配字面量；失败时位置与状态不变。
    micro scan_literal(mut self, literal: utf8) -> bool {
        let length: usize = literal.byte_length()
        if length == 0 {
            return true
        }
        let offset: usize = self.position()
        if offset + length > self._cursor.bound_end {
            return false
        }
        let source: utf8 = self._cursor.source
        let mut index: usize = 0
        while index < length {
            if source.byte_at(offset + index) != literal.byte_at(index) {
                return false
            }
            index = index + 1
        }
        let mut consumed: usize = 0
        while consumed < length {
            match self._cursor.advance() {
                case Some(ch):
                    consumed = self.position() - offset
                case None:
                    return false
            }
        }
        return true
    }

    # 标识符原语：首字符满足 start_char，后续满足 continue_char。
    micro scan_identifier(mut self, start_char: micro(char) -> bool, continue_char: micro(char) -> bool) -> Option<Span> {
        let start: usize = self.position()
        match self._cursor.peek() {
            case Some(ch):
                if !start_char(ch) {
                    return None
                }
            case None:
                return None
        }
        match self._cursor.advance() {
            case Some(ch):
                ()
            case None:
                return None
        }
        let consumed: usize = self.scan_while(continue_char)
        return Some(new_span(start, self.position()))
    }

    # 空白原语：一段连续空白 trivia。
    micro scan_space(mut self, is_space: micro(char) -> bool) -> Option<Span> {
        let start: usize = self.position()
        let consumed: usize = self.scan_while(is_space)
        if consumed == 0 {
            return None
        }
        return Some(new_span(start, self.position()))
    }

    # 数字原语：一段连续数字码点（进制/小数扩展归格式包组合）。
    micro scan_digits(mut self, is_digit: micro(char) -> bool) -> Option<Span> {
        let start: usize = self.position()
        let consumed: usize = self.scan_while(is_digit)
        if consumed == 0 {
            return None
        }
        return Some(new_span(start, self.position()))
    }

    # 行注释原语：匹配起始字面量后消费到换行符之前；不吞换行。
    micro scan_line_comment(mut self, opener: utf8) -> Option<Span> {
        let start: usize = self.position()
        if !self.scan_literal(opener) {
            return None
        }
        let mut running: bool = true
        while running {
            match self._cursor.peek() {
                case Some(ch):
                    if ch == '\n' || ch == '\r' {
                        running = false
                    }
                    else {
                        match self._cursor.advance() {
                            case Some(consumed):
                                ()
                            case None:
                                running = false
                        }
                    }
                case None:
                    running = false
            }
        }
        return Some(new_span(start, self.position()))
    }

    # 定界原语：匹配 open 后按同种定界符嵌套计数扫描到对应 close。
    # 未闭合时回溯到起点返回 None。open 与 close 相同按非嵌套处理。
    micro scan_delimited(mut self, opener: utf8, closer: utf8) -> Option<Span> {
        if opener.byte_length() == 0 || closer.byte_length() == 0 {
            return None
        }
        let checkpoint: LexScannerCheckpoint<State> = self.checkpoint()
        let start: usize = self.position()
        if !self.scan_literal(opener) {
            return None
        }
        let mut depth: usize = 1
        while depth > 0 {
            if self._cursor.at_end() {
                self.restore(checkpoint)
                return None
            }
            if self.scan_literal(closer) {
                depth = depth - 1
            }
            else if opener != closer && self.scan_literal(opener) {
                depth = depth + 1
            }
            else {
                match self._cursor.advance() {
                    case Some(consumed):
                        ()
                    case None:
                        self.restore(checkpoint)
                        return None
                }
            }
        }
        return Some(new_span(start, self.position()))
    }
}