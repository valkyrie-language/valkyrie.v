namespace std.data.text.valkyrie.test;

using std.data.text.valkyrie;

[test]
micro trait_members_belong_to_their_declaration_blocks() -> unit {
    let source: utf8 = r'''trait Protocol { micro select(self): i64 }
structure Source { value: i64 }
imply Source { micro select(self): i64 { return 1 } }
imply Source: Protocol { micro select(self): i64 { return 2 } micro other(self): i64 { return 3 } }
'''
    match test_parse_valkyrie_source(source) {
        case Fine(module):
            if module.traits.length() != 1 || module.trait_impls.length() != 1 || module.functions.length() != 4 {
                std::types::panic("unexpected declaration count")
            }
            let declaration: ValkyrieTrait = module.traits⁅0⁆
            let implementation: ValkyrieTraitImpl = module.trait_impls⁅0⁆
            if declaration.members.length() != 1 || implementation.members.length() != 2 {
                std::types::panic("incorrect member count")
            }
            if declaration.members⁅0⁆.index != 0 || implementation.members⁅0⁆.index != 2 || implementation.members⁅1⁆.index != 3 {
                std::types::panic("member identity must distinguish the inherent and protocol blocks")
            }
        case Fail(error): std::types::panic(error.code)
    }
}
