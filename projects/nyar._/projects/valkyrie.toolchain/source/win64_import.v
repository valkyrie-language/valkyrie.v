namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using std.collection.{ArrayList, HashMap};
using std.types.{Result, Fine, Fail};

private micro win64_c_bool(mut builder: X64ModuleBuilder, target: X64FunctionId,
    current: X64BlockId, word: X64ValueId
) -> Result<X64ValueId, utf8> {
    let zero: X64ValueId = match builder.integer_constant(target, current, 0) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    return builder.compare(target, current, NotEqual, I64, word, zero)
}

private micro win64_c_result(mut builder: X64ModuleBuilder, target: X64FunctionId,
    current: X64BlockId, raw: X64ValueId, scalar: Win64CScalar
) -> Result<X64ValueId, utf8> {
    # Only AL is defined for C _Bool. Discard the high bits before
    # normalizing the byte to the internal zero-or-one representation.
    let mut result: X64ValueId = raw
    match scalar {
        case CBoolean:
            let byte: X64ValueId = match builder.integer_cast(target, current, raw, Bool, I64, ZeroExtend) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            result = match win64_c_bool(builder, target, current, byte) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
        case CInteger { domain }:
            if domain.width == 32 {
                result = match builder.integer_cast(target, current, raw, I64, I32, Truncate) {
                    case Fine(value): value
                    case Fail(error): return Fail(error)
                }
            }
        case CDataPointer { ty }: ()
        case StaticBorrow: return Fail("cannot return a borrowed reference from a leaf")
    }
    return Fine(result)
}

micro win64_c_call(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    values: HashMap<u64, NodeValue>, arguments: [u32], ty: TypeId,
    function: MirFunction, entry: Win64Import, context: X64ValueId
) -> Result<X64ValueId, utf8> {
    if entry.declaration.index != function.declaration.index || function.params.length() != arguments.length()
        || entry.parameters.length() != arguments.length() || entry.parameter_types.length() != arguments.length() {
        return Fail("invalid Win64 C declaration or arity")
    }
    if function.return_type.value != ty.value || entry.return_type.value != ty.value { return Fail("C result signature mismatch") }
    let mut args: ArrayList<X64ValueId> = ArrayList::new(arguments.length())
    let mut p: usize = 0
    while p < arguments.length() {
        let parameter: MirParam = function.params⁅p⁆
        let argument: NodeValue = match node_value(values, arguments⁅p⁆) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        if parameter.ty.value != argument.ty.value || entry.parameter_types⁅p⁆.value != argument.ty.value
            || argument.words.length() != 1 { return Fail("C argument signature mismatch") }
        let word: X64ValueId = argument.words⁅0⁆
        match entry.parameters⁅p⁆ {
            case StaticBorrow:
                if entry.static_body.is_none() || !win64_reference_pair(entry) { return Fail("invalid reference loan") }
                args.push(word)
            case CInteger { domain }: args.push(word)
            case CDataPointer { ty }: args.push(word)
            case CBoolean:
                match win64_c_bool(builder, target, current, word) {
                    case Fine(value): args.push(value)
                    case Fail(error): return Fail(error)
                }
        }
        p = p + 1
    }
    let call: Result<X64ValueId, utf8> = match entry.static_body {
        case Some(body):
            if body.borrow_environment {
                if args.length() != 0 { return Fail("unexpected environment parameter") }
                match builder.load(target, current, context, 0, Mem64) {
                    case Fine(env): args.push(env)
                    case Fail(error): return Fail(error)
                }
            }
            builder.call(target, current, body.target, args.to_array())
        case None:
            let symbol: X64ImportId = match builder.declare_import(entry.library, entry.source.symbol) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            builder.call_import(target, current, symbol, args.to_array())
    }
    let raw: X64ValueId = match call {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    return win64_c_result(builder, target, current, raw, entry.result)
}
