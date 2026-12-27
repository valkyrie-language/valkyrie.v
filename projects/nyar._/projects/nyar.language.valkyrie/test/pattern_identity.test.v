namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;

micro pattern_result(body: utf8) -> ValkyrieCompileResult {
    let library: utf8 = r"""namespace lib;
[primitive(integer.signed(3))] structure Word {}
unite Slot<T> {Empty, Full {value:T}}
enums Color {Red,Blue}
unite Pair<T> { A {first:T}, B {second:Word}
}
structure Box {pair:Pair<Word>,entry: Slot<Word>,word:Word,color:Color}"""
    let caller: utf8 = r"""namespace app;
using lib.{Box};
[primitive(integer.signed(64))] structure Word {}
unite Slot<T> {Empty, Impostor {value:T}}
enums Color {Red}
unite Pair<T>{ A {first:T}, B {second:Word}
}
"""
    return valkyrie_run_frontend_with_graph([
        ValkyrieSourceUnit { package_name: "lib", path: "lib.v", source: library },
        ValkyrieSourceUnit { package_name: "app", path: "app.v", source: caller ++ body },
        ValkyrieSourceUnit { package_name: "std", path: "foundation.v", source: r"namespace std.primitive; [primitive(logic.boolean())] structure bool {}" }
    ], ["lib", "app", "std"], [ValkyriePackageEdge { from_id: "app", local_name: "lib", to_id: "lib" },
        ValkyriePackageEdge { from_id: "app", local_name: "std", to_id: "std" },
        ValkyriePackageEdge { from_id: "lib", local_name: "std", to_id: "std" }], false)
}

micro pattern_case(body: utf8) -> utf8 {
    let result: ValkyrieCompileResult = pattern_result(body)
    if !result.success { return result.error.code }
    return "ok"
}

micro pattern_projection_probe() -> i64 {
    let result: ValkyrieCompileResult = pattern_result(r"micro run(b:Box,decoy:Word)->lib.Word{return match b.entry {case Full(x):x case Empty:b.word}}")
    if !result.success { return -1 }
    let library: HirModule = result.hir_modules⁅0⁆
    let caller: HirModule = result.hir_modules⁅1⁆
    let binding: HirPatternBinding = caller.match_patterns⁅0⁆.bindings⁅0⁆
    if binding.field.declaration.value != library.unites⁅0⁆.declaration.value
        || caller.types.records⁅binding.ty.value as usize⁆.declaration.value != library.structures⁅0⁆.declaration.value { return -20 }
    let wrong: TypeDeclId = caller.unites⁅0⁆.declaration
    let module: MirModule = result.mir_modules⁅1⁆
    let mut count: usize = 0
    let mut m: usize = 0
    while m < result.mir_modules.length() {
        count = count + result.mir_modules⁅m⁆.types.length()
        m = m + 1
    }
    let slots: MirGlobalTypeSlots = mir_collect_global_type_slots(result.mir_modules, count).unwrap()
    let index: MirCallableIndex = mir_index_callables(result.mir_modules).unwrap()
    let mut function: MirFunction = module.functions⁅0⁆
    let mut tested: bool = false
    let mut projected: bool = false
    let mut b: usize = 0
    while b < function.blocks.length() {
        let mut block: MirBlock = function.blocks⁅b⁆
        let mut i: usize = 0
        while i < block.instructions.length() {
            let original: MirInstruction = block.instructions⁅i⁆
            let mut forged: MirInstruction = original
            match original.kind {
                case VariantTest { value, variant }:
                    forged.kind = VariantTest { value: value, variant: TypeVariantId { declaration: wrong, index: variant.index } }
                    block.instructions⁅i⁆ = forged
                    function.blocks⁅b⁆ = block
                    if mir_verify_function(function, module.type_table, index).code != "valkyrie.mir.variant_owner_invalid" { return -21 }
                    tested = true
                case VariantField { value, field }:
                    forged.kind = VariantField { value: value, field: VariantFieldId { declaration: wrong, variant: field.variant, field: field.field } }
                    block.instructions⁅i⁆ = forged
                    function.blocks⁅b⁆ = block
                    if mir_verify_function(function, module.type_table, index).code != "valkyrie.mir.variant_field_owner_invalid" { return -22 }
                    forged.kind = original.kind
                    forged.ty = function.params⁅1⁆.ty
                    block.instructions⁅i⁆ = forged
                    function.blocks⁅b⁆ = block
                    if mir_verify_references(function, module.type_table, slots.types, slots.type_present).code != "valkyrie.mir.field_type_mismatch" { return -23 }
                    projected = true
                else: ()
            }
            block.instructions⁅i⁆ = original
            function.blocks⁅b⁆ = block
            i = i + 1
        }
        b = b + 1
    }
    if !tested || !projected || mir_verify_linked(function, module.type_table, index, slots).code != "" { return -24 }
    return 42
}

micro pattern_active_variant_probe() -> i64 {
    let result: ValkyrieCompileResult = pattern_result(r"micro run(b:Box)->lib.Word{return match b.pair {case A(x):x case B(x):x}}")
    if !result.success { return -1 }
    let module: MirModule = result.mir_modules⁅1⁆
    let index: MirCallableIndex = mir_index_callables(result.mir_modules).unwrap()
    let mut function: MirFunction = module.functions⁅0⁆
    if mir_verify_function(function, module.type_table, index).code != "" { return -2 }
    let mut b: usize = 0
    while b < function.blocks.length() {
        let mut block: MirBlock = function.blocks⁅b⁆
        let mut i: usize = 0
        while i < block.instructions.length() {
            let original: MirInstruction = block.instructions⁅i⁆
            let mut instruction: MirInstruction = original
            match instruction.kind {
                case VariantField { value, field }:
                    if field.variant == 0 {
                        # Both alternatives have field zero of the same closed type.
                        instruction.kind = VariantField { value: value, field: VariantFieldId {
                            declaration: field.declaration, variant: 1, field: field.field } }
                        block.instructions⁅i⁆ = instruction
                        function.blocks⁅b⁆ = block
                        if mir_verify_function(function, module.type_table, index).code != "valkyrie.mir.unproven_variant_projection" { return -3 }
                        block.instructions⁅i⁆ = original
                        function.blocks⁅b⁆ = block
                        let mut p: usize = 0
                        while p < function.blocks.length() {
                            let mut predecessor: MirBlock = function.blocks⁅p⁆
                            match predecessor.terminator {
                                case CondBranch { condition, then_target, else_target }:
                                    if then_target.index == block.id.index {
                                        predecessor.terminator = CondBranch { condition: condition, then_target: then_target, else_target: then_target }
                                        function.blocks⁅p⁆ = predecessor
                                        if mir_verify_function(function, module.type_table, index).code != "valkyrie.mir.unproven_variant_projection" { return -5 }
                                        return 42
                                    }
                                else: ()
                            }
                            p = p + 1
                        }
                        return -6
                    }
                else: ()
            }
            i = i + 1
        }
        b = b + 1
    }
    return -4
}

[test]
micro `payload extraction requires evidence for the same alternative`() {
    if pattern_active_variant_probe() != 42 { panic("active variant evidence was lost") }
}

micro pattern_identity_probe() -> i64 {
    let projection: i64 = pattern_projection_probe()
    if projection != 42 { return projection }
    if pattern_case(r"micro run(b:Box)->Word{return match b.entry {case Full(x):x case Empty:b.word}}") != "valkyrie.typecheck.return_mismatch" { return -2 }
    if pattern_case(r"micro run(b:Box)->lib.Word{return match b.entry {case Full(x):x}}") != "valkyrie.typecheck.match_non_exhaustive" { return -3 }
    if pattern_case(r"micro run(b:Box)->lib.Word{return match b.entry {case Impostor(x):x else:b.word}}") != "valkyrie.typecheck.pattern_unknown_variant" { return -4 }
    if pattern_case(r"micro run(b:Box)->lib.Word{return match b.color {case Red:b.word case Blue:b.word}}") != "ok" { return -5 }
    if pattern_case(r"micro run(b:Box)->lib.Word{return match b.color {case Red:b.word}}") != "valkyrie.typecheck.match_non_exhaustive" { return -6 }
    if pattern_case(r"micro run(b:Box)->lib.Word{return match b.entry {case Full(x):3 case Empty:3}}") != "ok" { return -7 }
    if pattern_case(r"micro run(b:Box)->lib.Word{return match b.entry {case Full(x):4 case Empty:3}}") != "valkyrie.typecheck.integer_literal_range" { return -8 }
    if pattern_case(r"micro run(b:Box)->lib.Word{return match b.pair {case A(x) | B(x):x}}") != "ok" { return -9 }
    if pattern_case(r"micro run(b:Box)->lib.Word{return match b.entry {case Full {value}:value case Empty:b.word}}") != "ok" { return -10 }
    if pattern_case(r"micro run(b:Box)->lib.Word{match b.color {case Red:return b.word case Blue:return b.word}}") != "ok" { return -11 }
    if pattern_case(r"micro run(b:Box)->lib.Word{return match b.color {case Red:b.word case Red:b.word}}") != "valkyrie.typecheck.match_non_exhaustive" { return -12 }
    if pattern_case(r"micro run(b:Box)->lib.Word{return match b.entry {case Full(x):x case Empty:3}}") != "ok" { return -13 }
    if pattern_case(r"micro run(b:Box)->lib.Word{return match b.entry {case Full(x):3 case Empty:4}}") != "valkyrie.typecheck.integer_literal_range" { return -14 }
    if pattern_case(r"micro run(b:Box)->lib.Word{return match b.color {case Red if true:b.word case Blue:b.word}}") != "valkyrie.typecheck.match_non_exhaustive" { return -15 }
    let members: utf8 = r"trait Key { type Item; micro keep(self, x: Item) -> Item {return x} } imply lib.Slot<T>:Key {type Item=T;} "
    let ops: utf8 = r"trait Key { type Item; infix `++`(self, x: Item) -> Item {return x} } imply lib.Slot<T>:Key {type Item=T;} "
    if pattern_case(members ++ r"micro run(b:Box)->lib.Word{return b.entry.keep(b.word)}") != "ok" { return -31 }
    if pattern_case(members ++ r"micro run(b:Box)->lib.Word{return b.entry.keep(3)}") != "ok" { return -32 }
    if pattern_case(members ++ r"micro run(b:Box)->lib.Word{return b.entry.keep(4)}") != "valkyrie.typecheck.integer_literal_range" { return -33 }
    if pattern_case(members ++ r"micro run(b:Box,x:Word)->Word{return b.entry.keep(x)}") != "valkyrie.typecheck.method_call_args" { return -34 }
    if pattern_case(members ++ r"micro pick<I,T>(a:I,x:T)->T where I:Key<Item=T>{return x} micro run(b:Box)->lib.Word{return pick(b.entry,b.word)}") != "ok" { return -35 }
    if pattern_case(members ++ r"micro pick<I,T>(a:I,x:T)->T where I:Key<Item=T>{return x} micro run(b:Box,x:Word)->Word{return pick(b.entry,x)}") != "valkyrie.typecheck.unsatisfied_constraint" { return -36 }
    if pattern_case(ops ++ r"micro run(b:Box)->lib.Word{return b.entry ++ b.word}") != "ok" { return -37 }
    if pattern_case(ops ++ r"micro run(b:Box)->lib.Word{return b.entry.`++`(b.word)}") != "ok" { return -38 }
    if pattern_case(ops ++ r"micro run(b:Box,x:Word)->Word{return b.entry ++ x}") != "valkyrie.typecheck.method_call_args" { return -39 }
    if pattern_case(ops ++ r"micro run(b:Box)->lib.Word{return b.entry ++ match b.color {case Red:3 case Blue:4}}") != "valkyrie.typecheck.integer_literal_range" { return -40 }
    if pattern_case(ops ++ r"micro run(b:Box)->lib.Word{return b.entry ++ if true {3} else {4}}") != "valkyrie.typecheck.integer_literal_range" { return -41 }
    if pattern_case(r"type Port = lib.Slot<lib.Word>; imply Port { infix `++`(self,x:lib.Word):lib.Word{return x} } micro run(b:Box)->lib.Word{return b.entry ++ b.word}") != "ok" { return -42 }
    if pattern_case(r"type Port = lib.Slot<lib.Word>; trait Key{type Item; infix `++`(self,x:Item):Item{return x}} imply Port:Key {type Item=lib.Word;} micro run(b:Box)->lib.Word{return b.entry ++ b.word}") != "ok" { return -43 }
    if pattern_case(r"type Port = lib.Slot<lib.Word>; imply Port { micro get(x:lib.Word):lib.Word{return x} } micro run(b:Box)->lib.Word{return Port::get(b.word)}") != "ok" { return -44 }
    if pattern_case(r"type Port = lib.Slot<lib.Word>; imply Port { infix `++`(self,x:lib.Word):lib.Word{return x} } micro run(b:Box, s:lib.Slot<Word>)->lib.Word{return s ++ b.word}") != "valkyrie.typecheck.unresolved_method" { return -45 }
    if pattern_case(r"type Port = lib.Slot<lib.Word>; trait Key{type Item; infix `++`(self,x:Item):Item{return x}} imply Port:Key {type Item=lib.Word;} micro run(b:Box, s:lib.Slot<Word>)->lib.Word{return s ++ b.word}") != "valkyrie.typecheck.unresolved_method" { return -46 }
    if pattern_case(r"type Other = lib.Slot<Word>; type Port = lib.Slot<lib.Word>; imply Port { micro get(x:lib.Word):lib.Word{return x} } micro run(b:Box)->lib.Word{return Other::get(b.word)}") != "valkyrie.typecheck.associated_call_args" { return -47 }
    return 42
}

[test]
micro `match resolves variants and payloads from the closed subject across packages`() {
    if pattern_identity_probe() != 42 { panic("pattern identity mismatch") }
}
