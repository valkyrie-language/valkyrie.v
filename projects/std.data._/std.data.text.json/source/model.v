namespace std.data.text.json;

using std.collection.{ArrayList};
using std.diagnostic.{Span, new_span};
using std.types.{Option, Some, None, Result, Fine, Fail};

# An ordered object member. Member order, duplicate keys and the original
# spelling are retained on the record; key resolution happens only through an
# explicit query or folding strategy.
structure JsonMember {
    key: utf8
    key_raw: utf8
    key_span: Span
    value: JsonValue
    value_span: Span
}

[tag(JsonValueTag)]
unite JsonValue {
    JsonNull
    JsonBoolean { value: bool, span: Span }
    JsonNumber { raw: utf8, span: Span }
    JsonString { raw: utf8, decoded: utf8, span: Span }
    JsonArray { members: [JsonValue], span: Span }
    JsonObject { members: [JsonMember], span: Span }
}

# Explicit duplicate-key policy. The parser keeps every member; folding applies
# the chosen strategy rather than silently overwriting entries.
[tag(JsonDuplicateKeyTag)]
unite JsonDuplicateKeyStrategy {
    KeepAll
    LastWins
    Reject
}

micro json_value_span(value: JsonValue) -> Span {
    match value {
        case JsonNull: return new_span(0, 0)
        case JsonBoolean(_, span): return span
        case JsonNumber(_, span): return span
        case JsonString(_, _, span): return span
        case JsonArray(_, span): return span
        case JsonObject(_, span): return span
    }
}

micro json_object_members(value: JsonValue) -> [JsonMember] {
    match value {
        case JsonObject(members, _): return members
        else: return []
    }
}

micro json_object_member_count(value: JsonValue) -> usize {
    return json_object_members(value).length()
}

micro json_object_member_at(value: JsonValue, index: usize) -> Option<JsonMember> {
    let members: [JsonMember] = json_object_members(value)
    if index >= members.length() {
        return None
    }
    return Some(members⁅index⁆)
}

micro json_object_member_by_key(value: JsonValue, key: utf8) -> Option<JsonMember> {
    let members: [JsonMember] = json_object_members(value)
    let mut index: usize = 0
    while index < members.length() {
        if members⁅index⁆.key == key {
            return Some(members⁅index⁆)
        }
        index = index + 1
    }
    return None
}

micro json_object_keys(value: JsonValue) -> [utf8] {
    let members: [JsonMember] = json_object_members(value)
    let mut keys: ArrayList<utf8> = ArrayList::new(members.length())
    let mut index: usize = 0
    while index < members.length() {
        keys.push(members⁅index⁆.key)
        index = index + 1
    }
    return keys.to_array()
}

micro json_array_members(value: JsonValue) -> [JsonValue] {
    match value {
        case JsonArray(members, _): return members
        else: return []
    }
}

micro json_array_at(value: JsonValue, index: usize) -> Option<JsonValue> {
    let members: [JsonValue] = json_array_members(value)
    if index >= members.length() {
        return None
    }
    return Some(members⁅index⁆)
}

# Keys appearing more than once, in first-seen order.
micro json_object_duplicate_keys(value: JsonValue) -> [utf8] {
    let members: [JsonMember] = json_object_members(value)
    let mut seen: ArrayList<utf8> = ArrayList::new(0)
    let mut duplicates: ArrayList<utf8> = ArrayList::new(0)
    let mut index: usize = 0
    while index < members.length() {
        let key: utf8 = members⁅index⁆.key
        let mut occurrence: usize = 0
        let mut seen_index: usize = 0
        while seen_index < seen.length() {
            if seen⁅seen_index⁆ == key {
                occurrence = occurrence + 1
            }
            seen_index = seen_index + 1
        }
        if occurrence == 1 {
            duplicates.push(key)
        }
        seen.push(key)
        index = index + 1
    }
    return duplicates.to_array()
}

# Resolve duplicate keys under the chosen explicit strategy.
micro json_object_fold(value: JsonValue, strategy: JsonDuplicateKeyStrategy) -> Result<[JsonMember], utf8> {
    let members: [JsonMember] = json_object_members(value)
    match strategy {
        case KeepAll:
            return Fine(members)
        case Reject:
            if json_object_duplicate_keys(value).length() > 0 {
                return Fail("duplicate object keys rejected")
            }
            return Fine(members)
        case LastWins:
            let mut keys: ArrayList<utf8> = ArrayList::new(0)
            let mut folded: ArrayList<JsonMember> = ArrayList::new(0)
            let mut index: usize = 0
            while index < members.length() {
                let entry: JsonMember = members⁅index⁆
                let mut existing: Option<usize> = None
                let mut key_index: usize = 0
                while key_index < keys.length() {
                    if keys⁅key_index⁆ == entry.key {
                        existing = Some(key_index)
                    }
                    key_index = key_index + 1
                }
                match existing {
                    case Some(ordinal):
                        folded.remove(ordinal)
                        keys.remove(ordinal)
                        folded.push(entry)
                        keys.push(entry.key)
                    case None:
                        folded.push(entry)
                        keys.push(entry.key)
                }
                index = index + 1
            }
            return Fine(folded.to_array())
    }
}
