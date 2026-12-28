namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.hir.{LocalId};
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using nyar.emitter.native.host.node;
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.collection.{ArrayList, HashMap};

# A local has addressable storage private to one activation. Its type comes from
# the checked declaration, never from a spelling or the last projected branch.
structure NodeLocal {
    ty: TypeId
    base: Option<X64ValueId>
    width: usize
}

structure NodeValue {
    ty: TypeId
    words: [X64ValueId]
}

micro node_value(values: HashMap<u64, NodeValue>, id: u32) -> Result<NodeValue, utf8> {
    match values.get(id as u64) {
        case Some(found): return Fine(found)
        case None: return Fail("missing SSA definition")
    }
}

micro node_function_value(table: TypeTable, ty: TypeId) -> bool {
    match type_table_record(table, ty) {
        case Fine(record):
            match record.kind {
                case Function: return true
                else: return false
            }
        case Fail(_): return false
    }
}

# A borrowed byte span does not construct a managed object or its fields.
micro node_utf8_span(table: TypeTable, ty: TypeId) -> bool {
    return type_table_fieldless_value(table, ty) && type_table_is_utf8(table, ty)
}

micro node_value_width(records: NodeRecordLayouts, table: TypeTable, ty: TypeId) -> Result<usize, utf8> {
    if !type_table_is_closed(table, ty) { return Fail("open value layout") }
    if type_table_is_unit(table, ty) { return Fine(0) }
    let shape: TypeRecord = table.records⁅ty.value as usize⁆
    match shape.kind {
        case Tuple:
            let mut width: usize = 0
            let mut i: usize = 0
            while i < shape.child_ids.length() {
                let child: TypeId = TypeId { value: shape.child_ids⁅i⁆ }
                match node_value_width(records, table, child) {
                    case Fine(size):
                        if width + size < width { return Fail("tuple layout overflow") }
                        width = width + size
                    case Fail(error): return Fail(error)
                }
                i = i + 1
            }
            if width == 0 { return Fail("empty tuple has no word carrier") }
            return Fine(width)
        else: ()
    }
    if node_utf8_span(table, ty) || node_function_value(table, ty) { return Fine(2) }
    if node_word_result(records, table, ty) { return Fine(1) }
    if type_table_is_class(table, ty) {
        let owner: TypeDeclId = table.records⁅ty.value as usize⁆.declaration
        match records.declarations.get(owner.value as u64) {
            case Some(item): if item.fields.length() != 0 { return Fine(1) }
            case None: ()
        }
        return Fail("missing class payload")
    }
    if node_is_sum(records, table, ty) {
        match node_sum_carrier(records, table, ty) {
            case Fine(shape): return Fine(shape.words)
            case Fail(error): return Fail(error)
        }
    }
    if !type_table_kind_is_nominal(table, ty) { return Fail("unsupported value layout") }
    let owner: TypeDeclId = table.records⁅ty.value as usize⁆.declaration
    match node_record_layout(records, table, ty, owner) {
        case Fine(record): return Fine(record.layout.words)
        case Fail(error): return Fail(error)
    }
}

micro node_store_local(mut builder: X64ModuleBuilder, target: X64FunctionId, entry: X64BlockId,
    current: X64BlockId, mut locals: HashMap<u64, NodeLocal>, local: LocalId, assigned: NodeValue
) -> Result<bool, utf8> {
    let key: u64 = local.index as u64
    let slot: NodeLocal = match locals.get(key) {
        case Some(found): found
        case None:
            let mut area: Option<X64ValueId> = None
            if assigned.words.length() != 0 {
                match builder.stack_area(target, entry, assigned.words.length() as u32) {
                    case Fine(value): area = Some(value)
                    case Fail(error): return Fail(error)
                }
            }
            let fresh: NodeLocal = NodeLocal { ty: assigned.ty, base: area, width: assigned.words.length() }
            let old: Option<NodeLocal> = locals.insert(key, fresh)
            fresh
    }
    if slot.ty.value != assigned.ty.value || slot.width != assigned.words.length() { return Fail("local store type mismatch") }
    let mut i: usize = 0
    while i < assigned.words.length() {
        let displacement: i32 = match x64_word_offset(i) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        match builder.store(target, current, slot.base.unwrap(), displacement, Mem64, assigned.words⁅i⁆) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        i = i + 1
    }
    return Fine(true)
}

micro node_load_local(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    locals: HashMap<u64, NodeLocal>, local: LocalId, ty: TypeId
) -> Result<NodeValue, utf8> {
    let slot: NodeLocal = match locals.get(local.index as u64) {
        case Some(found): found
        case None: return Fail("missing local storage")
    }
    if slot.ty.value != ty.value { return Fail("local load type mismatch") }
    let width: usize = slot.width
    let mut words: ArrayList<X64ValueId> = ArrayList::new(width)
    let mut i: usize = 0
    while i < width {
        let displacement: i32 = match x64_word_offset(i) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let loaded: X64ValueId = match builder.load(target, current, slot.base.unwrap(), displacement, Mem64) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        words.push(loaded)
        i = i + 1
    }
    return Fine(NodeValue { ty: ty, words: words.to_array() })
}

micro node_parameter_width(records: NodeRecordLayouts, table: TypeTable, ty: TypeId, loans: [usize], position: usize) -> Result<usize, utf8> {
    if type_table_is_class(table, ty) {
        let mut i: usize = 0
        while i < loans.length() {
            if loans⁅i⁆ == position { return Fine(1) }
            i = i + 1
        }
        return Fail("class parameter needs a proven frame call")
    }
    return node_value_width(records, table, ty)
}

micro node_borrowed_value(table: TypeTable, param: MirParam) -> bool {
    return param.is_mutable && !type_table_is_class(table, param.ty)
}

micro node_enter(mut builder: X64ModuleBuilder, target: X64FunctionId, entry: X64BlockId,
    function: MirFunction, table: TypeTable, records: NodeRecordLayouts, mut locals: HashMap<u64, NodeLocal>,
    first_parameter: u32, loans: [usize]
) -> Result<bool, utf8> {
    let mut inputs: ArrayList<NodeValue> = ArrayList::new(function.params.length())
    let mut p: usize = 0
    let mut physical: u32 = first_parameter
    while p < function.params.length() {
        let ty: TypeId = function.params⁅p⁆.ty
        let width: usize = match node_parameter_width(records, table, ty, loans, p) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        if node_borrowed_value(table, function.params⁅p⁆) {
            if width == 0 { return Fail("empty writable value parameter") }
            let address: X64ValueId = match builder.parameter(target, entry, physical, I64) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            locals.insert(function.params⁅p⁆.local.index as u64, NodeLocal {ty: ty, base: Some(address), width: width})
            physical = physical + 1 as u32
            p = p + 1
            continue
        }
        let mut words: ArrayList<X64ValueId> = ArrayList::new(width)
        while words.length() < width {
            let argument: X64ValueId = match builder.parameter(target, entry, physical, I64) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            words.push(argument)
            physical = physical + 1 as u32
        }
        inputs.push(NodeValue { ty: ty, words: words.to_array() })
        p = p + 1
    }
    # Snapshot all incoming registers before emitting stores.
    p = 0
    let mut next: usize = 0
    while p < function.params.length() {
        let param: MirParam = function.params⁅p⁆
        p = p + 1
        if node_borrowed_value(table, param) { continue }
        match node_store_local(builder, target, entry, entry, locals, param.local, inputs⁅next⁆) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        next = next + 1
    }
    return Fine(true)
}
