namespace std.data.text.msil;

using std.collection.{ArrayList};
using std.data.{DataOutcome, data_outcome_failed, data_outcome_of, data_outcome_partial};
using std.data.text.{DataToken, TextSource, TokenStream, token_stream_significant_tokens};

# MSIL 文本解析：词法流 -> MsilAssembly。声明与成员按 token 角色抽取，
# 不保留旧 token 扫描/字符串拼装 builder。

micro msil_text(source: TextSource, token: DataToken<MsilTokenKind>) -> utf8 {
    let length: usize = token.span.end - token.span.start
    if length <= 0 { return "" }
    return source.text.byte_slice(token.span.start, length)
}

micro msil_is(source: TextSource, token: DataToken<MsilTokenKind>, word: utf8) -> bool {
    return msil_text(source, token) == word
}

micro msil_matching(source: TextSource, tokens: [DataToken<MsilTokenKind>], open: usize) -> usize {
    let mut depth: i32 = 0
    let mut index: usize = open
    while index < tokens.length() {
        let text: utf8 = msil_text(source, tokens⁅index⁆)
        if text == "{" { depth = depth + 1 }
        else if text == "}" {
            depth = depth - 1
            if depth <= 0 { return index }
        }
        index = index + 1
    }
    return tokens.length()
}

micro msil_parse_u32(text: utf8) -> u32 {
    let mut value: u32 = 0
    let mut index: usize = 0
    while index < text.byte_length() {
        let byte: u8 = text.byte_at(index)
        if byte < 48 || byte > 57 { return value }
        value = value * 10 + (byte - 48) as u32
        index = index + 1
    }
    return value
}

micro msil_text_until_line(source: TextSource, tokens: [DataToken<MsilTokenKind>], start: usize, stop: usize) -> utf8 {
    let mut out: utf8 = ""
    let mut index: usize = start
    while index < stop && index < tokens.length() {
        let text: utf8 = msil_text(source, tokens⁅index⁆)
        if text == "}" || text == "{" { return out }
        if out.length() > 0 { out = out + " " }
        out = out + text
        index = index + 1
    }
    return out
}

micro msil_parse_method(source: TextSource, tokens: [DataToken<MsilTokenKind>], open: usize, close: usize) -> MsilMethodDef {
    let mut name: utf8 = ""
    let mut modifiers: ArrayList<utf8> = ArrayList::new(0)
    let mut return_type: utf8 = ""
    let mut parameters: ArrayList<MsilMethodParam> = ArrayList::new(0)
    let mut cursor: usize = open + 1
    let mut body_open: usize = close
    let mut body_close: usize = close
    while cursor < close && cursor < tokens.length() {
        let text: utf8 = msil_text(source, tokens⁅cursor⁆)
        if text == "{" {
            body_open = cursor
            body_close = msil_matching(source, tokens, cursor)
            break
        }
        if text == "(" {
            let param_close: usize = msil_matching(source, tokens, cursor)
            let mut p: usize = cursor + 1
            while p < param_close && p < tokens.length() {
                if msil_text(source, tokens⁅p⁆) == ")" { break }
                let first: utf8 = msil_text(source, tokens⁅p⁆)
                if p + 1 < param_close {
                    let second: utf8 = msil_text(source, tokens⁅p + 1⁆)
                    if second != ")" && second != "," {
                        parameters.push(MsilMethodParam { name: first, param_type: second, attrs: [] })
                        p = p + 2
                    } else {
                        parameters.push(MsilMethodParam { name: "", param_type: first, attrs: [] })
                        p = p + 1
                    }
                } else {
                    p = p + 1
                }
                if p < param_close && msil_text(source, tokens⁅p⁆) == "," { p = p + 1 }
            }
            cursor = param_close + 1
            continue
        }
        if text == "public" || text == "private" || text == "family" || text == "assembly" || text == "static" || text == "virtual" || text == "abstract" || text == "hidebysig" || text == "instance" || text == "newslot" || text == "final" || text == "specialname" {
            modifiers.push(text)
        } else if text != "cil" && text != "managed" && text != "beforefieldinit" {
            if name == "" && cursor + 1 < close && msil_text(source, tokens⁅cursor + 1⁆) == "(" {
                name = text
            } else if return_type == "" && text != "(" {
                return_type = text
            }
        }
        cursor = cursor + 1
    }
    let mut instructions: ArrayList<MsilInstruction> = ArrayList::new(0)
    let mut has_body: bool = false
    if body_open < close && body_close <= tokens.length() {
        has_body = true
        let mut i: usize = body_open + 1
        while i < body_close && i < tokens.length() {
            let text: utf8 = msil_text(source, tokens⁅i⁆)
            if tokens⁅i⁆.kind == Opcode {
                let operand: utf8 = if i + 1 < body_close { msil_text(source, tokens⁅i + 1⁆) } else { "" }
                instructions.push(Instr { value: MsilInstr { opcode: text, operand: operand } })
                if operand != "" && operand != "}" { i = i + 1 }
            } else if tokens⁅i⁆.kind == IllLabel {
                instructions.push(Label { value: MsilLabel { name: text } })
            }
            i = i + 1
        }
    }
    return MsilMethodDef {
        name: name,
        modifiers: modifiers.to_array(),
        return_type: return_type,
        parameters: parameters.to_array(),
        call_conv: "",
        impl_attrs: [],
        body: MsilMethodBody {
            has_body: has_body,
            max_stack: 0,
            init_locals: false,
            locals: [],
            instructions: instructions.to_array(),
            exception_clauses: []
        },
        custom_attrs: [],
        pinvoke_info: MsilPInvokeInfo { dll_name: "", entry_point: "", attrs: [] },
        overrides: []
    }
}

micro msil_parse_field(source: TextSource, tokens: [DataToken<MsilTokenKind>], open: usize, close: usize) -> MsilFieldDef {
    let mut modifiers: ArrayList<utf8> = ArrayList::new(0)
    let mut field_name: utf8 = ""
    let mut field_type: utf8 = ""
    let mut index: usize = open + 2
    while index < close && index < tokens.length() {
        let text: utf8 = msil_text(source, tokens⁅index⁆)
        if text == "{" || text == "}" { break }
        if tokens⁅index⁆.kind == Identifier {
            if field_name == "" {
                field_name = text
            }
        } else if text != "," && tokens⁅index⁆.kind != Punctuation {
            if field_name == "" { modifiers.push(text) }
            else if field_type == "" { field_type = text }
        }
        index = index + 1
    }
    return MsilFieldDef {
        name: field_name,
        modifiers: modifiers.to_array(),
        field_type: field_type,
        init_value: "",
        custom_attrs: [],
        data_offset: "",
        marshal_info: ""
    }
}

micro msil_parse_method_impl(source: TextSource, tokens: [DataToken<MsilTokenKind>], start: usize, stop: usize) -> MsilMethodImpl {
    let mut parts: [utf8] = []
    let mut list: ArrayList<utf8> = ArrayList::new(0)
    let mut index: usize = start + 1
    while index < stop && index < tokens.length() {
        let text: utf8 = msil_text(source, tokens⁅index⁆)
        if text == "with" || text == "method" { index = index + 1; continue }
        list.push(text)
        index = index + 1
    }
    let values: [utf8] = list.to_array()
    let class_name: utf8 = if values.length() > 0 { values⁅0⁆ } else { "" }
    let interface_method: utf8 = if values.length() > 1 { values⁅1⁆ } else { "" }
    let implementation_method: utf8 = if values.length() > 2 { values⁅2⁆ } else { "" }
    return MsilMethodImpl { class_name: class_name, interface_method: interface_method, implementation_method: implementation_method }
}

micro msil_parse_tokens(source: TextSource, stream: TokenStream<MsilTokenKind>) -> DataOutcome<MsilAssembly> {
    let tokens: [DataToken<MsilTokenKind>] = token_stream_significant_tokens(stream)
    let mut assembly_name: utf8 = ""
    let mut module_name: utf8 = ""
    let mut types: ArrayList<MsilTypeDef> = ArrayList::new(0)
    let mut method_impls: ArrayList<MsilMethodImpl> = ArrayList::new(0)
    let mut security_decls: ArrayList<MsilSecurityDecl> = ArrayList::new(0)
    let mut index: usize = 0
    while index < tokens.length() {
        let text: utf8 = msil_text(source, tokens⁅index⁆)
        if text == ".assembly" && index + 1 < tokens.length() {
            let mut next: usize = index + 1
            while next < tokens.length() && !msil_is(source, tokens⁅next⁆, "{") { next = next + 1 }
            if index + 1 < tokens.length() { assembly_name = msil_text(source, tokens⁅index + 1⁆) }
            if next < tokens.length() { index = msil_matching(source, tokens, next) + 1; continue }
        }
        if text == ".module" && index + 1 < tokens.length() {
            if index + 1 < tokens.length() { module_name = msil_text(source, tokens⁅index + 1⁆) }
            index = index + 2
            continue
        }
        if text == ".class" {
            let mut body_open: usize = index + 1
            let mut type_name: utf8 = ""
            let mut modifiers: ArrayList<utf8> = ArrayList::new(0)
            let mut extends: utf8 = ""
            let mut implements: ArrayList<utf8> = ArrayList::new(0)
            while body_open < tokens.length() && !msil_is(source, tokens⁅body_open⁆, "{") {
                let part: utf8 = msil_text(source, tokens⁅body_open⁆)
                if part == "extends" && body_open + 1 < tokens.length() {
                    extends = msil_text(source, tokens⁅body_open + 1⁆)
                    body_open = body_open + 1
                } else if part == "implements" && body_open + 1 < tokens.length() {
                    implements.push(msil_text(source, tokens⁅body_open + 1⁆))
                    body_open = body_open + 1
                } else if tokens⁅body_open⁆.kind == Identifier || tokens⁅body_open⁆.kind == TypeReference {
                    type_name = part
                } else if part != "auto" && part != "ansi" && part != "sequential" && part != "beforefieldinit" {
                    modifiers.push(part)
                }
                body_open = body_open + 1
            }
            if body_open >= tokens.length() {
                return data_outcome_failed::<MsilAssembly>([new_msil_diagnostic("unterminated .class body", tokens⁅index⁆.span.start, tokens⁅index⁆.span.end)])
            }
            let body_close: usize = msil_matching(source, tokens, body_open)
            let mut fields: ArrayList<MsilFieldDef> = ArrayList::new(0)
            let mut methods: ArrayList<MsilMethodDef> = ArrayList::new(0)
            let mut cursor: usize = body_open + 1
            while cursor < body_close && cursor < tokens.length() {
                let member: utf8 = msil_text(source, tokens⁅cursor⁆)
                if member == ".field" {
                    let mut end: usize = cursor + 1
                    while end < body_close && !msil_is(source, tokens⁅end⁆, "};") && !msil_is(source, tokens⁅end⁆, ";") {
                        if msil_is(source, tokens⁅end⁆, "{") { end = msil_matching(source, tokens, end); break }
                        end = end + 1
                    }
                    let field_close: usize = if end < body_close && msil_is(source, tokens⁅end⁆, ";") { end } else { end }
                    fields.push(msil_parse_field(source, tokens, cursor, field_close))
                    cursor = field_close + 1
                    continue
                }
                if member == ".method" {
                    let mut body_at: usize = cursor + 1
                    while body_at < body_close && !msil_is(source, tokens⁅body_at⁆, "{") { body_at = body_at + 1 }
                    if body_at < body_close {
                        let method_close: usize = msil_matching(source, tokens, body_at)
                        methods.push(msil_parse_method(source, tokens, cursor, method_close))
                        cursor = method_close + 1
                        continue
                    }
                }
                cursor = cursor + 1
            }
            types.push(MsilTypeDef {
                name: type_name,
                modifiers: modifiers.to_array(),
                extends: extends,
                implements: implements.to_array(),
                class_attrs: [],
                fields: fields.to_array(),
                methods: methods.to_array(),
                properties: [],
                events: []
            })
            index = body_close + 1
            continue
        }
        if text == ".override" {
            let mut end: usize = index + 1
            while end < tokens.length() && !msil_is(source, tokens⁅end⁆, ";") { end = end + 1 }
            method_impls.push(msil_parse_method_impl(source, tokens, index, end))
            index = end + 1
            continue
        }
        if text == ".permission" || text == ".permissionset" {
            let mut end: usize = index + 1
            while end < tokens.length() && !msil_is(source, tokens⁅end⁆, ";") { end = end + 1 }
            let action: utf8 = if index + 1 < tokens.length() { msil_text(source, tokens⁅index + 1⁆) } else { "" }
            let permission_set: utf8 = msil_text_until_line(source, tokens, index + 2, end)
            security_decls.push(MsilSecurityDecl { action: action, permission_set: permission_set })
            index = end + 1
            continue
        }
        index = index + 1
    }
    return data_outcome_of::<MsilAssembly>(MsilAssembly {
        assembly_decl: MsilAssemblyDecl {
            name: assembly_name,
            custom_attrs: [],
            hash_algorithm: 0,
            version: "",
            locale: "",
            public_key: ""
        },
        module_decl: MsilModuleDecl { name: module_name, custom_attrs: [] },
        types: types.to_array(),
        method_impls: method_impls.to_array(),
        security_decls: security_decls.to_array()
    })
}

micro parse_msil_document(source: TextSource) -> DataOutcome<MsilAssembly> {
    match lex_msil(source) {
        case Fine(stream):
            return msil_parse_tokens(source, stream)
        case Partial(stream, diagnostics):
            match msil_parse_tokens(source, stream) {
                case Fine(value):
                    return data_outcome_partial::<MsilAssembly>(value, diagnostics)
                case Partial(value, inner):
                    return data_outcome_partial::<MsilAssembly>(value, diagnostics)
                case Failed(payload):
                    return data_outcome_failed::<MsilAssembly>(diagnostics)
            }
        case Failed(payload):
            return data_outcome_failed::<MsilAssembly>(payload.diagnostics)
    }
}