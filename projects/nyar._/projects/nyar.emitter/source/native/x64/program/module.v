namespace nyar.emitter.native.x64.program;

using nyar.emitter.native.x64.program;
using std.types.{Option};

structure X64Signature {
    parameters: [X64Scalar]
    returns: Option<X64Scalar>
}

structure X64Function {
    id: X64FunctionId
    signature: X64Signature
    blocks: [X64Block]
}

structure X64Module {
    functions: [X64Function]
    imports: [X64ImportRequest]
    data_sections: [X64DataSection]
    exports: [X64Export]
    entry: X64FunctionId
}
