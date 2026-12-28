namespace nyar.language.valkyrie.type_table;
using nyar.analysis.integer;
using nyar.analysis.floating;
using nyar.analysis.model;
using nyar.language.valkyrie.type_table;

using std.collection.{ArrayList, HashMap};
using std.types.{Result, Fine, Fail, Option, Some, None};


# 语言内结构化类型身份表：类型、声明与成员的身份均为记录身份，
# 显示文本仅用于诊断与外部命名，不参与相等、判定或查表。

# 泛型参数由引入它的绑定器确立身份，不能借用接收者类型声明或默认第 0 项。
enums TypeBinderKind {
    TypeDeclaration
    FunctionDeclaration
    ProtocolMember
    Implementation
    Closure
}

structure TypeId {
    value: u32
}

structure TypeDeclId {
    value: u32
}

structure TypeFieldId {
    declaration: TypeDeclId
    index: u32
}

structure FlagMemberId {
    declaration: TypeDeclId
    index: u32
}

structure TypeVariantId {
    declaration: TypeDeclId
    index: u32
}

structure VariantFieldId {
    declaration: TypeDeclId
    variant: u32
    field: u32
}

enums TypeKind {
    Unit
    ArraySyntax
    Reference
    Pointer
    Optional
    Function
    Tuple
    Nominal
    Parameter
    AssociatedProjection
    Unknown
    Error
}

# 类型记录：kind 与完整结构组成身份；display 只用于诊断。
# 名义类型包含声明身份及递归登记的泛型实参；参数包含绑定器身份与位置；
# 元组标签与元素类型共同参与身份；每个未解 Unknown 有独立 token；Error 单独分类。
structure TypeRecord {
    kind: TypeKind
    child_ids: [u32]
    writable_params: [u32]
    tuple_labels: [u32]
    mutable: bool
    parameter_index: u32
    binder_kind: TypeBinderKind
    binder_id: u32
    unknown_token: u32
    declaration: TypeDeclId
    display: utf8
}

# Declaration shape is independent of model membership. Aliases use their
# resolved declaration. A missing entry supplies no evidence about a value.
structure ProductShape {
    is_class: bool
    opaque: bool
    field_count: usize
}

structure Utf8Boundary {
    owner: TypeDeclId
    byte_type: TypeDeclId
    construct: usize
    data: usize
    size: usize
}

structure TypeTable {
    utf8_boundaries: ArrayList<Utf8Boundary>
    products: ArrayList<Option<ProductShape>>
    array_declarations: ArrayList<TypeDeclId>
    models: ArrayList<Option<AnalysisModelId>>
    integers: IntegerFacts
    floating: FloatingFacts
    truth: ModelSet
    unit_values: ModelSet
    void_values: ModelSet
    dynamic_values: ModelSet
    null_values: ModelSet
    characters: ModelSet
    text_values: ModelSet
    utf8_values: ModelSet
    utf16_values: ModelSet
    records: ArrayList<TypeRecord>
    tuple_label_names: ArrayList<utf8>
    next_unknown_token: u32
    buckets: ArrayList<i64>
    next_entries: ArrayList<i64>
}

micro type_table_new() -> TypeTable {
    return TypeTable {
        products: ArrayList::new(0), models: ArrayList::new(0), integers: IntegerFacts::new(), floating: FloatingFacts::new(),
        array_declarations: ArrayList::new(0),
        utf8_boundaries: ArrayList::new(0),
        truth: ModelSet::new(),
        unit_values: ModelSet::new(),
        void_values: ModelSet::new(),
        dynamic_values: ModelSet::new(),
        null_values: ModelSet::new(),
        characters: ModelSet::new(),
        text_values: ModelSet::new(),
        utf8_values: ModelSet::new(),
        utf16_values: ModelSet::new(),
        records: ArrayList::new(0),
        tuple_label_names: ArrayList::new(0),
        next_unknown_token: 0,
        buckets: ArrayList::new(0),
        next_entries: ArrayList::new(0)
    }
}

# Module-local interning, shared declaration identities and analysis facts.
micro type_table_for_module(source: TypeTable) -> TypeTable {
    return TypeTable {
        products: source.products, models: source.models, integers: source.integers, floating: source.floating,
        array_declarations: source.array_declarations,
        utf8_boundaries: source.utf8_boundaries,
        truth: source.truth,
        unit_values: source.unit_values,
        void_values: source.void_values,
        dynamic_values: source.dynamic_values,
        null_values: source.null_values,
        characters: source.characters,
        text_values: source.text_values,
        utf8_values: source.utf8_values,
        utf16_values: source.utf16_values,
        records: ArrayList::new(0), tuple_label_names: ArrayList::new(0),
        next_unknown_token: 0, buckets: ArrayList::new(0), next_entries: ArrayList::new(0)
    }
}

# Only the binder registers a standard declaration selected through the dependency graph.
micro type_table_is_array_declaration(table: TypeTable, declaration: TypeDeclId) -> bool {
    let mut i: usize = 0
    while i < table.array_declarations.length() {
        if table.array_declarations⁅i⁆.value == declaration.value { return true }
        i = i + 1
    }
    return false
}

# Structural syntax without a standard library still has a typed element.
# This query supplies no layout or provider evidence to the target.
micro type_table_array_element(table: TypeTable, id: TypeId) -> Option<TypeId> {
    if id.value as usize >= table.records.length() { return None }
    let record: TypeRecord = table.records⁅id.value as usize⁆
    if record.child_ids.length() != 1 { return None }
    match record.kind {
        case ArraySyntax: ()
        case Nominal:
            if !type_table_is_array_declaration(table, record.declaration) { return None }
        else: return None
    }
    let child: TypeId = TypeId { value: record.child_ids⁅0⁆ }
    if !type_table_is_closed(table, child) { return None }
    return Some(child)
}

# A remap belongs to one pair of tables within a declaration universe.
# Labels and child slots are local; declaration and binder identities persist.
class TypeRemap {
    source: TypeTable
    destination: TypeTable
    # A fragment may mention just a few high IDs from the source table.
    _slots: HashMap<u32, TypeId>
}

imply TypeRemap {
    micro slot_count(self) -> usize { return self._slots.length() }

    micro new(source: TypeTable, destination: TypeTable) -> Self {
        return TypeRemap { source: source, destination: destination, _slots: HashMap::new(0) }
    }

    micro transfer_closed(mut self, id: TypeId) -> Option<TypeId> {
        if !type_table_is_closed(self.source, id) { return None }
        return self.transfer(id)
    }

    micro transfer_closed_arguments(mut self, ids: [TypeId]) -> Option<[TypeId]> {
        let mut mapped: ArrayList<TypeId> = ArrayList::new(ids.length())
        let mut i: usize = 0
        while i < ids.length() {
            match self.transfer_closed(ids⁅i⁆) {
                case Some(id): mapped.push(id)
                case None: return None
            }
            i = i + 1
        }
        return Some(mapped.to_array())
    }

    micro transfer(mut self, id: TypeId) -> Option<TypeId> {
        let slot: usize = id.value as usize
        if slot >= self.source.records.length() { return None }
        match self._slots.get(id.value) {
            case Some(found): return Some(found)
            case None: ()
        }
        let mut record: TypeRecord = self.source.records⁅slot⁆
        let mut children: ArrayList<u32> = ArrayList::new(record.child_ids.length())
        let mut i: usize = 0
        while i < record.child_ids.length() {
            let child: TypeId = TypeId { value: record.child_ids⁅i⁆ }
            # Interned children must already exist when their parent is created.
            if child.value >= id.value { return None }
            match self.transfer(child) {
                case Some(mapped): children.push(mapped.value)
                case None: return None
            }
            i = i + 1
        }
        let mut labels: ArrayList<u32> = ArrayList::new(record.tuple_labels.length())
        i = 0
        while i < record.tuple_labels.length() {
            let label: usize = record.tuple_labels⁅i⁆ as usize
            if label > self.source.tuple_label_names.length() { return None }
            if label == 0 { labels.push(0) }
            else { labels.push(type_table_intern_tuple_label(self.destination, self.source.tuple_label_names⁅label - 1⁆)) }
            i = i + 1
        }
        record.child_ids = children.to_array()
        record.tuple_labels = labels.to_array()
        match record.kind {
            case Unknown: record.unknown_token = 0
            else: ()
        }
        let mapped: TypeId = type_table_intern(self.destination, record)
        self._slots.insert(id.value, mapped)
        return Some(mapped)
    }
}

micro type_table_is_class(table: TypeTable, id: TypeId) -> bool {
    if id.value as usize >= table.records.length() || !type_table_kind_is_nominal(table, id) { return false }
    let slot: usize = table.records⁅id.value as usize⁆.declaration.value as usize
    if slot >= table.products.length() { return false }
    match table.products⁅slot⁆ {
        case Some(shape): return shape.is_class
        case None: return false
    }
}

micro type_table_fieldless_value(table: TypeTable, id: TypeId) -> bool {
    if id.value as usize >= table.records.length() || !type_table_kind_is_nominal(table, id) { return false }
    let record: TypeRecord = table.records⁅id.value as usize⁆
    let slot: usize = record.declaration.value as usize
    if record.child_ids.length() != 0 || slot >= table.products.length() { return false }
    match table.products⁅slot⁆ {
        case Some(shape): return !shape.is_class && shape.field_count == 0
        case None: return false
    }
}

micro declaration_model(table: TypeTable, id: TypeDeclId) -> Option<AnalysisModelId> {
    if id.value as usize >= table.models.length() { return None }
    return table.models⁅id.value as usize⁆
}

micro type_model(table: TypeTable, id: TypeId) -> Option<AnalysisModelId> {
    let record: TypeRecord = table.records⁅id.value as usize⁆
    match record.kind {
        case Nominal: return declaration_model(table, record.declaration)
        else: return None
    }
}

micro type_table_intern_tuple_label(mut table: TypeTable, label: utf8) -> u32 {
    if label.length() == 0 {
        return 0
    }
    let mut index: usize = 0
    while index < table.tuple_label_names.length() {
        if table.tuple_label_names⁅index⁆ == label {
            return (index + 1) as u32
        }
        index = index + 1
    }
    table.tuple_label_names.push(label)
    return table.tuple_label_names.length() as u32
}

micro type_u32_list_equal(left: [u32], right: [u32]) -> bool {
    if left.length() != right.length() {
        return false
    }
    let mut index: usize = 0
    while index < left.length() {
        if left⁅index⁆ != right⁅index⁆ {
            return false
        }
        index = index + 1
    }
    return true
}

micro type_binder_kind_equal(left: TypeBinderKind, right: TypeBinderKind) -> bool {
    match left {
        case TypeDeclaration:
            match right {
                case TypeDeclaration:
                    return true
                case _:
                    return false
            }
        case FunctionDeclaration:
            match right {
                case FunctionDeclaration:
                    return true
                case _:
                    return false
            }
        case ProtocolMember:
            match right {
                case ProtocolMember: return true
                else: return false
            }
        case Implementation:
            match right {
                case Implementation:
                    return true
                case _:
                    return false
            }
        case Closure:
            match right {
                case Closure:
                    return true
                case _:
                    return false
            }
    }
}

micro type_record_same_kind(left: TypeRecord, right: TypeRecord) -> bool {
    match left.kind {
        case Unit:
            match right.kind { case Unit: return true case _: return false }
        case ArraySyntax:
            match right.kind {
                case ArraySyntax:
                    return left.child_ids.length() == 1 && right.child_ids.length() == 1 && left.child_ids⁅0⁆ == right.child_ids⁅0⁆
                case _:
                    return false
            }
        case Reference:
            match right.kind {
                case Reference:
                    return left.mutable == right.mutable && left.child_ids.length() == 1 && right.child_ids.length() == 1 && left.child_ids⁅0⁆ == right.child_ids⁅0⁆
                case _:
                    return false
            }
        case Pointer:
            match right.kind {
                case Pointer:
                    return left.mutable == right.mutable && left.child_ids.length() == 1 && right.child_ids.length() == 1 && left.child_ids⁅0⁆ == right.child_ids⁅0⁆
                case _:
                    return false
            }
        case Optional:
            match right.kind {
                case Optional:
                    return left.child_ids.length() == 1 && right.child_ids.length() == 1 && left.child_ids⁅0⁆ == right.child_ids⁅0⁆
                case _:
                    return false
            }
        case Function:
            match right.kind {
                case Function:
                    return type_u32_list_equal(left.child_ids, right.child_ids)
                        && type_u32_list_equal(left.writable_params, right.writable_params)
                case _:
                    return false
            }
        case Tuple:
            match right.kind {
                case Tuple:
                    return type_u32_list_equal(left.child_ids, right.child_ids)
                        && type_u32_list_equal(left.tuple_labels, right.tuple_labels)
                case _:
                    return false
            }
        case Nominal:
            match right.kind {
                case Nominal:
                    return left.declaration.value == right.declaration.value
                        && type_u32_list_equal(left.child_ids, right.child_ids)
                case _:
                    return false
            }
        case AssociatedProjection:
            match right.kind {
                case AssociatedProjection:
                    return left.declaration.value == right.declaration.value
                        && left.binder_id == right.binder_id
                        && left.parameter_index == right.parameter_index
                        && type_u32_list_equal(left.child_ids, right.child_ids)
                else: return false
            }
        case Parameter:
            match right.kind {
                case Parameter:
                    return type_binder_kind_equal(left.binder_kind, right.binder_kind)
                        && left.binder_id == right.binder_id
                        && left.parameter_index == right.parameter_index
                case _:
                    return false
            }
        case Unknown:
            match right.kind {
                case Unknown:
                    return left.unknown_token == right.unknown_token
                case _:
                    return false
            }
        case Error:
            match right.kind {
                case Error:
                    return true
                case _:
                    return false
            }
    }
}

micro type_record_equal(left: TypeRecord, right: TypeRecord) -> bool {
    return type_record_same_kind(left, right)
}

# Match a field declaration against a closed instance in the linked table.
micro type_table_field_matches(table: TypeTable, receiver: TypeId, field: TypeId, actual: TypeId) -> bool {
    if !type_table_is_closed(table, receiver) || !type_table_kind_is_nominal(table, receiver)
        || !type_table_is_closed(table, actual) { return false }
    return type_projection_equal(table, table.records⁅receiver.value as usize⁆, field, actual)
}

private micro type_projection_equal(table: TypeTable, owner: TypeRecord, field: TypeId, actual: TypeId) -> bool {
    if field.value as usize >= table.records.length() { return false }
    if field.value == actual.value { return true }
    let mut pattern: TypeRecord = table.records⁅field.value as usize⁆
    let result: TypeRecord = table.records⁅actual.value as usize⁆
    let children: [u32] = pattern.child_ids
    match pattern.kind {
        case Parameter:
            match type_member_argument(owner.declaration, owner.child_ids, pattern) {
                case Some(argument): return argument.value == actual.value
                case None: return false
            }
        case Optional:
            if children.length() != 1 { return false }
            let child: TypeId = TypeId { value: children⁅0⁆ }
            if table.null_values.contains(type_model(table, actual)) { return type_projection_equal(table, owner, child, actual) }
            match result.kind {
                case Optional:
                    if type_projection_equal(table, owner, child, actual) { return true }
                else: return false
            }
        else: ()
    }
    if children.length() != result.child_ids.length() { return false }
    pattern.child_ids = result.child_ids
    if !type_record_equal(pattern, result) { return false }
    let mut index: usize = 0
    while index < children.length() {
        if !type_projection_equal(table, owner, TypeId { value: children⁅index⁆ }, TypeId { value: result.child_ids⁅index⁆ }) { return false }
        index = index + 1
    }
    return true
}

private micro type_member_argument(owner: TypeDeclId, arguments: [u32], parameter: TypeRecord) -> Option<TypeId> {
    let slot: usize = parameter.parameter_index as usize
    if !type_binder_kind_equal(parameter.binder_kind, TypeDeclaration) || parameter.binder_id != owner.value
        || slot >= arguments.length() { return None }
    return Some(TypeId { value: arguments⁅slot⁆ })
}

# A demand-local extension of a verified table. Existing TypeIds and their
# identities are unchanged. New field types never enter the checked snapshot.
class TypeMemberTypes {
    table: TypeTable
    private _isolated: bool
}

imply TypeMemberTypes {
    micro new(table: TypeTable) -> Self {
        return TypeMemberTypes { table: table, _isolated: false }
    }

    micro field(mut self, owner: TypeDeclId, arguments: [u32], declared: TypeId) -> Option<TypeId> {
        if type_table_is_closed(self.table, declared) { return Some(declared) }
        return self.substitute(owner, arguments, declared)
    }

    private micro substitute(mut self, owner: TypeDeclId, arguments: [u32], id: TypeId) -> Option<TypeId> {
        let mut record: TypeRecord = match type_table_record(self.table, id) {
            case Fine(value): value
            case Fail(_): return None
        }
        match record.kind {
            case Parameter:
                match type_member_argument(owner, arguments, record) {
                    case Some(argument):
                        if type_table_is_closed(self.table, argument) { return Some(argument) }
                        return None
                    case None: return None
                }
            case AssociatedProjection: return None
            case Unknown: return None
            case Error: return None
            else: ()
        }
        let mut changed: bool = false
        let mut children: ArrayList<u32> = ArrayList::new(record.child_ids.length())
        let mut i: usize = 0
        while i < record.child_ids.length() {
            let prior: u32 = record.child_ids⁅i⁆
            if prior >= id.value { return None }
            match self.substitute(owner, arguments, TypeId { value: prior }) {
                case Some(child):
                    if child.value != prior { changed = true }
                    children.push(child.value)
                case None: return None
            }
            i = i + 1
        }
        if !changed { return Some(id) }
        record.child_ids = children.to_array()
        match type_table_lookup(self.table, record) {
            case Some(value): return Some(value)
            case None: ()
        }
        if !self._isolated {
            let mut extended: TypeTable = self.table
            extended.records = copy_type_slots(self.table.records)
            extended.buckets = copy_type_slots(self.table.buckets)
            extended.next_entries = copy_type_slots(self.table.next_entries)
            self.table = extended
            self._isolated = true
        }
        return Some(type_table_intern(self.table, record))
    }
}

private micro copy_type_slots<T>(source: ArrayList<T>) -> ArrayList<T> {
    let mut copy: ArrayList<T> = ArrayList::new(source.length())
    let mut i: usize = 0
    while i < source.length() {
        copy.push(source⁅i⁆)
        i = i + 1
    }
    return copy
}

micro type_hash_mix(current: i64, value: i64) -> i64 {
    return (current * 31 + value) % 1048573
}

micro type_hash_u32_list(current: i64, values: [u32]) -> i64 {
    let mut hash: i64 = type_hash_mix(current, values.length() as i64)
    let mut index: usize = 0
    while index < values.length() {
        hash = type_hash_mix(hash, values⁅index⁆ as i64)
        index = index + 1
    }
    return hash
}

micro type_binder_kind_hash(kind: TypeBinderKind) -> i64 {
    match kind {
        case TypeDeclaration:
            return 11
        case FunctionDeclaration:
            return 13
        case ProtocolMember:
            return 23
        case Implementation:
            return 17
        case Closure:
            return 19
    }
}

micro type_kind_hash(kind: TypeKind) -> i64 {
    match kind {
        case Unit:
            return 23
        case ArraySyntax:
            return 59
        case Reference:
            return 61
        case Pointer:
            return 67
        case Optional:
            return 71
        case Function:
            return 73
        case Tuple:
            return 79
        case Nominal:
            return 83
        case AssociatedProjection:
            return 103
        case Parameter:
            return 89
        case Unknown:
            return 97
        case Error:
            return 101
    }
}

micro type_record_hash(record: TypeRecord) -> i64 {
    let mut hash: i64 = type_kind_hash(record.kind)
    let mut mutable_hash: i64 = 0
    if record.mutable {
        mutable_hash = 1
    }
    match record.kind {
        case ArraySyntax:
            hash = type_hash_u32_list(hash, record.child_ids)
        case Reference:
            hash = type_hash_mix(hash, mutable_hash)
            hash = type_hash_u32_list(hash, record.child_ids)
        case Pointer:
            hash = type_hash_mix(hash, mutable_hash)
            hash = type_hash_u32_list(hash, record.child_ids)
        case Optional:
            hash = type_hash_u32_list(hash, record.child_ids)
        case Function:
            hash = type_hash_u32_list(hash, record.child_ids)
            hash = type_hash_u32_list(hash, record.writable_params)
        case Tuple:
            hash = type_hash_u32_list(hash, record.child_ids)
            hash = type_hash_u32_list(hash, record.tuple_labels)
        case Nominal:
            hash = type_hash_mix(hash, record.declaration.value as i64)
            hash = type_hash_u32_list(hash, record.child_ids)
        case AssociatedProjection:
            hash = type_hash_mix(hash, record.declaration.value as i64)
            hash = type_hash_mix(hash, record.binder_id as i64)
            hash = type_hash_mix(hash, record.parameter_index as i64)
            hash = type_hash_u32_list(hash, record.child_ids)
        case Parameter:
            hash = type_hash_mix(hash, type_binder_kind_hash(record.binder_kind))
            hash = type_hash_mix(hash, record.binder_id as i64)
            hash = type_hash_mix(hash, record.parameter_index as i64)
        case Unknown:
            hash = type_hash_mix(hash, record.unknown_token as i64)
        case _:
            ()
    }
    return hash
}

# 驻留一条类型记录：结构身份相同则复用同一 TypeId，display 不参与相等。
# 未解 Unknown 的 token=0 由表分配独立身份，禁止把不同推断变量合并。
private micro type_table_initial_capacity() -> usize { return 64 }

private micro type_table_lookup(table: TypeTable, key: TypeRecord) -> Option<TypeId> {
    if table.buckets.length() == 0 { return None }
    let bucket: usize = (type_record_hash(key) % table.buckets.length() as i64) as usize
    let mut entry: i64 = table.buckets⁅bucket⁆
    while entry >= 0 {
        let index: usize = entry as usize
        if type_record_equal(table.records⁅index⁆, key) { return Some(TypeId { value: index as u32 }) }
        entry = table.next_entries⁅index⁆
    }
    return None
}

micro type_table_intern(mut table: TypeTable, record: TypeRecord) -> TypeId {
    let mut normalized: TypeRecord = record
    let mut is_unknown: bool = false
    match normalized.kind {
        case Unknown:
            is_unknown = true
        case _:
            ()
    }
    if is_unknown && normalized.unknown_token == 0 {
        table.next_unknown_token = table.next_unknown_token + 1
        normalized.unknown_token = table.next_unknown_token
    }
    if table.buckets.length() == 0 {
        let mut slot: usize = 0
        while slot < type_table_initial_capacity() {
            table.buckets.push(-1)
            slot = slot + 1
        }
    }
    # 每个模块都新建类型表；桶数按实际记录数增长，不能为几条类型就清空 8192 槽。
    if table.records.length() * 4 >= table.buckets.length() * 3 {
        let old_buckets: ArrayList<i64> = table.buckets
        let new_capacity: usize = table.buckets.length() * 2
        let mut grown: ArrayList<i64> = ArrayList::new(new_capacity)
        let mut grow_slot: usize = 0
        while grow_slot < new_capacity {
            grown.push(-1)
            grow_slot = grow_slot + 1
        }
        table.buckets = grown
        let new_capacity_i64: i64 = new_capacity as i64
        let mut old_bucket_index: usize = 0
        while old_bucket_index < old_buckets.length() {
            let mut old_entry: i64 = old_buckets⁅old_bucket_index⁆
            while old_entry >= 0 {
                let record_index: usize = old_entry as usize
                let moved_hash: i64 = type_record_hash(table.records⁅record_index⁆)
                let moved_bucket: usize = (moved_hash % new_capacity_i64) as usize
                let next_entry: i64 = table.next_entries⁅record_index⁆
                table.next_entries⁅record_index⁆ = table.buckets⁅moved_bucket⁆
                table.buckets⁅moved_bucket⁆ = old_entry
                old_entry = next_entry
            }
            old_bucket_index = old_bucket_index + 1
        }
    }
    let hash: i64 = type_record_hash(normalized)
    let bucket: usize = (hash % table.buckets.length() as i64) as usize
    let mut entry: i64 = table.buckets⁅bucket⁆
    while entry >= 0 {
        let record_index: usize = entry as usize
        if type_record_equal(table.records⁅record_index⁆, normalized) {
            return TypeId { value: record_index as u32 }
        }
        entry = table.next_entries⁅record_index⁆
    }
    let new_index: usize = table.records.length()
    table.records.push(normalized)
    table.next_entries.push(table.buckets⁅bucket⁆)
    table.buckets⁅bucket⁆ = new_index as i64
    return TypeId { value: new_index as u32 }
}

micro type_table_error(mut table: TypeTable, display: utf8) -> TypeId {
    return type_table_intern(table, TypeRecord {
        kind: Error,
        child_ids: [],
        writable_params: [], tuple_labels: [],
        mutable: false,
        parameter_index: 0,
        binder_kind: TypeDeclaration,
        binder_id: 0,
        unknown_token: 0,
        declaration: TypeDeclId { value: 0 },
        display: display
    })
}

micro type_table_record(table: TypeTable, id: TypeId) -> Result<TypeRecord, utf8> {
    if id.value >= table.records.length() as u32 {
        return Fail("TypeId 越界")
    }
    return Fine(table.records⁅id.value as usize⁆)
}

# Closed instances can contain only resolved structure, recursively.
micro type_table_is_closed(table: TypeTable, id: TypeId) -> bool {
    if id.value as usize >= table.records.length() {
        return false
    }
    let record: TypeRecord = table.records⁅id.value as usize⁆
    match record.kind {
        case Parameter: return false
        case AssociatedProjection: return false
        case Unknown: return false
        case Error: return false
        case _: ()
    }
    let mut index: usize = 0
    while index < record.child_ids.length() {
        if !type_table_is_closed(table, TypeId { value: record.child_ids⁅index⁆ }) {
            return false
        }
        index = index + 1
    }
    return true
}

micro type_table_function(table: TypeTable, id: TypeId) -> Option<TypeRecord> {
    if !type_table_is_closed(table, id) { return None }
    let record: TypeRecord = table.records⁅id.value as usize⁆
    match record.kind {
        case Function:
            if record.child_ids.length() == 0 { return None }
            let mut i: usize = 0
            while i < record.writable_params.length() {
                let slot: u32 = record.writable_params⁅i⁆
                if slot as usize >= record.child_ids.length() - 1 { return None }
                if i > 0 && record.writable_params⁅i - 1⁆ >= slot { return None }
                i = i + 1
            }
            return Some(record)
        else: return None
    }
}

micro type_table_display(table: TypeTable, id: TypeId) -> utf8 {
    return table.records⁅id.value as usize⁆.display
}

micro type_table_child(table: TypeTable, id: TypeId, index: usize) -> Result<TypeId, utf8> {
    if id.value >= table.records.length() as u32 {
        return Fail("TypeId 越界")
    }
    let children: [u32] = table.records⁅id.value as usize⁆.child_ids
    if index >= children.length() {
        return Fail("类型子项索引越界")
    }
    return Fine(TypeId { value: children⁅index⁆ })
}

micro type_table_child_count(table: TypeTable, id: TypeId) -> usize {
    return table.records⁅id.value as usize⁆.child_ids.length()
}

micro type_table_is_unit(table: TypeTable, id: TypeId) -> bool {
    match table.records⁅id.value as usize⁆.kind {
        case Unit: return true
        else:
            let model: Option<AnalysisModelId> = type_model(table, id)
            return table.unit_values.contains(model) || table.void_values.contains(model)
    }
}

micro type_table_is_char(table: TypeTable, id: TypeId) -> bool {
    return table.characters.contains(type_model(table, id))
}

micro type_table_is_float(table: TypeTable, id: TypeId) -> bool {
    return table.floating.lookup(type_model(table, id)).is_some()
}

micro type_table_is_utf8(table: TypeTable, id: TypeId) -> bool {
    return table.utf8_values.contains(type_model(table, id))
}

micro type_table_is_utf16(table: TypeTable, id: TypeId) -> bool {
    return table.utf16_values.contains(type_model(table, id))
}

micro type_table_is_bool(table: TypeTable, id: TypeId) -> bool {
    return table.truth.contains(type_model(table, id))
}

micro type_table_is_integer(table: TypeTable, id: TypeId) -> bool {
    return table.integers.lookup(type_model(table, id)).is_some()
}

micro type_table_data_pointer(table: TypeTable, id: TypeId) -> Option<TypeRecord> {
    if !type_table_is_closed(table, id) { return None }
    let record: TypeRecord = table.records⁅id.value as usize⁆
    match record.kind {
        case Pointer:
            if record.child_ids.length() != 1 { return None }
            let child: TypeRecord = table.records⁅record.child_ids⁅0⁆ as usize⁆
            match child.kind {
                case Function: return None
                else: return Some(record)
            }
        else: return None
    }
}

private micro type_table_scalar_cast_operand(table: TypeTable, id: TypeId) -> bool {
    return type_table_is_integer(table, id) || type_table_is_float(table, id) || type_table_is_char(table, id)
}

# An address observation is distinct from creating a pointer. The target
# checks that the integer can hold its full pointer representation.
micro type_table_explicit_cast(table: TypeTable, source: TypeId, target: TypeId) -> bool {
    if !type_table_is_closed(table, source) || !type_table_is_closed(table, target) { return false }
    let into: Option<TypeRecord> = type_table_data_pointer(table, target)
    match type_table_data_pointer(table, source) {
        case Some(from):
            match into {
                case Some(to): return from.mutable || !to.mutable
                case None:
                    match table.integers.lookup(type_model(table, target)) {
                        case Some(domain): return !domain.signed
                        case None: return false
                    }
            }
        case None:
            return into.is_none() && type_table_scalar_cast_operand(table, source) && type_table_scalar_cast_operand(table, target)
    }
}

micro type_table_kind_is_nominal(table: TypeTable, id: TypeId) -> bool {
    match table.records⁅id.value as usize⁆.kind {
        case Nominal:
            return true
        case _:
            return false
    }
}

micro type_table_kind_is_array_syntax(table: TypeTable, id: TypeId) -> bool {
    match table.records⁅id.value as usize⁆.kind {
        case ArraySyntax:
            return true
        case _:
            return false
    }
}

micro type_decl_equal(left: TypeDeclId, right: TypeDeclId) -> bool {
    return left.value == right.value
}

micro type_field_equal(left: TypeFieldId, right: TypeFieldId) -> bool {
    return left.declaration.value == right.declaration.value && left.index == right.index
}

micro type_variant_equal(left: TypeVariantId, right: TypeVariantId) -> bool {
    return left.declaration.value == right.declaration.value && left.index == right.index
}

micro variant_field_equal(left: VariantFieldId, right: VariantFieldId) -> bool {
    return left.declaration.value == right.declaration.value && left.variant == right.variant && left.field == right.field
}
