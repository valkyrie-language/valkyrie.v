namespace std.data.text.dejavu;

using std.collection.{ArrayList};
using std.data.{DataOutcome, data_outcome_failed, data_outcome_of, data_outcome_partial};
using std.data.text.{DataToken, TextSource, TokenStream, token_stream_significant_tokens};
using std.diagnostic.{Diagnostic, new_span};

# dejavu 模板解析：文本/注释/代码标签按显著 token 区段提取，
# 表达式进入统一表达式表；未闭合标签产生结构化诊断。

micro template_text(source: TextSource, token: DataToken<TemplateTokenKind>) -> utf8 {
    let length: usize = token.span.end - token.span.start
    if length <= 0 { return "" }
    return source.text.byte_slice(token.span.start, length)
}

micro template_find_close(source: TextSource, tokens: [DataToken<TemplateTokenKind>], start: usize, stop: usize) -> usize {
    let mut index: usize = start
    while index < stop && index < tokens.length() {
        match tokens⁅index⁆.kind {
            case CodeClose(_):
                return index
            else:
                index = index + 1
        }
    }
    return stop
}

micro template_tag_keyword(source: TextSource, tokens: [DataToken<TemplateTokenKind>], start: usize, stop: usize) -> utf8 {
    if start >= stop || start >= tokens.length() { return "" }
    let text: utf8 = template_text(source, tokens⁅start⁆)
    if text == "if" || text == "else" || text == "end" || text == "loop" || text == "in"
        || text == "break" || text == "continue" || text == "is" || text == "not"
        || text == "extends" || text == "block" || text == "super" || text == "include"
        || text == "with" || text == "only" || text == "without" || text == "context"
        || text == "partial" || text == "macro" || text == "call" || text == "from"
        || text == "import" || text == "as" {
        return text
    }
    return "expression"
}

micro template_join(source: TextSource, tokens: [DataToken<TemplateTokenKind>], start: usize, stop: usize) -> utf8 {
    let mut out: utf8 = ""
    let mut index: usize = start
    while index < stop && index < tokens.length() {
        out = out + template_text(source, tokens⁅index⁆)
        index = index + 1
    }
    return out
}

micro dejavu_parse_tokens(source: TextSource, stream: TokenStream<TemplateTokenKind>) -> DataOutcome<TemplateDocument> {
    let tokens: [DataToken<TemplateTokenKind>] = token_stream_significant_tokens(stream)
    let mut body: ArrayList<TemplateSegment> = ArrayList::new(0)
    let mut expressions: ArrayList<TemplateExpression> = ArrayList::new(0)
    let mut diagnostics: ArrayList<Diagnostic> = ArrayList::new(0)
    let mut index: usize = 0
    while index < tokens.length() {
        let token: DataToken<TemplateTokenKind> = tokens⁅index⁆
        match token.kind {
            case Text:
                body.push(TemplateSegment { kind: Text, value: template_text(source, token), expression: 0, span: token.span })
                index = index + 1
            case Trimmed:
                body.push(TemplateSegment { kind: Text, value: template_text(source, token), expression: 0, span: token.span })
                index = index + 1
            case Comment:
                body.push(TemplateSegment { kind: Comment, value: template_text(source, token), expression: 0, span: token.span })
                index = index + 1
            case CodeOpen(_):
                let close: usize = template_find_close(source, tokens, index + 1, tokens.length())
                if close >= tokens.length() {
                    diagnostics.push(new_dejavu_diagnostic("unclosed dejavu code tag", token.span.start, token.span.end))
                    body.push(TemplateSegment { kind: Missing, value: "unclosed_code_tag", expression: 0, span: token.span })
                    index = tokens.length()
                    continue
                }
                let keyword: utf8 = template_tag_keyword(source, tokens, index + 1, close)
                let code_text: utf8 = template_join(source, tokens, index + 1, close)
                let tag_span = new_span(token.span.start, tokens⁅close⁆.span.end)
                if keyword == "expression" {
                    let expression_index: usize = expressions.length()
                    let expression_text: utf8 = if index + 1 < close { template_text(source, tokens⁅index + 1⁆) } else { "" }
                    let kind: TemplateExpressionKind = if expression_text.starts_with(r'"') || expression_text.starts_with("'") || expression_text.starts_with("0") || expression_text.starts_with("1") || expression_text.starts_with("2") || expression_text.starts_with("3") || expression_text.starts_with("4") || expression_text.starts_with("5") || expression_text.starts_with("6") || expression_text.starts_with("7") || expression_text.starts_with("8") || expression_text.starts_with("9") {
                        Literal
                    } else if close > index + 2 {
                        Binary
                    } else {
                        Name
                    }
                    expressions.push(TemplateExpression { text: code_text, kind: kind, span: tag_span })
                    body.push(TemplateSegment { kind: Expression, value: "", expression: expression_index, span: tag_span })
                } else {
                    body.push(TemplateSegment { kind: CodeTag, value: code_text, expression: 0, span: tag_span })
                }
                index = close + 1
            case CodeClose(_):
                diagnostics.push(new_dejavu_diagnostic("unmatched dejavu code close", token.span.start, token.span.end))
                body.push(TemplateSegment { kind: Missing, value: "unmatched_code_close", expression: 0, span: token.span })
                index = index + 1
            else:
                diagnostics.push(new_dejavu_diagnostic("unexpected dejavu token outside code tag", token.span.start, token.span.end))
                index = index + 1
        }
    }
    let document: TemplateDocument = TemplateDocument {
        body: body.to_array(),
        expressions: expressions.to_array(),
        diagnostics: diagnostics.to_array()
    }
    if document.diagnostics.length() > 0 {
        return data_outcome_partial::<TemplateDocument>(document, document.diagnostics)
    }
    return data_outcome_of::<TemplateDocument>(document)
}

micro parse_dejavu_document(source: TextSource) -> DataOutcome<TemplateDocument> {
    match lex_dejavu(source) {
        case Fine(stream):
            return dejavu_parse_tokens(source, stream)
        case Partial(stream, diagnostics):
            match dejavu_parse_tokens(source, stream) {
                case Fine(value):
                    return data_outcome_partial::<TemplateDocument>(value, diagnostics)
                case Partial(value, inner):
                    return data_outcome_partial::<TemplateDocument>(value, diagnostics)
                case Failed(payload):
                    return data_outcome_failed::<TemplateDocument>(diagnostics)
            }
        case Failed(payload):
            return data_outcome_failed::<TemplateDocument>(payload.diagnostics)
    }
}
