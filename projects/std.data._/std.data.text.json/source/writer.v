namespace std.data.text.json;

using std.collection.{ArrayList};
using std.text.{Utf8Builder};
using std.types.{Result, Fine, Fail};

# Strict JSON number spellings accepted on the encode side. NaN and Infinity
# are not valid JSON and neither are non-JSON numeric forms such as `0x10`.
private micro json_number_is_finite(raw: utf8) -> bool {
    let length: usize = raw.byte_length()
    if length == 0 {
        return false
    }
    let mut i: usize = 0
    if raw.byte_at(i) == 0x2D {
        i = i + 1
        if i >= length {
            return false
        }
    }
    if raw.byte_at(i) == 0x30 {
        i = i + 1
        if i < length && raw.byte_at(i) >= 0x30 && raw.byte_at(i) <= 0x39 {
            return false
        }
    }
    else if raw.byte_at(i) >= 0x31 && raw.byte_at(i) <= 0x39 {
        while i < length && raw.byte_at(i) >= 0x30 && raw.byte_at(i) <= 0x39 {
            i = i + 1
        }
    }
    else {
        return false
    }
    if i < length && raw.byte_at(i) == 0x2E {
        i = i + 1
        if i >= length || raw.byte_at(i) < 0x30 || raw.byte_at(i) > 0x39 {
            return false
        }
        while i < length && raw.byte_at(i) >= 0x30 && raw.byte_at(i) <= 0x39 {
            i = i + 1
        }
    }
    if i < length && (raw.byte_at(i) == 0x65 || raw.byte_at(i) == 0x45) {
        i = i + 1
        if i < length && (raw.byte_at(i) == 0x2B || raw.byte_at(i) == 0x2D) {
            i = i + 1
        }
        if i >= length || raw.byte_at(i) < 0x30 || raw.byte_at(i) > 0x39 {
            return false
        }
        while i < length && raw.byte_at(i) >= 0x30 && raw.byte_at(i) <= 0x39 {
            i = i + 1
        }
    }
    return i == length
}

private micro json_append_hex4(builder: Utf8Builder, code: u32) -> unit {
    let digits: utf8 = "0123456789abcdef"
    builder.append(digits.byte_at(((code >> 12) & 0xF as u32) as usize) as char)
    builder.append(digits.byte_at(((code >> 8) & 0xF as u32) as usize) as char)
    builder.append(digits.byte_at(((code >> 4) & 0xF as u32) as usize) as char)
    builder.append(digits.byte_at((code & 0xF as u32) as usize) as char)
}

private micro json_encode_string(text: utf8, builder: Utf8Builder) -> unit {
    builder.append('"')
    let mut i: usize = 0
    while i < text.byte_length() {
        let scalar: char = text.character_at_byte(i)
        let width: usize = text.char_width_at(i)
        let code: u32 = scalar as u32
        if code == 0x22 {
            builder.append('\\'); builder.append('"')
        }
        else if code == 0x5C {
            builder.append('\\'); builder.append('\\')
        }
        else if code == 0x08 {
            builder.append('\\'); builder.append('b')
        }
        else if code == 0x0C {
            builder.append('\\'); builder.append('f')
        }
        else if code == 0x0A {
            builder.append('\\'); builder.append('n')
        }
        else if code == 0x0D {
            builder.append('\\'); builder.append('r')
        }
        else if code == 0x09 {
            builder.append('\\'); builder.append('t')
        }
        else if code < 0x20 {
            builder.append('\\'); builder.append('u')
            json_append_hex4(builder, code)
        }
        else {
            builder.append(scalar)
        }
        i = i + width
    }
    builder.append('"')
}

private micro json_encode_value(value: JsonValue, builder: Utf8Builder) -> Result<unit, utf8> {
    match value {
        case JsonNull:
            builder.append("null")
        case JsonBoolean { value: true }:
            builder.append("true")
        case JsonBoolean { value: false }:
            builder.append("false")
        case JsonNumber { raw, span: _ }:
            if !json_number_is_finite(raw) {
                return Fail("NaN and Infinity are not valid JSON numbers")
            }
            builder.append(raw)
        case JsonString { decoded, span: _ }:
            json_encode_string(decoded, builder)
        case JsonArray { members, span: _ }:
            builder.append('[')
            let mut index: usize = 0
            while index < members.length() {
                match json_encode_value(members⁅index⁆, builder) {
                    case Fine(_): ()
                    case Fail(error): return Fail(error)
                }
                if index + 1 < members.length() {
                    builder.append(',')
                }
                index = index + 1
            }
            builder.append(']')
        case JsonObject { members, span: _ }:
            builder.append('{')
            let mut index: usize = 0
            while index < members.length() {
                let member: JsonMember = members⁅index⁆
                json_encode_string(member.key, builder)
                builder.append(':')
                match json_encode_value(member.value, builder) {
                    case Fine(_): ()
                    case Fail(error): return Fail(error)
                }
                if index + 1 < members.length() {
                    builder.append(',')
                }
                index = index + 1
            }
            builder.append('}')
    }
    return Fine(())
}

# Canonical model encoding. Duplicate keys are emitted in retained order; the
# caller applies an explicit folding strategy first if a single entry is
# required. NaN/Infinity numbers are rejected.
micro json_encode(value: JsonValue) -> Result<utf8, utf8> {
    let mut builder: Utf8Builder = Utf8Builder::new(0)
    match json_encode_value(value, builder) {
        case Fine(_): return Fine(builder.build())
        case Fail(error): return Fail(error)
    }
}

# Lossless replay from the retained raw spellings. The replayed text preserves
# original member order, duplicate keys and literal spellings; it does not
# re-escape or renumber values.
micro json_replay(value: JsonValue) -> utf8 {
    let mut builder: Utf8Builder = Utf8Builder::new(0)
    json_replay_value(value, builder)
    return builder.build()
}

private micro json_replay_value(value: JsonValue, builder: Utf8Builder) -> unit {
    match value {
        case JsonNull: builder.append("null")
        case JsonBoolean { value: true }: builder.append("true")
        case JsonBoolean { value: false }: builder.append("false")
        case JsonNumber { raw, span: _ }: builder.append(raw)
        case JsonString { raw, span: _ }: builder.append(raw)
        case JsonArray { members, span: _ }:
            builder.append('[')
            let mut index: usize = 0
            while index < members.length() {
                json_replay_value(members⁅index⁆, builder)
                if index + 1 < members.length() {
                    builder.append(',')
                }
                index = index + 1
            }
            builder.append(']')
        case JsonObject { members, span: _ }:
            builder.append('{')
            let mut index: usize = 0
            while index < members.length() {
                builder.append(members⁅index⁆.key_raw)
                builder.append(':')
                json_replay_value(members⁅index⁆.value, builder)
                if index + 1 < members.length() {
                    builder.append(',')
                }
                index = index + 1
            }
            builder.append('}')
    }
}

