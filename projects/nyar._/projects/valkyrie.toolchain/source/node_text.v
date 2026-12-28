namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.hir.{DeclarationId};
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using nyar.emitter.native.host.node;
using std.collection.{ArrayList, HashMap};
using std.types.{Result, Fine, Fail, Option, Some, None};

micro node_exception_type(table: TypeTable, ty: TypeId) -> TypeId {
    let shape: TypeRecord = table.records⁅ty.value as usize⁆
    match shape.kind {
        case Tuple:
            if shape.child_ids.length() == 1 { return TypeId {value: shape.child_ids⁅0⁆} }
        else: ()
    }
    return ty
}

micro node_text_binding(table: TypeTable, ty: TypeId) -> Option<Utf8Boundary> {
    if !type_table_is_class(table, ty) || !type_table_is_utf8(table, ty) { return None }
    let owner: TypeDeclId = table.records⁅ty.value as usize⁆.declaration
    let mut i: usize = 0
    while i < table.utf8_boundaries.length() {
        let item: Utf8Boundary = table.utf8_boundaries⁅i⁆
        if item.owner.value == owner.value { return Some(item) }
        i = i + 1
    }
    return None
}

micro node_text_dependencies(table: TypeTable, body: MirFunction, root: bool) -> [DeclarationId] {
    let mut calls: ArrayList<DeclarationId> = ArrayList::new(0)
    if table.utf8_boundaries.length() == 0 { return calls.to_array() }
    let mut i: usize = 0
    while root && i < body.params.length() {
        match node_text_binding(table, body.params⁅i⁆.ty) {
            case Some(item): calls.push(DeclarationId {index: item.construct})
            case None: ()
        }
        i = i + 1
    }
    let mut b: usize = 0
    while b < body.blocks.length() {
        let block: MirBlock = body.blocks⁅b⁆
        i = 0
        while i < block.instructions.length() {
            let op: MirInstruction = block.instructions⁅i⁆
            match op.kind {
                case ConstString { value }:
                    match node_text_binding(table, op.ty) {
                        case Some(item): calls.push(DeclarationId {index: item.construct})
                        case None: ()
                    }
                else: ()
            }
            i = i + 1
        }
        match block.terminator {
            case Raise { value }:
                let mut j: usize = 0
                while j < body.blocks.length() {
                    let source: MirBlock = body.blocks⁅j⁆
                    i = 0
                    while i < source.instructions.length() {
                        let op: MirInstruction = source.instructions⁅i⁆
                        if op.result == value {
                            match node_text_binding(table, node_exception_type(table, op.ty)) {
                                case Some(item):
                                    calls.push(DeclarationId {index: item.data})
                                    calls.push(DeclarationId {index: item.size})
                                case None: ()
                            }
                        }
                        i = i + 1
                    }
                    j = j + 1
                }
            else: ()
        }
        b = b + 1
    }
    return calls.to_array()
}

private micro node_byte_address(table: TypeTable, ty: TypeId, owner: TypeDeclId, write: bool) -> bool {
    match type_table_data_pointer(table, ty) {
        case Some(pointer):
            let child: TypeId = TypeId {value: pointer.child_ids⁅0⁆}
            if pointer.mutable != write || !type_table_kind_is_nominal(table, child) { return false }
            if table.records⁅child.value as usize⁆.declaration.value != owner.value { return false }
            match x64_word_domain(table, child) {
                case Fine(domain): return !domain.signed && domain.width == 8
                case Fail(_): return false
            }
        case None: return false
    }
}

private micro node_byte_count(table: TypeTable, ty: TypeId) -> bool {
    match x64_word_domain(table, ty) {
        case Fine(domain): return !domain.signed && domain.width == 64
        case Fail(_): return false
    }
}

private micro node_scalar_call(mut builder: X64ModuleBuilder, mut active: NodeActivation, target: X64FunctionId, args: [X64ValueId]) -> Result<X64ValueId, utf8> {
    let zero: X64ValueId = match builder.integer_constant(active.function, active.current, 0) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let result: Option<X64ValueId> = match builder.call_local(active.function, active.current, target, node_call_arguments(active.context, zero, args)) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if result.is_none() { return Fail("expected one return word") }
    match active.check_call(builder) {
        case Fine(_): return Fine(result.unwrap())
        case Fail(error): return Fail(error)
    }
}

micro node_text_call(mut builder: X64ModuleBuilder, mut active: NodeActivation, modules: [MirModule], bodies: HashMap<u64, NodeBodyBinding>,
    mut pending: ArrayList<NodeBody>, records: NodeRecordLayouts, table: TypeTable, ty: TypeId, item: Utf8Boundary, id: usize, args: [X64ValueId]
) -> Result<X64ValueId, utf8> {
    let binding: NodeBodyBinding = match bodies.get(id as u64) {
        case Some(value): value
        case None: return Fail("missing text conversion body")
    }
    let body: MirFunction = modules⁅binding.module_index⁆.functions⁅binding.function_index⁆
    if !body.implementation.has_body() || body.declaration.index != id || body.captures.length() != 0 { return Fail("invalid text conversion body") }
    let mut loans: ArrayList<MirFrameArgument> = ArrayList::new(1)
    if id == item.construct {
        if body.params.length() != 2 || body.return_type.value != ty.value || args.length() != 2 { return Fail("invalid text constructor") }
        if !node_byte_address(table, body.params⁅0⁆.ty, item.byte_type, true) || !node_byte_count(table, body.params⁅1⁆.ty) { return Fail("invalid text span") }
    }
    else {
        if body.params.length() != 1 || body.params⁅0⁆.ty.value != ty.value || args.length() != 1 { return Fail("invalid text borrow") }
        if id == item.data {
            if !node_byte_address(table, body.return_type, item.byte_type, false) { return Fail("invalid text address") }
        }
        else if id != item.size || !node_byte_count(table, body.return_type) { return Fail("invalid text size") }
        loans.push(MirFrameArgument {position: 0, ty: ty, writable: false})
    }
    let target: X64FunctionId = match demand_node_body(builder, modules, bodies, pending, records, body.declaration, loans.to_array()) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    return node_scalar_call(builder, active, target, args)
}

# A constant segment is never writable. N-API copies exactly count bytes
# into a buffer kept alive by the callback, including embedded NULs.
micro node_copy_literal(mut builder: X64ModuleBuilder, mut active: NodeActivation, data: X64ValueId, count: X64ValueId) -> Result<X64ValueId, utf8> {
    let target: X64FunctionId = active.function
    let block: X64BlockId = active.current
    let copy: X64ImportId = match builder.declare_import(active.library, "napi_create_buffer_copy") {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let host: X64ValueId = match builder.load(target, block, active.context, 0, Mem64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let failure: X64BlockId = match active.failure_block(builder) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let output: X64ValueId = match builder.stack_area(target, block, 1) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let handle: X64ValueId = match builder.stack_area(target, block, 1) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    match node_checked_call(builder, target, block, failure, copy, [host, count, data, output, handle]) {
        case Fine(next): active.current = next
        case Fail(error): return Fail(error)
    }
    return builder.load(target, active.current, output, 0, Mem64)
}

micro node_export_target(mut builder: X64ModuleBuilder, modules: [MirModule], bodies: HashMap<u64, NodeBodyBinding>,
    mut pending: ArrayList<NodeBody>, records: NodeRecordLayouts, table: TypeTable, function: MirFunction, library: utf8
) -> Result<X64FunctionId, utf8> {
    let mut loans: ArrayList<MirFrameArgument> = ArrayList::new(0)
    let mut params: ArrayList<X64Scalar> = ArrayList::new(2)
    params.push(I64)
    params.push(I64)
    let mut p: usize = 0
    while p < function.params.length() {
        let ty: TypeId = function.params⁅p⁆.ty
        params.push(I64)
        if node_text_binding(table, ty).is_some() {
            loans.push(MirFrameArgument {position: p, ty: ty, writable: false})
            params.push(I64)
        }
        else if node_utf8_span(table, ty) { params.push(I64) }
        p = p + 1
    }
    let callee: X64FunctionId = match demand_node_body(builder, modules, bodies, pending, records, function.declaration, loans.to_array()) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if loans.length() == 0 { return Fine(callee) }
    let transport: X64InternalReturn = x64_internal_return(1).unwrap()
    let target: X64FunctionId = builder.declare_function(X64Signature {parameters: params.to_array(), returns: transport.register_result()})
    let entry: X64BlockId = match builder.create_block(target) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut inputs: ArrayList<X64ValueId> = ArrayList::new(params.length())
    while inputs.length() < params.length() {
        match builder.parameter(target, entry, inputs.length() as u32, I64) {
            case Fine(value): inputs.push(value)
            case Fail(error): return Fail(error)
        }
    }
    let mut active: NodeActivation = NodeActivation {library: library, function: target, current: entry, context: inputs⁅0⁆,
        environment: inputs⁅1⁆, failure: None, transport: transport}
    let mut args: ArrayList<X64ValueId> = ArrayList::new(function.params.length())
    p = 0
    let mut cursor: usize = 2
    while p < function.params.length() {
        let ty: TypeId = function.params⁅p⁆.ty
        match node_text_binding(table, ty) {
            case Some(item):
                match node_text_call(builder, active, modules, bodies, pending, records, table, ty, item, item.construct, [inputs⁅cursor⁆, inputs⁅cursor + 1⁆]) {
                    case Fine(value): args.push(value)
                    case Fail(error): return Fail(error)
                }
                cursor = cursor + 2
            case None:
                args.push(inputs⁅cursor⁆)
                cursor = cursor + 1
                if node_utf8_span(table, ty) {
                    args.push(inputs⁅cursor⁆)
                    cursor = cursor + 1
                }
        }
        p = p + 1
    }
    let answer: X64ValueId = match node_scalar_call(builder, active, callee, args.to_array()) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    match builder.terminate(target, active.current, ReturnValue {value: answer}) {
        case Fine(_): return Fine(target)
        case Fail(error): return Fail(error)
    }
}
