namespace nyar.language.valkyrie.mir;

using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;
using std.collection.{ArrayList, HashMap};
using std.types.{Option, Some, None, Fine, Fail, Result};

# All type references in a linked closure belong to its single MIR table.
structure MirCallable {
    params: [MirParam]
    result: TypeId
    captures: [MirCapture]
    invoke_only: [usize]
}

imply MirCallable {
    micro accepts_scoped(self, position: usize) -> bool {
        let mut i: usize = 0
        while i < self.invoke_only.length() {
            if self.invoke_only⁅i⁆ == position { return true }
            i = i + 1
        }
        return false
    }
}

structure MirCallableIndex {
    entries: HashMap<usize, MirCallable>
}

micro mir_valid_callable_source(function: MirFunction) -> bool {
    if function.implementation.has_body() {
        return function.entry_block.is_some() && function.blocks.length() > 0
    }
    if function.entry_block.is_some() || function.blocks.length() > 0 || function.captures.length() > 0 || function.value_count != 0 { return false }
    match function.implementation {
        case ContractSource: return true
        case ImportedC { binding }: return binding.library.length() > 0 && binding.symbol.length() > 0
        case SourceBody: return false
    }
}

micro mir_index_callables(modules: [MirModule]) -> Result<MirCallableIndex, MirVerifyFailure> {
    let mut entries: HashMap<usize, MirCallable> = HashMap::new(0)
    let mut m: usize = 0
    while m < modules.length() {
        let mut f: usize = 0
        while f < modules⁅m⁆.functions.length() {
            let function: MirFunction = modules⁅m⁆.functions⁅f⁆
            if !mir_valid_callable_source(function) {
                return Fail(mir_verify_function_failure("valkyrie.mir.invalid_implementation", function.symbol))
            }
            let mut scoped: ArrayList<usize> = ArrayList::new(0)
            let mut p: usize = 0
            while p < function.params.length() {
                if type_table_function(modules⁅m⁆.type_table, function.params⁅p⁆.ty).is_some() {
                    if mir_invoke_only(function, p) { scoped.push(p) }
                }
                p = p + 1
            }
            let signature: MirCallable = MirCallable {
                params: function.params, result: function.return_type, captures: function.captures, invoke_only: scoped.to_array()
            }
            if entries.insert(function.declaration.index, signature).is_some() {
                return Fail(mir_verify_function_failure("valkyrie.mir.duplicate_callable", function.symbol))
            }
            f = f + 1
        }
        m = m + 1
    }
    return Fine(MirCallableIndex { entries: entries })
}

micro mir_value_has_type(values: [Option<TypeId>], value: u32, expected: TypeId) -> bool {
    if value as usize >= values.length() { return false }
    match values⁅value as usize⁆ {
        case Some(actual): return actual.value == expected.value
        case None: return false
    }
}

micro mir_direct_bound(index: MirCallableIndex, target: DeclarationId, values: [Option<TypeId>], arguments: [u32], result: TypeId) -> bool {
    let signature: MirCallable = match index.entries.get(target.index) {
        case Some(item): item
        case None: return false
    }
    if signature.captures.length() != 0 || signature.params.length() != arguments.length() || signature.result.value != result.value { return false }
    let mut i: usize = 0
    while i < arguments.length() {
        if !mir_value_has_type(values, arguments⁅i⁆, signature.params⁅i⁆.ty) { return false }
        i = i + 1
    }
    return true
}

micro mir_closure_bound(index: MirCallableIndex, table: TypeTable, caller: MirFunction, target: DeclarationId, captures: [MirCapture], ty: TypeId) -> bool {
    let method: MirCallable = match index.entries.get(target.index) {
        case Some(item): item
        case None: return false
    }
    let signature: TypeRecord = match type_table_function(table, ty) {
        case Some(record):
            if record.child_ids.length() != method.params.length() + 1 { return false }
            record
        case None: return false
    }
    if signature.child_ids⁅method.params.length()⁆ != method.result.value { return false }
    let mut p: usize = 0
    let mut next: usize = 0
    while p < method.params.length() {
        if signature.child_ids⁅p⁆ != method.params⁅p⁆.ty.value { return false }
        let writable: bool = next < signature.writable_params.length() && signature.writable_params⁅next⁆ as usize == p
        if method.params⁅p⁆.is_mutable != writable { return false }
        if writable { next = next + 1 }
        p = p + 1
    }
    let expected: [MirCapture] = method.captures
    if expected.length() != captures.length() { return false }
    let mut i: usize = 0
    while i < captures.length() {
        let item: MirCapture = captures⁅i⁆
        if item.source.owner.index != caller.declaration.index || item.source.index >= caller.local_count
            || item.field.owner.index != target.index || item.field.index != i || item.local.owner.index != target.index {
            return false
        }
        let slot: MirCapture = expected⁅i⁆
        if slot.source.owner.index != item.source.owner.index || slot.source.index != item.source.index
            || slot.field.owner.index != item.field.owner.index || slot.field.index != item.field.index
            || slot.local.owner.index != item.local.owner.index || slot.local.index != item.local.index
            || slot.shared != item.shared || slot.ty.value != item.ty.value { return false }
        i = i + 1
    }
    return true
}

micro mir_indirect_bound(table: TypeTable, callee: u32, values: [Option<TypeId>], arguments: [u32], result: TypeId) -> bool {
    if callee as usize >= values.length() || values⁅callee as usize⁆.is_none() { return false }
    let signature: TypeRecord = match type_table_function(table, values⁅callee as usize⁆.unwrap()) {
        case Some(record): record
        case None: return false
    }
    if signature.child_ids.length() != arguments.length() + 1 || signature.child_ids⁅arguments.length()⁆ != result.value { return false }
    let mut i: usize = 0
    while i < arguments.length() {
        if !mir_value_has_type(values, arguments⁅i⁆, TypeId { value: signature.child_ids⁅i⁆ }) { return false }
        i = i + 1
    }
    return true
}
