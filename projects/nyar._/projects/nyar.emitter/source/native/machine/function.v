namespace nyar.emitter.native.machine;

structure NativeSignature {
    parameters: [NativeScalar]
    returns: NativeScalar
}

structure NativeFunction {
    id: NativeFunctionId
    signature: NativeSignature
    blocks: [NativeBlock]
}

structure NativeModule {
    functions: [NativeFunction]
    imports: [NativeImportRequest]
    data_sections: [NativeDataSection]
    exports: [NativeExport]
    entry: NativeFunctionId
}
