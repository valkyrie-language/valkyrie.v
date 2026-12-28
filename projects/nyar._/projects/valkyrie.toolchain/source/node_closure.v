namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using std.collection.{ArrayList, HashMap};
using std.types.{Result, Fine, Fail, Option, Some, None};

# A field holds a pointer to its cell. Forwarded mutable captures preserve the
# original cell identity. Immutable fields receive a copy at construction.
micro node_bind_captures(mut builder: X64ModuleBuilder, mut active: NodeActivation, function: MirFunction,
    table: TypeTable, records: NodeRecordLayouts, mut locals: HashMap<u64, NodeLocal>
) -> Result<bool, utf8> {
    let mut i: usize = 0
    while i < function.captures.length() {
        let field: MirCapture = function.captures⁅i⁆
        let width: usize = match node_value_width(records, table, field.ty) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let displacement: i32 = match x64_word_offset(i) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let address: X64ValueId = match builder.load(active.function, active.current, active.environment, displacement, Mem64) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let slot: NodeLocal = NodeLocal {ty: field.ty, base: Some(address), width: width}
        if locals.insert(field.local.index as u64, slot).is_some() { return Fail("duplicate capture slot") }
        i = i + 1
    }
    # Shared cells must dominate every access, including paths that assign
    # before constructing a closure, or that construct no closure at all.
    let mut shared: HashMap<u64, bool> = HashMap::new(0)
    let mut b: usize = 0
    while b < function.blocks.length() {
        let code: [MirInstruction] = function.blocks⁅b⁆.instructions
        i = 0
        while i < code.length() {
            match code⁅i⁆.kind {
                case Closure { declaration, captures }:
                    let mut j: usize = 0
                    while j < captures.length() {
                        let field: MirCapture = captures⁅j⁆
                        j = j + 1
                        if !field.shared { continue }
                        let key: u64 = field.source.index as u64
                        if shared.insert(key, true).is_some() { continue }
                        # Verified scoped captures share the original caller position.
                        if field.source.index < function.params.length() {
                            if node_borrowed_value(table, function.params⁅field.source.index⁆) { continue }
                        }
                        let mut forwarded: bool = false
                        let mut c: usize = 0
                        while c < function.captures.length() {
                            if function.captures⁅c⁆.local.index == field.source.index {
                                if !function.captures⁅c⁆.shared { return Fail("immutable capture cannot become shared") }
                                forwarded = true
                            }
                            c = c + 1
                        }
                        if forwarded { continue }
                        let width: usize = match node_value_width(records, table, field.ty) {
                            case Fine(size): size
                            case Fail(error): return Fail(error)
                        }
                        let base: X64ValueId = match active.reserve(builder, width) {
                            case Fine(value): value
                            case Fail(error): return Fail(error)
                        }
                        let mut initial: Option<NodeValue> = None
                        if locals.contains_key(key) {
                            match node_load_local(builder, active.function, active.current, locals, field.source, field.ty) {
                                case Fine(value): initial = Some(value)
                                case Fail(error): return Fail(error)
                            }
                        }
                        locals.insert(key, NodeLocal {ty: field.ty, base: Some(base), width: width})
                        if initial.is_some() {
                            match node_store_local(builder, active.function, active.current, active.current, locals, field.source, initial.unwrap()) {
                                case Fine(_): ()
                                case Fail(error): return Fail(error)
                            }
                        }
                    }
                else: ()
            }
            i = i + 1
        }
        b = b + 1
    }
    return Fine(true)
}

micro node_capture_environment(mut builder: X64ModuleBuilder, mut active: NodeActivation,
    locals: HashMap<u64, NodeLocal>, captures: [MirCapture]
) -> Result<X64ValueId, utf8> {
    if captures.length() == 0 { return builder.integer_constant(active.function, active.current, 0) }
    let base: X64ValueId = match active.reserve(builder, captures.length()) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut i: usize = 0
    while i < captures.length() {
        let field: MirCapture = captures⁅i⁆
        let slot: NodeLocal = match locals.get(field.source.index as u64) {
            case Some(found): found
            case None: return Fail("missing captured local")
        }
        if slot.ty.value != field.ty.value || slot.base.is_none() { return Fail("invalid capture storage") }
        let mut address: X64ValueId = slot.base.unwrap()
        if !field.shared {
            address = match active.reserve(builder, slot.width) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let mut j: usize = 0
            while j < slot.width {
                let offset: i32 = match x64_word_offset(j) {
                    case Fine(value): value
                    case Fail(error): return Fail(error)
                }
                let word: X64ValueId = match builder.load(active.function, active.current, slot.base.unwrap(), offset, Mem64) {
                    case Fine(value): value
                    case Fail(error): return Fail(error)
                }
                match builder.store(active.function, active.current, address, offset, Mem64, word) {
                    case Fine(_): ()
                    case Fail(error): return Fail(error)
                }
                j = j + 1
            }
        }
        let displacement: i32 = match x64_word_offset(i) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        match builder.store(active.function, active.current, base, displacement, Mem64, address) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        i = i + 1
    }
    return Fine(base)
}
