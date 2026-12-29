namespace std.data.text.wat;

using std.collection.{ArrayList};
using std.data.{DataOutcome, data_outcome_failed, data_outcome_of, data_outcome_partial};
using std.data.text.{DataToken, TextSource, TokenStream, token_stream_significant_tokens};
using std.diagnostic.{Diagnostic};
using std.text.{utf8};
using std.types.{Option, Some, None};

# WAT 文本结构解析：基于公共词法流构造 WatModule；不保留旧 token 扫描壳。
# 语法树以 token 区段为界，词素直接按 span 从 TextSource 切回。

micro wat_source_text(source: TextSource, token: DataToken<WatTokenKind>) -> utf8 {
    let length: usize = token.span.end - token.span.start
    if length <= 0 {
        return ""
    }
    return source.text.byte_slice(token.span.start, length)
}

micro wat_text_is(source: TextSource, token: DataToken<WatTokenKind>, spelling: utf8) -> bool {
    return wat_source_text(source, token) == spelling
}

micro wat_u32(text: utf8) -> u32 {
    let mut value: u32 = 0
    let mut index: usize = 0
    while index < text.byte_length() {
        let byte: u8 = text.byte_at(index)
        if byte < 48 || byte > 57 {
            return value
        }
        value = value * 10 + (byte - 48) as u32
        index = index + 1
    }
    return value
}

micro wat_string_content(raw: utf8) -> utf8 {
    let length: usize = raw.byte_length()
    if length >= 2 {
        return raw.byte_slice(1, length - 2)
    }
    return raw
}

micro wat_matching_paren(source: TextSource, tokens: [DataToken<WatTokenKind>], open: usize) -> usize {
    let mut depth: i32 = 0
    let mut index: usize = open
    while index < tokens.length() {
        let text: utf8 = wat_source_text(source, tokens⁅index⁆)
        if text == "(" {
            depth = depth + 1
        } else if text == ")" {
            depth = depth - 1
            if depth <= 0 {
                return index
            }
        }
        index = index + 1
    }
    return tokens.length()
}

micro wat_find_next_kw(source: TextSource, tokens: [DataToken<WatTokenKind>], start: usize, stop: usize, word: utf8) -> i32 {
    let mut index: usize = start
    while index < stop && index < tokens.length() {
        if wat_source_text(source, tokens⁅index⁆) == word {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro wat_collect_subforms(source: TextSource, tokens: [DataToken<WatTokenKind>], start: usize, stop: usize) -> [WatParameter] {
    let mut out: ArrayList<WatParameter> = ArrayList::new(0)
    let mut index: usize = start
    while index < stop && index < tokens.length() {
        if wat_text_is(source, tokens⁅index⁆, "(") && index + 1 < tokens.length() && wat_text_is(source, tokens⁅index + 1⁆, "param") {
            let close: usize = wat_matching_paren(source, tokens, index)
            let mut name: utf8 = ""
            let mut value_type: utf8 = ""
            let mut cursor: usize = index + 2
            while cursor < close && cursor < tokens.length() {
                let text: utf8 = wat_source_text(source, tokens⁅cursor⁆)
                if text == "(param" {
                } else if text == ")" {
                } else if text == "$" || text.starts_with("$") {
                    name = text
                } else if value_type == "" && (text == "i32" || text == "i64" || text == "f32" || text == "f64" || text == "funcref") {
                    value_type = text
                }
                cursor = cursor + 1
            }
            out.push(WatParameter { name: name, value_type: value_type })
            index = close + 1
        } else {
            index = index + 1
        }
    }
    return out.to_array()
}

micro wat_collect_results(source: TextSource, tokens: [DataToken<WatTokenKind>], start: usize, stop: usize) -> [utf8] {
    let mut out: ArrayList<utf8> = ArrayList::new(0)
    let mut index: usize = start
    while index < stop && index < tokens.length() {
        if wat_text_is(source, tokens⁅index⁆, "(") && index + 1 < tokens.length() && wat_text_is(source, tokens⁅index + 1⁆, "result") {
            let close: usize = wat_matching_paren(source, tokens, index)
            let mut cursor: usize = index + 2
            while cursor < close && cursor < tokens.length() {
                let text: utf8 = wat_source_text(source, tokens⁅cursor⁆)
                if text != ")" && text != "result" {
                    out.push(text)
                }
                cursor = cursor + 1
            }
            index = close + 1
        } else {
            index = index + 1
        }
    }
    return out.to_array()
}

micro wat_parse_function(source: TextSource, tokens: [DataToken<WatTokenKind>], open: usize, close: usize) -> WatFunction {
    let mut name: utf8 = ""
    let mut cursor: usize = open + 1
    if cursor < close && wat_source_text(source, tokens⁅cursor⁆).starts_with("$") {
        name = wat_source_text(source, tokens⁅cursor⁆)
        cursor = cursor + 1
    }
    let parameters: [WatParameter] = wat_collect_subforms(source, tokens, cursor, close)
    let results: [utf8] = wat_collect_results(source, tokens, cursor, close)
    let mut local_list: ArrayList<WatLocal> = ArrayList::new(0)
    let mut instructions: ArrayList<WatInstruction> = ArrayList::new(0)
    let mut scan: usize = cursor
    while scan < close && scan < tokens.length() {
        let text: utf8 = wat_source_text(source, tokens⁅scan⁆)
        if text == "(" && scan + 1 < close && wat_text_is(source, tokens⁅scan + 1⁆, "local") {
            let local_end: usize = wat_matching_paren(source, tokens, scan)
            let mut local_name: utf8 = ""
            let mut local_type: utf8 = ""
            let mut i: usize = scan + 2
            while i < local_end && i < tokens.length() {
                let part: utf8 = wat_source_text(source, tokens⁅i⁆)
                if part.starts_with("$") {
                    local_name = part
                } else if part != ")" && part != "local" {
                    local_type = part
                }
                i = i + 1
            }
            local_list.push(WatLocal { name: local_name, value_type: local_type })
            scan = local_end + 1
            continue
        }
        if tokens⁅scan⁆.kind == Opcode {
            instructions.push(Generic { value: WatGenericInstruction { opcode: text, operands: [] } })
        }
        scan = scan + 1
    }
    return WatFunction {
        name: name,
        parameters: parameters,
        results: results,
        locals: local_list.to_array(),
        instructions: instructions.to_array(),
        export_name: "",
        import_module: "",
        import_name: ""
    }
}

micro wat_parse_top(source: TextSource, tokens: [DataToken<WatTokenKind>], open: usize, close: usize, module: WatModule) -> WatModule {
    if open + 1 >= close {
        return module
    }
    let head: utf8 = wat_source_text(source, tokens⁅open + 1⁆)
    let mut result: WatModule = module
    if head == "func" {
        let function_def: WatFunction = wat_parse_function(source, tokens, open, close)
        let mut list: ArrayList<WatFunction> = ArrayList::new(result.functions.length() + 1)
        let mut index: usize = 0
        while index < result.functions.length() {
            list.push(result.functions⁅index⁆)
            index = index + 1
        }
        list.push(function_def)
        result = WatModule {
            name: result.name,
            imports: result.imports,
            exports: result.exports,
            functions: list.to_array(),
            memories: result.memories,
            tables: result.tables,
            globals: result.globals,
            data_segments: result.data_segments,
            type_definitions: result.type_definitions,
            elem_segments: result.elem_segments,
            start_function: result.start_function
        }
        return result
    }
    if head == "memory" {
        let mut name: utf8 = ""
        let mut initial: u32 = 0
        let mut maximum: u32 = 0
        let mut cursor: usize = open + 2
        while cursor < close {
            let text: utf8 = wat_source_text(source, tokens⁅cursor⁆)
            if text.starts_with("$") {
                name = text
            } else if text != ")" {
                if initial == 0 {
                    initial = wat_u32(text)
                } else if maximum == 0 {
                    maximum = wat_u32(text)
                }
            }
            cursor = cursor + 1
        }
        let mut list: ArrayList<WatMemory> = ArrayList::new(result.memories.length() + 1)
        let mut index: usize = 0
        while index < result.memories.length() {
            list.push(result.memories⁅index⁆)
            index = index + 1
        }
        list.push(WatMemory { name: name, initial_pages: initial, max_pages: maximum })
        result = WatModule {
            name: result.name,
            imports: result.imports,
            exports: result.exports,
            functions: result.functions,
            memories: list.to_array(),
            tables: result.tables,
            globals: result.globals,
            data_segments: result.data_segments,
            type_definitions: result.type_definitions,
            elem_segments: result.elem_segments,
            start_function: result.start_function
        }
        return result
    }
    if head == "export" {
        let mut export_name: utf8 = ""
        let mut kind: utf8 = ""
        let mut target_index: u32 = 0
        let mut cursor: usize = open + 2
        while cursor < close {
            let text: utf8 = wat_source_text(source, tokens⁅cursor⁆)
            if text.starts_with(r'"') && export_name == "" {
                export_name = wat_string_content(text)
            } else if text == "func" || text == "memory" || text == "table" || text == "global" {
                kind = text
                if cursor + 1 < close {
                    target_index = wat_u32(wat_source_text(source, tokens⁅cursor + 1⁆))
                }
            }
            cursor = cursor + 1
        }
        let mut list: ArrayList<WatExport> = ArrayList::new(result.exports.length() + 1)
        let mut index: usize = 0
        while index < result.exports.length() {
            list.push(result.exports⁅index⁆)
            index = index + 1
        }
        list.push(WatExport { name: export_name, kind: kind, index: target_index })
        result = WatModule {
            name: result.name,
            imports: result.imports,
            exports: list.to_array(),
            functions: result.functions,
            memories: result.memories,
            tables: result.tables,
            globals: result.globals,
            data_segments: result.data_segments,
            type_definitions: result.type_definitions,
            elem_segments: result.elem_segments,
            start_function: result.start_function
        }
        return result
    }
    if head == "start" {
        let mut start_name: utf8 = ""
        if open + 2 < close {
            start_name = wat_source_text(source, tokens⁅open + 2⁆)
        }
        return WatModule {
            name: result.name,
            imports: result.imports,
            exports: result.exports,
            functions: result.functions,
            memories: result.memories,
            tables: result.tables,
            globals: result.globals,
            data_segments: result.data_segments,
            type_definitions: result.type_definitions,
            elem_segments: result.elem_segments,
            start_function: start_name
        }
    }
    if head == "type" {
        let mut params: [utf8] = []
        let mut results: [utf8] = []
        let mut cursor: usize = open + 2
        while cursor < close {
            if wat_text_is(source, tokens⁅cursor⁆, "(") && cursor + 1 < close && wat_text_is(source, tokens⁅cursor + 1⁆, "func") {
                let func_end: usize = wat_matching_paren(source, tokens, cursor)
                let collected_params: [WatParameter] = wat_collect_subforms(source, tokens, cursor, func_end)
                let params_builder: ArrayList<utf8> = ArrayList::new(collected_params.length())
                let mut pindex: usize = 0
                while pindex < collected_params.length() {
                    params_builder.push(collected_params⁅pindex⁆.value_type)
                    pindex = pindex + 1
                }
                params = params_builder.to_array()
                results = wat_collect_results(source, tokens, cursor, func_end)
            }
            cursor = cursor + 1
        }
        let mut list: ArrayList<WatTypeDefinition> = ArrayList::new(result.type_definitions.length() + 1)
        let mut index: usize = 0
        while index < result.type_definitions.length() {
            list.push(result.type_definitions⁅index⁆)
            index = index + 1
        }
        list.push(WatTypeDefinition { parameters: params, results: results })
        result = WatModule {
            name: result.name,
            imports: result.imports,
            exports: result.exports,
            functions: result.functions,
            memories: result.memories,
            tables: result.tables,
            globals: result.globals,
            data_segments: result.data_segments,
            type_definitions: list.to_array(),
            elem_segments: result.elem_segments,
            start_function: result.start_function
        }
        return result
    }
    return result
}

micro wat_parse_tokens(source: TextSource, stream: TokenStream<WatTokenKind>) -> DataOutcome<WatModule> {
    let tokens: [DataToken<WatTokenKind>] = token_stream_significant_tokens(stream)
    let mut module: WatModule = WatModule {
        name: "", imports: [], exports: [], functions: [], memories: [], tables: [],
        globals: [], data_segments: [], type_definitions: [], elem_segments: [], start_function: ""
    }
    let mut index: usize = 0
    while index < tokens.length() {
        let text: utf8 = wat_source_text(source, tokens⁅index⁆)
        if text == "(" && index + 1 < tokens.length() && wat_text_is(source, tokens⁅index + 1⁆, "module") {
            let close: usize = wat_matching_paren(source, tokens, index)
            if index + 2 < tokens.length() && wat_source_text(source, tokens⁅index + 2⁆).starts_with("$") {
                module = WatModule {
                    name: wat_source_text(source, tokens⁅index + 2⁆),
                    imports: module.imports,
                    exports: module.exports,
                    functions: module.functions,
                    memories: module.memories,
                    tables: module.tables,
                    globals: module.globals,
                    data_segments: module.data_segments,
                    type_definitions: module.type_definitions,
                    elem_segments: module.elem_segments,
                    start_function: module.start_function
                }
            }
            let mut cursor: usize = index + 2
            while cursor < close {
                if wat_text_is(source, tokens⁅cursor⁆, "(") {
                    let form_end: usize = wat_matching_paren(source, tokens, cursor)
                    module = wat_parse_top(source, tokens, cursor, form_end, module)
                    cursor = form_end + 1
                } else {
                    cursor = cursor + 1
                }
            }
            return data_outcome_of::<WatModule>(module)
        }
        index = index + 1
    }
    return data_outcome_failed::<WatModule>([new_wat_diagnostic("missing module form", 0, source.byte_length)])
}

micro parse_wat_document(source: TextSource) -> DataOutcome<WatModule> {
    match lex_wat(source) {
        case Fine(stream):
            return wat_parse_tokens(source, stream)
        case Partial(stream, diagnostics):
            match wat_parse_tokens(source, stream) {
                case Fine(value):
                    return data_outcome_partial::<WatModule>(value, diagnostics)
                case Partial(value, inner):
                    return data_outcome_partial::<WatModule>(value, diagnostics)
                case Failed(payload):
                    return data_outcome_failed::<WatModule>(diagnostics)
            }
        case Failed(payload):
            return data_outcome_failed::<WatModule>(payload.diagnostics)
    }
}
