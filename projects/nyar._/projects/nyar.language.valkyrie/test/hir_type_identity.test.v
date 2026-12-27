namespace nyar.language.valkyrie.test;

using std.text.{utf8};
using nyar.language.valkyrie;
using nyar.language.valkyrie.hir;

micro type_identity_probe(source: utf8) -> ValkyrieCompileResult {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "type_identity_probe",
        path: "type_identity_probe.v",
        source: source
    }
    return valkyrie_run_frontend([unit])
}

[test]
micro `hir nominal instances keep generic arguments distinct`() {
    let result: ValkyrieCompileResult = type_identity_probe("namespace probe;\nstructure Box<T> \{ value: T \}\nmicro f(a: Box<i32>, b: Box<utf8>) -> unit \{ return () \}\n")
    if !result.success {
        panic("generic Box probe source must compile")
    }
    let module: HirModule = result.hir_modules⁅0⁆
    let function: HirFunction = module.functions⁅0⁆
    if function.params.length() != 2 {
        panic("generic Box probe must have two parameters")
    }
    if function.params⁅0⁆.ty.value == function.params⁅1⁆.ty.value {
        panic("Box<i32> and Box<utf8> must have different HIR TypeId")
    }
}

[test]
micro `hir tuple labels keep named and unnamed types distinct`() {
    let result: ValkyrieCompileResult = type_identity_probe("namespace probe;\nmicro g(a: (x: i32, y: i32), b: (i32, i32)) -> unit \{ return () \}\n")
    if !result.success {
        panic("named tuple probe source must compile")
    }
    let module: HirModule = result.hir_modules⁅0⁆
    let function: HirFunction = module.functions⁅0⁆
    if function.params.length() != 2 {
        panic("named tuple probe must have two parameters")
    }
    if function.params⁅0⁆.ty.value == function.params⁅1⁆.ty.value {
        panic("named tuple and unnamed tuple must have different HIR TypeId")
    }
}