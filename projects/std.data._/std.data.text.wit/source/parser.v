namespace std.data.text.wit;

using std.collection.{ArrayList};
using std.data.{DataOutcome, data_outcome_failed, data_outcome_of, data_outcome_partial};
using std.data.text.{DataToken, TextSource, TokenStream, token_stream_significant_tokens};

# WIT 文本解析：词法流 -> WitDocument。按 token 角色读取，词素按 span 从快照切回。
micro wit_text(source: TextSource, token: DataToken<WitTokenKind>) -> utf8 {
    let length: usize = token.span.end - token.span.start
    if length <= 0 { return "" }
    return source.text.byte_slice(token.span.start, length)
}

micro wit_is(source: TextSource, token: DataToken<WitTokenKind>, word: utf8) -> bool {
    return wit_text(source, token) == word
}

micro wit_matching(source: TextSource, tokens: [DataToken<WitTokenKind>], open: usize) -> usize {
    let mut depth: i32 = 0
    let mut index: usize = open
    while index < tokens.length() {
        let text: utf8 = wit_text(source, tokens⁅index⁆)
        if text == "{" { depth = depth + 1 }
        else if text == "}" {
            depth = depth - 1
            if depth <= 0 { return index }
        }
        index = index + 1
    }
    return tokens.length()
}

micro wit_join_until(source: TextSource, tokens: [DataToken<WitTokenKind>], start: usize, stop: usize, terminator: utf8) -> utf8 {
    let mut out: utf8 = ""
    let mut index: usize = start
    while index < stop && index < tokens.length() {
        let text: utf8 = wit_text(source, tokens⁅index⁆)
        if text == terminator { return out }
        if out.length() > 0 { out = out + " " }
        out = out + text
        index = index + 1
    }
    return out
}

micro wit_parse_fields(source: TextSource, tokens: [DataToken<WitTokenKind>], start: usize, stop: usize) -> [WitField] {
    let mut out: ArrayList<WitField> = ArrayList::new(0)
    let mut index: usize = start
    while index < stop && index < tokens.length() {
        if index + 2 < stop && wit_is(source, tokens⁅index + 1⁆, ":") {
            let name: utf8 = wit_text(source, tokens⁅index⁆)
            let type_text: utf8 = wit_join_until(source, tokens, index + 2, stop, ",")
            out.push(WitField { name: name, type_ref: type_text })
            while index < stop && !wit_is(source, tokens⁅index⁆, ",") { index = index + 1 }
        }
        index = index + 1
    }
    return out.to_array()
}

micro wit_parse_cases(source: TextSource, tokens: [DataToken<WitTokenKind>], start: usize, stop: usize) -> [WitCase] {
    let mut out: ArrayList<WitCase> = ArrayList::new(0)
    let mut index: usize = start
    while index < stop && index < tokens.length() {
        let name: utf8 = wit_text(source, tokens⁅index⁆)
        if index + 1 < stop && wit_is(source, tokens⁅index + 1⁆, "(") {
            let close: usize = wit_matching(source, tokens, index + 1)
            out.push(WitCase { name: name, type_ref: wit_join_until(source, tokens, index + 2, close, ")") })
            index = close + 1
            continue
        }
        if index + 1 >= stop || wit_is(source, tokens⁅index + 1⁆, ",") {
            out.push(WitCase { name: name, type_ref: "" })
        }
        index = index + 1
    }
    return out.to_array()
}

micro wit_parse_values(source: TextSource, tokens: [DataToken<WitTokenKind>], start: usize, stop: usize) -> [utf8] {
    let mut out: ArrayList<utf8> = ArrayList::new(0)
    let mut index: usize = start
    while index < stop && index < tokens.length() {
        let text: utf8 = wit_text(source, tokens⁅index⁆)
        if text != "," && text != "}" && text != ")" { out.push(text) }
        index = index + 1
    }
    return out.to_array()
}

micro wit_parse_function(source: TextSource, tokens: [DataToken<WitTokenKind>], name_index: usize, stop: usize) -> WitFunctionDef {
    let name: utf8 = wit_text(source, tokens⁅name_index⁆)
    let mut is_static: bool = false
    let mut is_constructor: bool = false
    let mut parameters: ArrayList<WitParam> = ArrayList::new(0)
    let mut results: ArrayList<WitResult> = ArrayList::new(0)
    let mut index: usize = name_index + 1
    while index < stop && index < tokens.length() {
        let text: utf8 = wit_text(source, tokens⁅index⁆)
        if text == "static" { is_static = true }
        else if text == "constructor" { is_constructor = true }
        else if text == "(" {
            let close: usize = wit_matching(source, tokens, index)
            let mut cursor: usize = index + 1
            while cursor < close && cursor < tokens.length() {
                if cursor + 2 < close && wit_is(source, tokens⁅cursor + 1⁆, ":") {
                    parameters.push(WitParam { name: wit_text(source, tokens⁅cursor⁆), type_ref: wit_join_until(source, tokens, cursor + 2, close, ",") })
                    while cursor < close && !wit_is(source, tokens⁅cursor⁆, ",") { cursor = cursor + 1 }
                }
                cursor = cursor + 1
            }
            index = close + 1
            continue
        } else if text == "->" {
            results.push(WitResult { name: "", type_ref: wit_join_until(source, tokens, index + 1, stop, ";") })
            return WitFunctionDef { name: name, is_static: is_static, is_constructor: is_constructor, parameters: parameters.to_array(), results: results.to_array() }
        }
        index = index + 1
    }
    return WitFunctionDef { name: name, is_static: is_static, is_constructor: is_constructor, parameters: parameters.to_array(), results: results.to_array() }
}

micro wit_parse_interface(source: TextSource, tokens: [DataToken<WitTokenKind>], open: usize, close: usize, name: utf8) -> WitInterfaceDef {
    let mut types: ArrayList<WitTypeDef> = ArrayList::new(0)
    let mut functions: ArrayList<WitFunctionDef> = ArrayList::new(0)
    let mut resources: ArrayList<WitResourceDef> = ArrayList::new(0)
    let mut index: usize = open + 1
    while index < close && index < tokens.length() {
        let head: utf8 = wit_text(source, tokens⁅index⁆)
        if (head == "record" || head == "variant" || head == "enum" || head == "flags") && index + 2 < close {
            let def_name: utf8 = wit_text(source, tokens⁅index + 1⁆)
            if wit_is(source, tokens⁅index + 2⁆, "{") {
                let body_close: usize = wit_matching(source, tokens, index + 2)
                if head == "record" {
                    types.push(Record { value: WitTypeDef { name: def_name, fields: wit_parse_fields(source, tokens, index + 3, body_close) } })
                } else if head == "variant" {
                    types.push(Variant { value: WitTypeDef { name: def_name, cases: wit_parse_cases(source, tokens, index + 3, body_close) } })
                } else if head == "enum" {
                    types.push(Enum { value: WitTypeDef { name: def_name, values: wit_parse_values(source, tokens, index + 3, body_close) } })
                } else {
                    types.push(Flags { value: WitTypeDef { name: def_name, values: wit_parse_values(source, tokens, index + 3, body_close) } })
                }
                index = body_close + 1
                continue
            }
        }
        if head == "type" && index + 1 < close {
            let def_name: utf8 = wit_text(source, tokens⁅index + 1⁆)
            let mut eq: usize = index + 2
            while eq < close && !wit_is(source, tokens⁅eq⁆, "=") { eq = eq + 1 }
            types.push(TypeAlias { value: WitTypeDef { name: def_name, target: wit_join_until(source, tokens, eq + 1, close, ";") } })
            while index < close && !wit_is(source, tokens⁅index⁆, ";") { index = index + 1 }
            index = index + 1
            continue
        }
        if head == "resource" && index + 1 < close {
            let def_name: utf8 = wit_text(source, tokens⁅index + 1⁆)
            types.push(Resource { value: WitTypeDef { name: def_name } })
            resources.push(WitResourceDef { name: def_name })
            index = index + 2
            continue
        }
        if head == "func" && index + 1 < close {
            functions.push(wit_parse_function(source, tokens, index + 1, close))
            index = index + 2
            continue
        }
        if index + 2 < close && wit_is(source, tokens⁅index + 1⁆, ":") && wit_is(source, tokens⁅index + 2⁆, "func") {
            functions.push(wit_parse_function(source, tokens, index, close))
            index = index + 3
            continue
        }
        index = index + 1
    }
    return WitInterfaceDef { name: name, types: types.to_array(), functions: functions.to_array(), resources: resources.to_array() }
}

micro wit_parse_world(source: TextSource, tokens: [DataToken<WitTokenKind>], open: usize, close: usize, name: utf8) -> WitWorldDef {
    let mut imports: ArrayList<WitWorldItem> = ArrayList::new(0)
    let mut exports: ArrayList<WitWorldItem> = ArrayList::new(0)
    let mut index: usize = open + 1
    while index < close && index < tokens.length() {
        let head: utf8 = wit_text(source, tokens⁅index⁆)
        if head == "import" || head == "export" {
            let item_name: utf8 = if index + 1 < close { wit_text(source, tokens⁅index + 1⁆) } else { "" }
            let mut target: utf8 = ""
            let mut cursor: usize = index + 2
            while cursor < close && !wit_is(source, tokens⁅cursor⁆, ";") {
                if wit_is(source, tokens⁅cursor⁆, ":") {
                    target = wit_join_until(source, tokens, cursor + 1, close, ";")
                    break
                }
                cursor = cursor + 1
            }
            if head == "import" { imports.push(WitWorldItem { name: item_name, target: target }) }
            else { exports.push(WitWorldItem { name: item_name, target: target }) }
            while index < close && !wit_is(source, tokens⁅index⁆, ";") { index = index + 1 }
        }
        index = index + 1
    }
    return WitWorldDef { name: name, imports: imports.to_array(), exports: exports.to_array() }
}

micro wit_parse_tokens(source: TextSource, stream: TokenStream<WitTokenKind>) -> DataOutcome<WitDocument> {
    let tokens: [DataToken<WitTokenKind>] = token_stream_significant_tokens(stream)
    let mut package_name: utf8 = ""
    let mut definitions: ArrayList<WitDefinition> = ArrayList::new(0)
    let mut index: usize = 0
    while index < tokens.length() {
        let head: utf8 = wit_text(source, tokens⁅index⁆)
        if head == "package" {
            package_name = wit_join_until(source, tokens, index + 1, tokens.length(), ";")
            while index < tokens.length() && !wit_is(source, tokens⁅index⁆, ";") { index = index + 1 }
            index = index + 1
            continue
        }
        if (head == "interface" || head == "world") && index + 2 < tokens.length() {
            let item_name: utf8 = wit_text(source, tokens⁅index + 1⁆)
            let mut brace: usize = index + 2
            while brace < tokens.length() && !wit_is(source, tokens⁅brace⁆, "{") { brace = brace + 1 }
            if brace < tokens.length() {
                let close: usize = wit_matching(source, tokens, brace)
                if head == "interface" { definitions.push(Interface { value: wit_parse_interface(source, tokens, brace, close, item_name) }) }
                else { definitions.push(World { value: wit_parse_world(source, tokens, brace, close, item_name) }) }
                index = close + 1
                continue
            }
        }
        if head == "use" || head == "include" {
            let path_text: utf8 = wit_join_until(source, tokens, index + 1, tokens.length(), ";")
            if head == "use" { definitions.push(Use { value: WitUseDef { path: path_text, alias: "" } }) }
            else { definitions.push(Include { value: WitIncludeDef { path: path_text } }) }
            while index < tokens.length() && !wit_is(source, tokens⁅index⁆, ";") { index = index + 1 }
            index = index + 1
            continue
        }
        return data_outcome_failed::<WitDocument>([new_wit_diagnostic("unexpected WIT top-level token", tokens⁅index⁆.span.start, tokens⁅index⁆.span.end)])
    }
    return data_outcome_of::<WitDocument>(WitDocument { package: package_name, definitions: definitions.to_array() })
}

micro parse_wit_document(source: TextSource) -> DataOutcome<WitDocument> {
    match lex_wit(source) {
        case Fine(stream):
            return wit_parse_tokens(source, stream)
        case Partial(stream, diagnostics):
            match wit_parse_tokens(source, stream) {
                case Fine(value):
                    return data_outcome_partial::<WitDocument>(value, diagnostics)
                case Partial(value, inner):
                    return data_outcome_partial::<WitDocument>(value, diagnostics)
                case Failed(payload):
                    return data_outcome_failed::<WitDocument>(diagnostics)
            }
        case Failed(payload):
            return data_outcome_failed::<WitDocument>(payload.diagnostics)
    }
}