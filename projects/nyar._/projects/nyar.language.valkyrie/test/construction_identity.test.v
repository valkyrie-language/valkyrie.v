namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;

micro construction_identity_probe() -> i64 {
    let result: ValkyrieCompileResult = valkyrie_run_frontend([ValkyrieSourceUnit {
        package_name: "sample", path: "main.v", source: r"""namespace sample;
structure Left {}
structure Right {}
unite Pair<T> { Empty, Both { first:T, second:Right } }
micro make(a:Left,b:Right)->Pair<Left>{return Both{second:b,first:a}}
""" }])
    if !result.success { return -1 }
    let module: MirModule = result.mir_modules⁅0⁆
    let mut function: MirFunction = module.functions⁅0⁆
    let slots: MirGlobalTypeSlots = mir_collect_global_type_slots(result.mir_modules, module.types.length()).unwrap()
    let table: TypeTable = module.type_table
    let mut block: MirBlock = function.blocks⁅0⁆
    let mut i: usize = 0
    while i < block.instructions.length() {
        let mut instruction: MirInstruction = block.instructions⁅i⁆
        match instruction.kind {
            case VariantConstruct { variant, field_ids, field_values }:
                if field_ids.length() != 2 || field_ids⁅0⁆.field != 1 || field_ids⁅1⁆.field != 0 { return -2 }
                let original: TypeId = instruction.ty
                instruction.ty = function.params⁅0⁆.ty
                block.instructions⁅i⁆ = instruction
                function.blocks⁅0⁆ = block
                if mir_verify_references(function, table, slots.types, slots.type_present).code != "valkyrie.mir.variant_owner_invalid" { return -3 }
                instruction.ty = original
                instruction.kind = VariantConstruct { variant: variant, field_ids: field_ids, field_values: [field_values⁅1⁆, field_values⁅0⁆] }
                block.instructions⁅i⁆ = instruction
                function.blocks⁅0⁆ = block
                if mir_verify_references(function, table, slots.types, slots.type_present).code != "valkyrie.mir.field_type_mismatch" { return -7 }
                instruction.kind = VariantConstruct { variant: variant, field_ids: [field_ids⁅0⁆, field_ids⁅0⁆], field_values: field_values }
                block.instructions⁅i⁆ = instruction
                function.blocks⁅0⁆ = block
                if mir_verify_references(function, table, slots.types, slots.type_present).code != "valkyrie.mir.variant_field_owner_invalid" { return -4 }
                instruction.kind = EnumVariant { variant: variant }
                block.instructions⁅i⁆ = instruction
                function.blocks⁅0⁆ = block
                if mir_verify_references(function, table, slots.types, slots.type_present).code != "valkyrie.mir.variant_field_owner_invalid" { return -5 }
                return 42
            else: ()
        }
        i = i + 1
    }
    return -6
}

[test]
micro `record variants preserve source order and MIR rejects forged construction identities`() {
    if construction_identity_probe() != 42 { panic("construction identity mismatch") }
}
