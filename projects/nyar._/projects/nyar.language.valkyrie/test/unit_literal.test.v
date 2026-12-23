namespace nyar.language.valkyrie.test;

using std.data.text.valkyrie;
using nyar.language.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.mir;

# Unit 与 Null 的形态回归：`()`、`null`、空参数调用与分支合流必须保持独立。
# UnitLiteral 在 HIR 与 MIR 中分别保持 UnitLiteral / ConstUnit，不得降成 null。

micro unit_probe_frontend(source: utf8) -> ValkyrieCompileResult {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "unit_probe",
        path: "unit_probe.v",
        source: source
    }
    return valkyrie_run_frontend([unit])
}

micro hir_has_unit_literal(result: ValkyrieCompileResult) -> bool {
    let module: HirModule = result.hir_modules⁅0⁆
    let mut index: usize = 0
    while index < module.expressions.length() {
        match module.expressions⁅index⁆.kind {
            case UnitLiteral:
                return true
            else:
                ()
        }
        index = index + 1
    }
    return false
}

micro hir_has_null_literal(result: ValkyrieCompileResult) -> bool {
    let module: HirModule = result.hir_modules⁅0⁆
    let mut index: usize = 0
    while index < module.expressions.length() {
        match module.expressions⁅index⁆.kind {
            case NullLiteral:
                return true
            else:
                ()
        }
        index = index + 1
    }
    return false
}

micro mir_has_instruction(result: ValkyrieCompileResult, want_unit: bool) -> bool {
    let module: MirModule = result.mir_modules⁅0⁆
    let mut function_index: usize = 0
    while function_index < module.functions.length() {
        let function: MirFunction = module.functions⁅function_index⁆
        let mut block_index: usize = 0
        while block_index < function.blocks.length() {
            let block: MirBlock = function.blocks⁅block_index⁆
            let mut instruction_index: usize = 0
            while instruction_index < block.instructions.length() {
                match block.instructions⁅instruction_index⁆.kind {
                    case ConstUnit:
                        if want_unit {
                            return true
                        }
                    case ConstNull:
                        if !want_unit {
                            return true
                        }
                    else:
                        ()
                }
                instruction_index = instruction_index + 1
            }
            block_index = block_index + 1
        }
        function_index = function_index + 1
    }
    return false
}

[test]
micro `unit literal stays distinct from null through hir and mir`() {
    let unit_result: ValkyrieCompileResult = unit_probe_frontend("micro f() -> unit \{ return () \}\n")
    if !unit_result.success {
        panic("unit literal source must compile")
    }
    if !hir_has_unit_literal(unit_result) {
        panic("HIR must keep UnitLiteral")
    }
    if hir_has_null_literal(unit_result) {
        panic("HIR must not lower unit to null")
    }
    if !mir_has_instruction(unit_result, true) {
        panic("MIR must keep ConstUnit")
    }
    if mir_has_instruction(unit_result, false) {
        panic("MIR must not emit ConstNull for unit")
    }

    let null_result: ValkyrieCompileResult = unit_probe_frontend("micro f() -> unit \{ let x = null \}\n")
    if !null_result.success {
        panic("null literal source must compile")
    }
    if !hir_has_null_literal(null_result) {
        panic("HIR must keep NullLiteral")
    }
    if hir_has_unit_literal(null_result) {
        panic("HIR must not turn null into unit")
    }
    if !mir_has_instruction(null_result, false) {
        panic("MIR must keep ConstNull")
    }
}

[test]
micro `empty argument call and branch merge keep unit`() {
    let call_result: ValkyrieCompileResult = unit_probe_frontend(
        "micro g() -> unit \{ return () \}\nmicro f() -> unit \{ return g() \}\n")
    if !call_result.success {
        panic("empty argument call must compile")
    }
    if !hir_has_unit_literal(call_result) || !mir_has_instruction(call_result, true) {
        panic("empty argument call must keep unit forms")
    }

    let branch_result: ValkyrieCompileResult = unit_probe_frontend(
        "micro f(flag: bool) -> unit \{ if flag \{ () \} else \{ () \} \}\n")
    if !branch_result.success {
        panic("unit branch merge must compile")
    }
    if !hir_has_unit_literal(branch_result) || !mir_has_instruction(branch_result, true) {
        panic("branch merge must keep unit forms")
    }
}
