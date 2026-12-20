namespace std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.text::{Utf8Builder};
using std.data.parser::{ParseToken};

# 字符串插值脱糖：把 `"前缀{表达式}后缀"` 改写为文本段与
# `表达式.display()` 调用经 `++` 左结合连接，匹配 Rust 种子的语言合同。
# `\{` / `\}` 仍表示字面花括号，不触发插值。

micro val_shift_tokens(tokens: [ValToken], offset: usize) -> [ValToken] {
    let mut result: ArrayList<ValToken> = ArrayList::new(tokens.length())
    let mut index: usize = 0
    while index < tokens.length() {
        let token: ValToken = tokens⁅index⁆
        result.push(ValToken {
            kind: token.kind,
            text: token.text,
            span: ValkyrieSpan {
                start: token.span.start + offset,
                stop: token.span.stop + offset
            },
            line: token.line,
            column: token.column
        })
        index = index + 1
    }
    return result.to_array()
}

imply ValkyrieParser {
    micro parse_interpolation_expression(mut self, start_pos: usize, stop_pos: usize, fallback_span: ValkyrieSpan) -> i32 {
        let substring: utf8 = self._source.slice(start_pos, stop_pos - start_pos)
        let lex_result: ValkyrieParseResult<[ValToken]> = lex_valkyrie(substring)
        let sub_tokens: [ValToken] = match lex_result {
            case Fine(tokens):
                tokens
            case Fail(diagnostic):
                let synthetic: ValToken = ValToken {
                    kind: Symbol,
                    text: "",
                    span: fallback_span,
                    line: 1,
                    column: 1
                }
                self.fail_with_arguments(synthetic, diagnostic.code, diagnostic.arguments)
                return -1
        }
        let shifted: [ValToken] = val_shift_tokens(sub_tokens, start_pos)
        let saved_tokens: [ValToken] = self._tokens
        let saved_cursor: usize = self._cursor
        let saved_parse_tokens: [ParseToken] = self._parse_tokens
        self._tokens = shifted
        self._cursor = 0
        self._parse_tokens = val_parse_tokens(shifted)
        let expr: i32 = self.parse_expression(1)
        let failed: bool = self._failed
        let leftover: bool = !failed && !self.at_end()
        self._tokens = saved_tokens
        self._cursor = saved_cursor
        self._parse_tokens = saved_parse_tokens
        if failed {
            return -1
        }
        if leftover {
            let synthetic: ValToken = ValToken {
                kind: Symbol,
                text: "",
                span: fallback_span,
                line: 1,
                column: 1
            }
            self.fail_with_arguments(synthetic, "VAL_PARSE_EXPRESSION_EXPECTED", [])
            return -1
        }
        return expr
    }

    micro parse_text_expression(mut self, tok: ValToken) -> i32 {
        let chars: [char] = val_lex_cursor_new(self._source).chars
        let start: usize = tok.span.start
        let stop: usize = tok.span.stop
        if start >= chars.length() || stop < start + 2 as usize
            || chars⁅start⁆ != '''"''' || chars⁅stop - 1⁆ != '''"''' {
            return self.push_expression(StringLiteral { value: tok.text }, tok.span)
        }
        let inner_start: usize = start + 1 as usize
        let inner_stop: usize = stop - 1 as usize
        let mut segments: ArrayList<i32> = ArrayList::new(0)
        let mut builder: Utf8Builder = Utf8Builder::new(16)
        let mut has_interpolation: bool = false
        let nl: char = '\n'
        let cr: char = '\r'
        let tab: char = '\t'
        let open_brace: char = '{'
        let close_brace: char = '}'
        let mut index: usize = inner_start
        while index < inner_stop && !self._failed {
            let ch: char = chars⁅index⁆
            if ch == '\\' {
                if index + 1 < inner_stop {
                    let esc: char = chars⁅index + 1⁆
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
                    index = index + 2
                }
                else {
                    builder.append(ch)
                    index = index + 1
                }
            }
            else if ch == '{' {
                if index + 1 < inner_stop && chars⁅index + 1⁆ == '}' {
                    # 空花括号是格式化模板等场景的字面文本，不视为插值占位符。
                    builder.append(open_brace)
                    builder.append(close_brace)
                    index = index + 2
                    continue
                }
                let mut depth: i32 = 1
                let mut cursor: usize = index + 1
                let mut close_index: i32 = -1
                while cursor < inner_stop && depth > 0 {
                    let current: char = chars⁅cursor⁆
                    if current == '''"''' || current == '\'' {
                        let quote: char = current
                        cursor = cursor + 1
                        let mut closed: bool = false
                        while cursor < inner_stop && !closed {
                            let nested: char = chars⁅cursor⁆
                            if nested == '\\' {
                                cursor = cursor + 2
                            }
                            else if nested == quote {
                                closed = true
                                cursor = cursor + 1
                            }
                            else {
                                cursor = cursor + 1
                            }
                        }
                    }
                    else if current == '{' {
                        depth = depth + 1
                        cursor = cursor + 1
                    }
                    else if current == '}' {
                        depth = depth - 1
                        if depth == 0 {
                            close_index = cursor as i32
                        }
                        cursor = cursor + 1
                    }
                    else {
                        cursor = cursor + 1
                    }
                }
                if close_index < 0 {
                    self.fail_with_arguments(tok, "VAL_PARSE_EXPRESSION_EXPECTED", [])
                    return -1
                }
                if !builder.is_empty() {
                    let text: utf8 = builder.build()
                    let text_expr: i32 = self.push_expression(StringLiteral { value: text }, tok.span)
                    segments.push(text_expr)
                    builder = Utf8Builder::new(16)
                }
                let expr_id: i32 = self.parse_interpolation_expression(
                    index + 1 as usize,
                    close_index as usize,
                    tok.span)
                if self._failed {
                    return -1
                }
                let expr_span: ValkyrieSpan = self.expression_span(expr_id)
                let field_expr: i32 = self.push_expression(Field { object: expr_id, field: "display" }, expr_span)
                let call_expr: i32 = self.push_expression(Call { callee: field_expr, arguments: [] }, expr_span)
                segments.push(call_expr)
                has_interpolation = true
                index = close_index as usize + 1
            }
            else {
                builder.append(ch)
                index = index + 1
            }
        }
        if self._failed {
            return -1
        }
        if !has_interpolation {
            return self.push_expression(StringLiteral { value: tok.text }, tok.span)
        }
        if !builder.is_empty() {
            let tail: utf8 = builder.build()
            let tail_expr: i32 = self.push_expression(StringLiteral { value: tail }, tok.span)
            segments.push(tail_expr)
        }
        if segments.length() == 0 as usize {
            return self.push_expression(StringLiteral { value: "" }, tok.span)
        }
        let mut result: i32 = segments⁅0⁆
        let mut segment_index: usize = 1
        while segment_index < segments.length() {
            let right: i32 = segments⁅segment_index⁆
            result = self.push_expression(Binary { op: Concat, left: result, right: right }, tok.span)
            segment_index = segment_index + 1
        }
        return result
    }
}
