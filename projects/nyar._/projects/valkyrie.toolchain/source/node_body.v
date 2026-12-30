namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.language.valkyrie.mir;
using nyar.analysis.integer.{IntegerDomain};
using nyar.language.valkyrie.hir.{LocalId};
using nyar.language.valkyrie.hir.{HirPatternValue};
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using nyar.emitter.native.host.node;
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.collection.{ArrayList, HashMap};

micro node_block(blocks: HashMap<u64, X64BlockId>, id: MirBlockId) -> Result<X64BlockId, utf8> {
    match blocks.get(id.index as u64) {
        case Some(found): return Fine(found)
        case None: return Fail("missing branch destination")
    }
}

private micro node_character_bits(table: TypeTable, ty: TypeId, value: char) -> Result<u64, utf8> {
    if !node_character(table, ty) { return Fail("invalid character carrier") }
    let scalar: u32 = value as u32
    if scalar > 0x10ffff || (scalar >= 0xd800 && scalar <= 0xdfff) { return Fail("invalid Unicode scalar") }
    return Fine(scalar as u64)
}

# Literal patterns are control flow. This checks the verified representation
# and never binds, calls or substitutes a language operator.
micro node_literal_word(table: TypeTable, ty: TypeId, literal: HirPatternValue) -> Result<u64, utf8> {
    match literal {
        case PatternInteger { value }:
            match x64_word_domain(table, ty) {
                case Fine(domain): return x64_integer_bits(value, domain)
                case Fail(error): return Fail(error)
            }
        case PatternChar { value }: return node_character_bits(table, ty, value)
        case PatternBool { value }:
            if !x64_word_boolean(table, ty) { return Fail("invalid bool pattern carrier") }
            if value { return Fine(1) }
            return Fine(0)
        else: return Fail("unsupported literal pattern representation")
    }
}

micro node_terminate(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    blocks: HashMap<u64, X64BlockId>, values: HashMap<u64, NodeValue>, table: TypeTable,
    expected: TypeId, transport: X64InternalReturn, result_area: Option<X64ValueId>, terminator: MirTerminator, mut active: NodeActivation,
    modules: [MirModule], bodies: HashMap<u64, NodeBodyBinding>, mut pending: ArrayList<NodeBody>, records: NodeRecordLayouts
) -> Result<bool, utf8> {
    match terminator {
        case Unreachable: return builder.terminate(target, current, TrapInvalidControl)
        case Raise { value: raised }:
            let payload: NodeValue = match node_value(values, raised) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            let message: NodeValue = NodeValue {ty: node_exception_type(table, payload.ty), words: payload.words}
            let mut span: [X64ValueId] = []
            match node_text_binding(table, message.ty) {
                case Some(item):
                    let data: X64ValueId = match node_text_call(builder, active, modules, bodies, pending, records, table, message.ty, item, item.data, message.words) {
                        case Fine(value): value
                        case Fail(error): return Fail(error)
                    }
                    let size: X64ValueId = match node_text_call(builder, active, modules, bodies, pending, records, table, message.ty, item, item.size, message.words) {
                        case Fine(value): value
                        case Fail(error): return Fail(error)
                    }
                    span = [data, size]
                case None:
                    if node_utf8_span(table, message.ty) && payload.words.length() == 2 {
                        span = payload.words
                    } else {
                        let zero: X64ValueId = match builder.integer_constant(target, current, 0) {
                            case Fine(value): value
                            case Fail(error): return Fail(error)
                        }
                        span = [zero, zero]
                    }
            }
            let failure: X64BlockId = match active.failure_block(builder) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            match builder.store(target, active.current, active.context, 16, Mem64, span⁅0⁆) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
            match builder.store(target, active.current, active.context, 24, Mem64, span⁅1⁆) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
            return builder.terminate(target, active.current, Jump {target: failure})
        case ReturnVoid:
            if !type_table_is_unit(table, expected) { return Fail("invalid void return identity") }
            return x64_write_internal_return(builder, target, current, transport, result_area, [])
        case Return { value: returned }:
            let answer: NodeValue = match node_value(values, returned) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            # The function signature was checked when its target was reserved.
            if answer.ty.value != expected.value { return Fail("invalid return identity") }
            return x64_write_internal_return(builder, target, current, transport, result_area, answer.words)
        case Jump { target: destination }:
            let next: X64BlockId = match node_block(blocks, destination) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            return builder.terminate(target, current, Jump { target: next })
        case CondBranch { condition, then_target, else_target }:
            let test: NodeValue = match node_value(values, condition) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            if test.words.length() != 1 || !x64_word_boolean(table, test.ty) { return Fail("branch requires a boolean word") }
            let yes: X64BlockId = match node_block(blocks, then_target) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let no: X64BlockId = match node_block(blocks, else_target) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            return builder.terminate(target, current, BranchIfZero { condition: test.words⁅0⁆, then_block: no, else_block: yes })
        case LiteralBranch { value, literal, then_target, else_target }:
            let test: NodeValue = match node_value(values, value) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            if test.words.length() != 1 { return Fail("invalid literal pattern carrier") }
            let bits: u64 = match node_literal_word(table, test.ty, literal) {
                case Fine(encoded): encoded
                case Fail(error): return Fail(error)
            }
            let expected_word: X64ValueId = match builder.integer_constant(target, current, bits as i64) {
                case Fine(word): word
                case Fail(error): return Fail(error)
            }
            let equal: X64ValueId = match builder.compare(target, current, Equal, I64, test.words⁅0⁆, expected_word) {
                case Fine(result): result
                case Fail(error): return Fail(error)
            }
            let yes: X64BlockId = match node_block(blocks, then_target) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            let no: X64BlockId = match node_block(blocks, else_target) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            return builder.terminate(target, current, BranchIfZero { condition: equal, then_block: no, else_block: yes })
        else: return Fail("unsupported terminator")
    }
}

# The language verifier proved the position writable at this call. Project
# only exact word areas: never reinterpret a packed field as an address.
private micro node_value_address(mut builder: X64ModuleBuilder, active: NodeActivation, records: NodeRecordLayouts,
    table: TypeTable, values: HashMap<u64, NodeValue>, locals: HashMap<u64, NodeLocal>, block: MirBlock,
    captures: [MirCapture], argument: u32, ty: TypeId, width: usize) -> Result<X64ValueId, utf8> {
    let mut i: usize = 0
    while i < block.instructions.length() {
        let op: MirInstruction = block.instructions⁅i⁆
        i = i + 1
        if op.result != argument { continue }
        if op.ty.value != ty.value || width == 0 { return Fail("invalid borrowed value type") }
        match op.kind {
            case LoadLocal { local, ty: loaded }:
                match locals.get(local.index as u64) {
                    case Some(slot):
                        if slot.ty.value == ty.value && slot.width == width && slot.base.is_some() { return Fine(slot.base.unwrap()) }
                    case None: ()
                }
            case LoadCapture { field }:
                if field.index >= captures.length() { return Fail("invalid borrowed capture") }
                let capture: MirCapture = captures⁅field.index⁆
                if !capture.shared || capture.ty.value != ty.value { return Fail("invalid writable capture") }
                match locals.get(capture.local.index as u64) {
                    case Some(slot):
                        if slot.ty.value == ty.value && slot.width == width && slot.base.is_some() { return Fine(slot.base.unwrap()) }
                    case None: ()
                }
            case FieldGet { object, field }:
                let source: NodeValue = match node_value(values, object) {
                    case Fine(found): found
                    case Fail(error): return Fail(error)
                }
                if !type_table_is_class(table, source.ty) || source.words.length() != 1 { return Fail("non-addressable record projection") }
                let shape: NodeClassLayout = match node_class_layout(records, table, source.ty, field.declaration) {
                    case Fine(found): found
                    case Fail(error): return Fail(error)
                }
                let index: usize = field.index as usize
                if index >= shape.fields.length() || shape.fields⁅index⁆.value != ty.value { return Fail("invalid borrowed field") }
                let start: usize = shape.starts⁅index⁆
                let end: usize = if index + 1 < shape.fields.length() {shape.starts⁅index + 1⁆} else {shape.words}
                if end - start != width { return Fail("invalid borrowed field width") }
                if start == 0 { return Fine(source.words⁅0⁆) }
                let offset: X64ValueId = match builder.integer_constant(active.function, active.current, (start * 8) as i64) {
                    case Fine(found): found
                    case Fail(error): return Fail(error)
                }
                return builder.integer_binary(active.function, active.current, Add, I64, source.words⁅0⁆, offset, Wrap)
            else: ()
        }
        break
    }
    return Fail("missing addressable value position")
}

micro node_operand_words(mut builder: X64ModuleBuilder, active: NodeActivation, locals: HashMap<u64, NodeLocal>,
    block: MirBlock, captures: [MirCapture], writable: [u32], records: NodeRecordLayouts, table: TypeTable, values: HashMap<u64, NodeValue>, arguments: [u32],
    parameters: [TypeId], loans: [usize], aggregate: bool
) -> Result<[X64ValueId], utf8> {
    if parameters.length() != arguments.length() { return Fail("operand arity mismatch") }
    let mut args: ArrayList<X64ValueId> = ArrayList::new(arguments.length())
    let mut next: usize = 0
    let mut a: usize = 0
    while a < arguments.length() {
        let arg: NodeValue = match node_value(values, arguments⁅a⁆) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let ty: TypeId = parameters⁅a⁆
        let width: Result<usize, utf8> = if aggregate { node_value_width(records, table, ty) } else { node_parameter_width(records, table, ty, loans, a) }
        let expected: usize = match width {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        if arg.ty.value != ty.value || arg.words.length() != expected {
            return Fail("operand layout mismatch")
        }
        if next < writable.length() && writable⁅next⁆ as usize == a {
            next = next + 1
            if !type_table_is_class(table, ty) {
                match node_value_address(builder, active, records, table, values, locals, block, captures, arguments⁅a⁆, ty, expected) {
                    case Fine(address): args.push(address)
                    case Fail(error): return Fail(error)
                }
                a = a + 1
                continue
            }
        }
        let mut word: usize = 0
        while word < arg.words.length() {
            args.push(arg.words⁅word⁆)
            word = word + 1
        }
        a = a + 1
    }
    if next != writable.length() { return Fail("invalid writable parameter positions") }
    return Fine(args.to_array())
}

micro node_instruction(mut builder: X64ModuleBuilder, modules: [MirModule], bodies: HashMap<u64, NodeBodyBinding>,
    mut pending: ArrayList<NodeBody>, item: NodeBody, block: MirBlock, current: X64BlockId, entry: X64BlockId,
    records: NodeRecordLayouts, mut locals: HashMap<u64, NodeLocal>, values: HashMap<u64, NodeValue>, instruction: MirInstruction,
    edges: HashMap<u64, NodeProviderEdge>, frame: MirFrameObjects, mut active: NodeActivation
) -> Result<NodeValue, utf8> {
    let table: TypeTable = modules⁅item.module_index⁆.type_table
    let target: X64FunctionId = item.target
    if !type_table_is_closed(table, instruction.ty) { return Fail("open value layout") }
    match instruction.kind {
        case EnumVariant { variant }:
            return node_variant_new(builder, target, current, records, table, values, instruction.ty, variant, [], [])
        case VariantConstruct { variant, field_ids, field_values }:
            return node_variant_new(builder, target, current, records, table, values, instruction.ty, variant, field_ids, field_values)
        case VariantTest { value, variant }:
            let input: NodeValue = match node_value(values, value) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            return node_variant_test(builder, target, current, records, table, instruction.ty, input, variant)
        case VariantField { value, field }:
            let input: NodeValue = match node_value(values, value) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            return node_variant_get(records, table, input, instruction.ty, field)
        case ArrayLiteral { elements }:
            let plan: NodeArrayConstructionPlan = match node_array_construction_plan(records, table, instruction.ty, elements.length()) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let mut base: X64ValueId = match builder.integer_constant(target, active.current, 0) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            if plan.buffer_words != 0 {
                base = match active.reserve(builder, plan.buffer_words) {
                    case Fine(value): value
                    case Fail(error): return Fail(error)
                }
            }
            let mut e: usize = 0
            while e < elements.length() {
                let element: NodeValue = match node_value(values, elements⁅e⁆) {
                    case Fine(value): value
                    case Fail(error): return Fail(error)
                }
                if element.ty.value != plan.element_ty.value { return Fail("array element type mismatch") }
                let displacement: u64 = (e as u64) * (plan.stride as u64)
                if displacement > 2147483647_u64 { return Fail("array element displacement overflow") }
                match node_pointer_store_value(builder, target, active.current, records, table, base, displacement as u32, element, plan.element_ty) {
                    case Fine(_): ()
                    case Fail(error): return Fail(error)
                }
                e = e + 1
            }
            let storage_ref: X64ValueId = match active.reserve(builder, 4) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let capacity_value: X64ValueId = match builder.integer_constant(target, active.current, plan.count as i64) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let stride_value: X64ValueId = match builder.integer_constant(target, active.current, plan.stride as i64) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let alignment_value: X64ValueId = match builder.integer_constant(target, active.current, plan.alignment as i64) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            match builder.store(target, active.current, storage_ref, 0, Mem64, base) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
            match builder.store(target, active.current, storage_ref, 8, Mem64, capacity_value) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
            match builder.store(target, active.current, storage_ref, 16, Mem64, stride_value) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
            match builder.store(target, active.current, storage_ref, 24, Mem64, alignment_value) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
            let array_ref: X64ValueId = match active.reserve(builder, 1) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            match builder.store(target, active.current, array_ref, 0, Mem64, storage_ref) {
                case Fine(_): return Fine(NodeValue { ty: instruction.ty, words: [array_ref] })
                case Fail(error): return Fail(error)
            }
        case ConstUnit:
            if !type_table_is_unit(table, instruction.ty) { return Fail("invalid unit value") }
            return Fine(NodeValue { ty: instruction.ty, words: [] })
        case ConstNullDataPointer:
            if node_data_pointer(table, instruction.ty, false).is_none() { return Fail("invalid null data pointer") }
            match builder.integer_constant(target, current, 0) {
                case Fine(value): return Fine(NodeValue { ty: instruction.ty, words: [value] })
                case Fail(error): return Fail(error)
            }
        case ConstInt { value: exact }:
            let domain: IntegerDomain = match x64_word_domain(table, instruction.ty) {
                case Fine(bound): bound
                case Fail(error): return Fail(error)
            }
            let bits: u64 = match x64_integer_bits(exact, domain) {
                case Fine(encoded): encoded
                case Fail(error): return Fail(error)
            }
            let integer: X64ValueId = match builder.integer_constant(target, current, bits as i64) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            return Fine(NodeValue { ty: instruction.ty, words: [integer] })
        case ConstString { value: text }:
            let section: X64DataId = node_text_data(builder, text)
            let data: X64ValueId = match builder.address_of_data(target, current, section, 0) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let size: X64ValueId = match builder.integer_constant(target, current, text.bytes().length() as i64) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            if node_utf8_span(table, instruction.ty) { return Fine(NodeValue { ty: instruction.ty, words: [data, size] }) }
            let conversion: Utf8Boundary = match node_text_binding(table, instruction.ty) {
                case Some(value): value
                case None: return Fail("missing UTF-8 constructor binding")
            }
            let copy: X64ValueId = match node_copy_literal(builder, active, data, size) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            match node_text_call(builder, active, modules, bodies, pending, records, table, instruction.ty, conversion, conversion.construct, [copy, size]) {
                case Fine(value): return Fine(NodeValue {ty: instruction.ty, words: [value]})
                case Fail(error): return Fail(error)
            }
        case TupleLiteral { elements }:
            let tuple: TypeRecord = table.records⁅instruction.ty.value as usize⁆
            let mut children: ArrayList<TypeId> = ArrayList::new(elements.length())
            let mut i: usize = 0
            while i < tuple.child_ids.length() {
                children.push(TypeId { value: tuple.child_ids⁅i⁆ })
                i = i + 1
            }
            match node_operand_words(builder, active, locals, block, modules⁅item.module_index⁆.functions⁅item.function_index⁆.captures, [], records, table, values, elements, children.to_array(), [], true) {
                case Fine(words): return Fine(NodeValue { ty: instruction.ty, words: words })
                case Fail(error): return Fail(error)
            }
        case TupleField { object, index }:
            let source: NodeValue = match node_value(values, object) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let tuple: TypeRecord = table.records⁅source.ty.value as usize⁆
            let mut start: usize = 0
            let mut i: usize = 0
            while i <= index as usize {
                let child: TypeId = TypeId { value: tuple.child_ids⁅i⁆ }
                let width: usize = match node_value_width(records, table, child) {
                    case Fine(size): size
                    case Fail(error): return Fail(error)
                }
                if start > source.words.length() || width > source.words.length() - start { return Fail("invalid tuple carrier") }
                if i == index as usize {
                    let mut words: ArrayList<X64ValueId> = ArrayList::new(width)
                    while words.length() < width { words.push(source.words⁅start + words.length()⁆) }
                    return Fine(NodeValue { ty: child, words: words.to_array() })
                }
                start = start + width
                i = i + 1
            }
            return Fail("invalid tuple position")
        case StructNew { declaration, field_ids, field_values }:
            if type_table_is_class(table, instruction.ty) {
                let mut frame_local: bool = false
                let mut i: usize = 0
                while i < frame.constructors.length() {
                    if frame.constructors⁅i⁆ == instruction.result {
                        frame_local = true
                    }
                    i = i + 1
                }
                return node_class_new(builder, active, frame_local, records, table, values, instruction.ty, declaration, field_ids, field_values)
            }
            return node_record_new(builder, target, current, records, table, values, instruction.ty, declaration, field_ids, field_values)
        case FieldGet { object, field }:
            let source: NodeValue = match node_value(values, object) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            if type_table_is_class(table, source.ty) {
                return node_class_access(builder, target, current, records, table, source, field, instruction.ty, None)
            }
            return node_record_get(builder, target, current, records, table, source, field, instruction.ty)
        case FieldReplace { object, field, value }:
            let receiver: NodeValue = match node_value(values, object) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            if type_table_is_class(table, receiver.ty) { return Fail("expected a value record") }
            let assigned: NodeValue = match node_value(values, value) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            return node_record_replace(builder, target, current, records, table, receiver, field, assigned)
        case FieldSet { object, field, value }:
            let receiver: NodeValue = match node_value(values, object) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            if !type_table_is_class(table, receiver.ty) { return Fail("unsupported value field write") }
            let assigned: NodeValue = match node_value(values, value) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            return node_class_access(builder, target, current, records, table, receiver, field, instruction.ty, Some(assigned))
        case ConstChar { value: character }:
            let scalar: u64 = match node_character_bits(table, instruction.ty, character) {
                case Fine(bits): bits
                case Fail(error): return Fail(error)
            }
            match builder.integer_constant(target, current, scalar as i64) {
                case Fine(word): return Fine(NodeValue {ty: instruction.ty, words: [word]})
                case Fail(error): return Fail(error)
            }
        case ConstBool { value: literal }:
            if !x64_word_boolean(table, instruction.ty) { return Fail("invalid bool carrier") }
            let mut bits_bool: i64 = 0
            if literal { bits_bool = 1 }
            let flag: X64ValueId = match builder.integer_constant(target, current, bits_bool) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            return Fine(NodeValue { ty: instruction.ty, words: [flag] })
        case LoadLocal { local, ty }:
            return node_load_local(builder, target, current, locals, local, ty)
        case LoadCapture { field }:
            let capture: MirCapture = modules⁅item.module_index⁆.functions⁅item.function_index⁆.captures⁅field.index⁆
            return node_load_local(builder, target, current, locals, capture.local, instruction.ty)
        case StoreCapture { field, value }:
            let capture: MirCapture = modules⁅item.module_index⁆.functions⁅item.function_index⁆.captures⁅field.index⁆
            let input: NodeValue = match node_value(values, value) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            if !capture.shared || input.ty.value != capture.ty.value { return Fail("invalid shared capture assignment") }
            match node_store_local(builder, target, entry, current, locals, capture.local, input) {
                case Fine(_): return Fine(input)
                case Fail(error): return Fail(error)
            }
        case StoreLocal { local, value, ty }:
            let assigned: NodeValue = match node_value(values, value) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            if assigned.ty.value != ty.value { return Fail("stored value type mismatch") }
            match node_store_local(builder, target, entry, current, locals, local, assigned) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
            return Fine(assigned)
        case PointerLoad { pointer }:
            let address: NodeValue = match node_value(values, pointer) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            return node_pointer_load(builder, target, current, records, table, address, instruction.ty)
        case PointerStore { pointer, value }:
            let address: NodeValue = match node_value(values, pointer) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            let input: NodeValue = match node_value(values, value) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            return node_pointer_store(builder, target, current, records, table, address, input, instruction.ty)
        case Cast { value, ty }:
            if instruction.ty.value != ty.value { return Fail("inconsistent cast destination") }
            let input: NodeValue = match node_value(values, value) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            if node_data_pointer(table, input.ty, false).is_some() { return node_pointer_cast(table, input, ty) }
            return x64_word_cast(builder, target, current, table, input, ty)
        case InvokeDirect { declaration, arguments }:
            let loans: [MirFrameArgument] = match frame.calls.get(instruction.result) {
                case Some(found): found
                case None: []
            }
            let binding: NodeBodyBinding = match bodies.get(declaration.index as u64) {
                case Some(bound): bound
                case None: return Fail("missing call binding")
            }
            if binding.ambiguous { return Fail("ambiguous callable instance") }
            let module: MirModule = modules⁅binding.module_index⁆
            let function: MirFunction = module.functions⁅binding.function_index⁆
            match binding.external_import {
                case Some(entry):
                    if win64_reference_pair(entry) {
                        if entry.static_body.is_none() || loans.length() != 2 { return Fail("missing static reference loans") }
                        let mut index: usize = 0
                        while index < loans.length() {
                            if loans⁅index⁆.position != index || loans⁅index⁆.ty.value != entry.parameter_types⁅index⁆.value {
                                return Fail("invalid reference loan identity")
                            }
                            index = index + 1
                        }
                    }
                    else if loans.length() != 0 { return Fail("frame reference cannot cross an external call") }
                    let word: X64ValueId = match win64_c_call(builder, target, current, values, arguments, instruction.ty, function, entry, active.context) {
                        case Fine(value): value
                        case Fail(error): return Fail(error)
                    }
                    return Fine(NodeValue { ty: instruction.ty, words: [word] })
                case None: if function.implementation.c_import().is_some() { return Fail("unplanned external call") }
            }
            let selected: Option<NodeProviderEdge> = edges.get(declaration.index as u64)
            let required_result: TypeId = match selected {
                case Some(edge): edge.contract.return_type
                case None: function.return_type
            }
            if instruction.ty.value != required_result.value { return Fail("inconsistent call result type") }
            let callee: X64FunctionId = match demand_node_target(builder, modules, bodies, pending, records, declaration, Some(loans), selected) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let params: [MirParam] = match selected {
                case None: function.params
                case Some(edge):
                    if edge.implementation.index != function.declaration.index || edge.contract.params.length() != function.params.length() {
                        return Fail("changed representation call edge")
                    }
                    if !node_provider_records_match(records, table, edge, function) { return Fail("provider representation layout mismatch") }
                    edge.contract.params
            }
            let mut writable: ArrayList<u32> = ArrayList::new(0)
            let mut parameters: ArrayList<TypeId> = ArrayList::new(params.length())
            let mut p: usize = 0
            while p < params.length() {
                if params⁅p⁆.is_mutable != function.params⁅p⁆.is_mutable { return Fail("provider permission mismatch") }
                if params⁅p⁆.is_mutable { writable.push(p as u32) }
                parameters.push(params⁅p⁆.ty)
                p = p + 1
            }
            let mut positions: ArrayList<usize> = ArrayList::new(loans.length())
            p = 0
            while p < loans.length() {
                positions.push(loans⁅p⁆.position)
                p = p + 1
            }
            let args: [X64ValueId] = match node_operand_words(builder, active, locals, block, modules⁅item.module_index⁆.functions⁅item.function_index⁆.captures, writable.to_array(), records, table, values, arguments, parameters.to_array(), positions.to_array(), false) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let transport: X64InternalReturn = match node_return_transport(records, table, function.return_type) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let empty: X64ValueId = match builder.integer_constant(target, current, 0) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let physical: [X64ValueId] = node_call_arguments(active.context, empty, args)
            let input: X64InternalCallInput = match x64_prepare_internal_call(builder, target, current, transport, physical) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let result: Option<X64ValueId> = match builder.call_local(target, current, callee, input.arguments) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            match active.check_call(builder) {
                case Fine(next): return node_receive_call(builder, target, next, instruction.ty, transport, input.area, result)
                case Fail(error): return Fail(error)
            }
        case Closure { declaration, captures }:
            if !node_function_value(table, instruction.ty) { return Fail("invalid function carrier") }
            let body: X64FunctionId = match demand_node_target(builder, modules, bodies, pending, records, declaration, None, edges.get(declaration.index as u64)) {
                case Fine(id): id
                case Fail(error): return Fail(error)
            }
            let address: X64ValueId = match builder.address_of_function(target, current, body) {
                case Fine(id): id
                case Fail(error): return Fail(error)
            }
            match node_capture_environment(builder, active, locals, captures) {
                case Fine(environment): return Fine(NodeValue {ty: instruction.ty, words: [address, environment]})
                case Fail(error): return Fail(error)
            }
        case InvokeValue { callee, arguments }:
            let callback: NodeValue = match node_value(values, callee) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            if !node_function_value(table, callback.ty) || callback.words.length() != 2 { return Fail("invalid indirect callee") }
            let signature: TypeRecord = match type_table_function(table, callback.ty) {
                case Some(value): value
                case None: return Fail("invalid callback signature")
            }
            if signature.child_ids.length() != arguments.length() + 1 { return Fail("indirect call arity mismatch") }
            if signature.child_ids⁅arguments.length()⁆ != instruction.ty.value {
                return Fail("unsupported indirect return layout")
            }
            let transport: X64InternalReturn = match node_return_transport(records, table, instruction.ty) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let mut parameters: ArrayList<TypeId> = ArrayList::new(arguments.length())
            let mut p: usize = 0
            while p < arguments.length() {
                parameters.push(TypeId { value: signature.child_ids⁅p⁆ })
                p = p + 1
            }
            let loans: [MirFrameArgument] = match frame.calls.get(instruction.result) {
                case Some(found): found
                case None: []
            }
            let positions: [usize] = match mir_indirect_positions(table, signature, loans) {
                case Fine(found): found
                case Fail(error): return Fail(error)
            }
            let args: [X64ValueId] = match node_operand_words(builder, active, locals, block, modules⁅item.module_index⁆.functions⁅item.function_index⁆.captures, signature.writable_params, records, table, values, arguments, parameters.to_array(), positions, false) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let physical: [X64ValueId] = node_call_arguments(active.context, callback.words⁅1⁆, args)
            let input: X64InternalCallInput = match x64_prepare_internal_call(builder, target, current, transport, physical) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let result: Option<X64ValueId> = match builder.call_indirect(target, current, callback.words⁅0⁆, input.arguments, transport.register_result()) {
                case Fine(id): id
                case Fail(error): return Fail(error)
            }
            match active.check_call(builder) {
                case Fine(next): return node_receive_call(builder, target, next, instruction.ty, transport, input.area, result)
                case Fail(error): return Fail(error)
            }
        else: return Fail("unsupported instruction")
    }
}

private micro node_receive_call(mut builder: X64ModuleBuilder, target: X64FunctionId, block: X64BlockId,
    ty: TypeId, transport: X64InternalReturn, area: Option<X64ValueId>, result: Option<X64ValueId>
) -> Result<NodeValue, utf8> {
    match x64_receive_internal_return(builder, target, block, transport, area, result) {
        case Fine(words): return Fine(NodeValue { ty: ty, words: words })
        case Fail(error): return Fail(error)
    }
}

micro project_node_body(mut builder: X64ModuleBuilder, modules: [MirModule], bodies: HashMap<u64, NodeBodyBinding>, mut pending: ArrayList<NodeBody>, item: NodeBody, records: NodeRecordLayouts, edges: HashMap<u64, NodeProviderEdge>, library: utf8) -> Result<bool, utf8> {
    let function: MirFunction = modules⁅item.module_index⁆.functions⁅item.function_index⁆
    let table: TypeTable = modules⁅item.module_index⁆.type_table
    let frame: MirFrameObjects = item.frame
    let target: X64FunctionId = item.target
    let first: MirBlockId = match function.entry_block {
        case Some(id): id
        case None: return Fail("missing body entry")
    }
    let entry: X64BlockId = match builder.create_block(target) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut blocks: HashMap<u64, X64BlockId> = HashMap::new(function.blocks.length())
    let mut entry_position: usize = function.blocks.length()
    let mut b: usize = 0
    while b < function.blocks.length() {
        let body: MirBlock = function.blocks⁅b⁆
        let destination: X64BlockId = match builder.create_block(target) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        if body.id.index == first.index { entry_position = b }
        if blocks.insert(body.id.index as u64, destination).is_some() { return Fail("duplicate block") }
        b = b + 1
    }
    if entry_position == function.blocks.length() { return Fail("unreachable entry") }
    let transport: X64InternalReturn = item.return_transport
    let first_parameter: u32 = transport.result_parameter_count()
    let mut area: Option<X64ValueId> = None
    if first_parameter != 0 {
        match builder.parameter(target, entry, 0, I64) {
            case Fine(address): area = Some(address)
            case Fail(error): return Fail(error)
        }
    }
    let mut locals: HashMap<u64, NodeLocal> = HashMap::new(function.local_count)
    let context: X64ValueId = match builder.parameter(target, entry, first_parameter, I64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let environment: X64ValueId = match builder.parameter(target, entry, first_parameter + 1 as u32, I64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut active: NodeActivation = NodeActivation {library: library, function: target, context: context,
        environment: environment, current: entry, failure: None, transport: transport}
    match node_enter(builder, target, entry, function, table, records, locals, first_parameter + 2 as u32, frame.parameters) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    match node_bind_captures(builder, active, function, table, records, locals) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    # A back edge to the MIR entry must never rebind arguments or shared cells.
    match builder.terminate(target, active.current, Jump {target: blocks.get(first.index as u64).unwrap()}) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    let mut values: HashMap<u64, NodeValue> = HashMap::new(function.value_count as usize)
    b = 0
    while b < function.blocks.length() {
        # Entry-local storage must exist before projecting any successor.
        let mut position: usize = b
        if b == 0 { position = entry_position }
        else if b <= entry_position { position = b - 1 }
        let body: MirBlock = function.blocks⁅position⁆
        match blocks.get(body.id.index as u64) {
            case None: ()
            case Some(current):
                active.current = current
                let mut i: usize = 0
                while i < body.instructions.length() {
                    let instruction: MirInstruction = body.instructions⁅i⁆
                    let projected: NodeValue = match node_instruction(builder, modules, bodies, pending, item, body, active.current, entry, records, locals, values, instruction, edges, frame, active) {
                        case Fine(value): value
                        case Fail(error): return Fail(error ++ ": " ++ function.symbol)
                    }
                    if projected.ty.value != instruction.ty.value {
                        return Fail("projected value type mismatch: " ++ function.symbol)
                    }
                    if values.insert(instruction.result as u64, projected).is_some() { return Fail("duplicate SSA definition") }
                    i = i + 1
                }
                match node_terminate(builder, target, active.current, blocks, values, table, function.return_type, transport, area, body.terminator, active, modules, bodies, pending, records) {
                    case Fine(_): ()
                    case Fail(error): return Fail(error)
                }
        }
        b = b + 1
    }
    return Fine(true)
}

private micro node_provider_records_match(records: NodeRecordLayouts, table: TypeTable,
    edge: NodeProviderEdge, implementation: MirFunction) -> bool {
    let mut i: usize = 0
    while i < edge.representations.length() {
        let position: usize = edge.representations⁅i⁆.position
        if position > edge.contract.params.length() || edge.contract.params.length() != implementation.params.length() { return false }
        let result_slot: bool = position == edge.contract.params.length()
        let source: TypeId = if result_slot { edge.contract.return_type } else { edge.contract.params⁅position⁆.ty }
        let target: TypeId = if result_slot { implementation.return_type } else { implementation.params⁅position⁆.ty }
        let source_owner: TypeDeclId = table.records⁅source.value as usize⁆.declaration
        let target_owner: TypeDeclId = table.records⁅target.value as usize⁆.declaration
        let layout: NodeRecord = match node_record_layout(records, table, source, source_owner) {
            case Fine(value): value
            case Fail(_): return false
        }
        if layout.owner.value != target_owner.value { return false }
        let offered: NodeRecord = match node_record_layout(records, table, target, target_owner) {
            case Fine(value): value
            case Fail(_): return false
        }
        if offered.owner.value != layout.owner.value || offered.layout.words != layout.layout.words
            || offered.layout.fields.length() != layout.layout.fields.length() { return false }
        if layout.field_types.length() != offered.field_types.length() { return false }
        let mut field: usize = 0
        while field < layout.field_types.length() {
            if layout.field_types⁅field⁆.value != offered.field_types⁅field⁆.value { return false }
            if layout.starts⁅field⁆ != offered.starts⁅field⁆ { return false }
            field = field + 1
        }
        field = 0
        while field < layout.layout.fields.length() {
            let a: X64WordField = layout.layout.fields⁅field⁆
            let b: X64WordField = offered.layout.fields⁅field⁆
            if a.word != b.word || a.shift != b.shift || a.bits != b.bits { return false }
            field = field + 1
        }
        i = i + 1
    }
    return true
}
