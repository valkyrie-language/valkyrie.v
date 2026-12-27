namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.analysis.integer.{IntegerMagnitude, integer_magnitude_is_single_bit};
using std.collection.{ArrayList, HashMap};
using std.data.text.valkyrie;
using std.types.{Option, Some, None, Result, Fine, Fail};

unite FlagValueState {
    PendingFlag
    VisitingFlag
    [constructor]
    KnownFlag { value: IntegerMagnitude }
}

structure FlagValueFailure {
    member: usize
    code: utf8
}

# The name table is local to this declaration. Only member indices survive lookup.
micro flag_reference(item: ValkyrieFlags, path: utf8, names: HashMap<utf8, usize>) -> Option<usize> {
    let normalized: utf8 = valkyrie_normalize_separators(path)
    let sep: i32 = valkyrie_last_separator_index(normalized)
    if sep < 0 { return names.get(normalized) }
    let owner: utf8 = normalized.slice(0, sep as usize)
    if owner != item.name.name {
        if item.namespace_path.length() == 0 { return None }
        if owner != valkyrie_normalize_separators(item.namespace_path) ++ "." ++ item.name.name { return None }
    }
    let start: usize = (sep as usize) + 1
    return names.get(normalized.slice(start, normalized.length() - start))
}

micro flag_values(module: ValkyrieModule, item: ValkyrieFlags) -> Result<[IntegerMagnitude], FlagValueFailure> {
    let count: usize = item.members.length()
    let mut names: HashMap<utf8, usize> = HashMap::new(count)
    let mut states: ArrayList<FlagValueState> = ArrayList::new(count)
    let mut i: usize = 0
    while i < count {
        let member: ValkyrieFlagMember = item.members⁅i⁆
        let previous: Option<usize> = names.insert(member.name, i)
        if previous.is_some() { return Fail(FlagValueFailure { member: i, code: "valkyrie.typecheck.flags_duplicate" }) }
        if member.value_expr < 0 { return Fail(FlagValueFailure { member: i, code: "valkyrie.typecheck.flags_value_missing" }) }
        states.push(PendingFlag)
        i = i + 1
    }
    let mut values: ArrayList<IntegerMagnitude> = ArrayList::new(count)
    let mut bits: HashMap<usize, usize> = HashMap::new(count)
    i = 0
    while i < count {
        let mut cursor: usize = i
        let mut path_indices: ArrayList<usize> = ArrayList::new(0)
        let mut result: Option<IntegerMagnitude> = None
        while result.is_none() {
            let state: FlagValueState = states⁅cursor⁆
            match state {
                case KnownFlag { value }:
                    result = Some(value)
                    break
                case VisitingFlag: break
                case PendingFlag: ()
            }
            states⁅cursor⁆ = VisitingFlag
            path_indices.push(cursor)
            let id: usize = item.members⁅cursor⁆.value_expr as usize
            if id >= module.expressions.length() { break }
            let expr: ValkyrieExpression = module.expressions⁅id⁆
            if !valkyrie_function_form_is_ordinary(expr.form) { break }
            match expr.kind {
                case IntegerLiteral { value }:
                    if !valkyrie_has_integer_suffix(value) { result = valkyrie_integer_magnitude(value) }
                case Name { path, applied_types }:
                    if applied_types.length() != 0 { break }
                    let target: Option<usize> = flag_reference(item, path, names)
                    if target.is_none() { break }
                    cursor = target.unwrap()
                    continue
                else: ()
            }
            break
        }
        if result.is_none() { return Fail(FlagValueFailure { member: cursor, code: "valkyrie.typecheck.flags_value_invalid" }) }
        let magnitude: IntegerMagnitude = result.unwrap()
        let mut step: usize = 0
        while step < path_indices.length() {
            states⁅path_indices⁅step⁆⁆ = KnownFlag { value: magnitude }
            step = step + 1
        }
        # A single bit is uniquely identified by its bit length, even above 64 bits.
        if integer_magnitude_is_single_bit(magnitude) {
            let previous_bit: Option<usize> = bits.insert(magnitude.bit_length, i)
            if previous_bit.is_some() { return Fail(FlagValueFailure { member: i, code: "valkyrie.typecheck.flags_duplicate_bit" }) }
        }
        values.push(magnitude)
        i = i + 1
    }
    return Fine(values.to_array())
}
