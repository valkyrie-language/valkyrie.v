namespace std.data.text.json;

using std.collection.{ArrayList};
using std.text.{Utf8Builder};
using std.types.{Result, Fine, Fail};

# Strict JSON number spellings accepted on the encode side. NaN and Infinity
# are not valid JSON and are rejected here rather than emitted as literals.
private micro json_number_is_finite(raw: utf8) -> bool {
    let lowered: utf8 = raw
    return lowered != "NaN" && lowered != "Infinity" && lowered != "-Infinity"
        && lowered != "inf" && lowered != "-inf"
}

private micro json_encode_string(text: utf8, builder: Utf8Builder) -> unit {
    builder.append('"')
    let mut i: usize = 0
    while i < text.byte_length() {
        let byte: u8 = text.byte_at(i)
        match byte {
            case 0x22: builder.append('\"'); i = i + 1
            case 0x5C: builder.append('\\'); builder.append('\\'); i = i + 1
            case 0x08: builder.append('\\'); builder.append('b'); i = i + 1
            case 0x0C: builder.append('\\'); builder.append('f'); i = i + 1
            case 0x0A: builder.append('\\'); builder.append('n'); i = i + 1
            case 0x0D: builder.append('\\'); builder.append('r'); i = i + 1
            case 0x09: builder.append('\\'); builder.append('t'); i = i + 1
            else:
                if byte < 0x20 {
                    builder.append('\\'); builder.append('u')
                    builder.append_u64(byte as u64)
                }
                else {
                    builder.append(byte as char)
                }
                i = i + 1
        }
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

