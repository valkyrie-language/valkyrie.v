namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using nyar.emitter.native.host.node;
using std.collection.{ArrayList, HashMap};
using std.types.{Result, Fine, Fail, Option, Some, None};

# The Node callback owns a handle scope. Unexposed buffers are rooted there,
# even when their creating V activation has returned. No callback exports an
# address or a function value. A pending failure unwinds every internal call
# before the caller can read its return area.
class NodeActivation {
    library: utf8
    function: X64FunctionId
    context: X64ValueId
    environment: X64ValueId
    current: X64BlockId
    failure: Option<X64BlockId>
    transport: X64InternalReturn
}

imply NodeActivation {
    micro failure_block(mut self, mut builder: X64ModuleBuilder) -> Result<X64BlockId, utf8> {
        if self.failure.is_some() { return Fine(self.failure.unwrap()) }
        let target: X64FunctionId = self.function
        let block: X64BlockId = match builder.create_block(target) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let failed: X64ValueId = match builder.integer_constant(target, block, 1) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        match builder.store(target, block, self.context, 8, Mem64, failed) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        let mut exit: X64Terminator = ReturnVoid
        if self.transport.words == 1 { exit = ReturnValue {value: failed} }
        match builder.terminate(target, block, exit) {
            case Fine(_): self.failure = Some(block)
            case Fail(error): return Fail(error)
        }
        return Fine(block)
    }

    micro check_call(mut self, mut builder: X64ModuleBuilder) -> Result<X64BlockId, utf8> {
        let status: X64ValueId = match builder.load(self.function, self.current, self.context, 8, Mem64) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let failure: X64BlockId = match self.failure_block(builder) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let next: X64BlockId = match builder.create_block(self.function) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        match builder.terminate(self.function, self.current, BranchIfZero {condition: status, then_block: next, else_block: failure}) {
            case Fine(_): self.current = next
            case Fail(error): return Fail(error)
        }
        return Fine(next)
    }

    micro reserve(mut self, mut builder: X64ModuleBuilder, words: usize) -> Result<X64ValueId, utf8> {
        if words == 0 || words > 268435455 { return Fail("invalid scoped storage size") }
        let target: X64FunctionId = self.function
        let block: X64BlockId = self.current
        let failure: X64BlockId = match self.failure_block(builder) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let allocate: X64ImportId = match builder.declare_import(self.library, "napi_create_arraybuffer") {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let host: X64ValueId = match builder.load(target, block, self.context, 0, Mem64) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let bytes: X64ValueId = match builder.integer_constant(target, block, (words * 8) as i64) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let data: X64ValueId = match builder.stack_area(target, block, 1) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let handle: X64ValueId = match builder.stack_area(target, block, 1) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        match node_checked_call(builder, target, block, failure, allocate, [host, bytes, data, handle]) {
            case Fine(next): self.current = next
            case Fail(error): return Fail(error)
        }
        return builder.load(target, self.current, data, 0, Mem64)
    }
}

micro node_call_arguments(context: X64ValueId, environment: X64ValueId, arguments: [X64ValueId]) -> [X64ValueId] {
    let mut inputs: ArrayList<X64ValueId> = ArrayList::new(arguments.length() + 2)
    inputs.push(context)
    inputs.push(environment)
    let mut i: usize = 0
    while i < arguments.length() {
        inputs.push(arguments⁅i⁆)
        i = i + 1
    }
    return inputs.to_array()
}
