namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;

micro literal_receiver_fixture(source: utf8) -> ValkyrieCompileResult {
    return valkyrie_run_frontend([ValkyrieSourceUnit { package_name: "sample", path: "input.v", source: source }])
}

# No prelude: only an actual constraint may supply the receiver identity.
# The body returns its input. Its invocation must never become a negated constant.
micro literal_receiver_probe() -> i64 {
    let declarations: utf8 = r"namespace sample; [primitive(integer.signed(8))] structure Tiny {} [primitive(integer.signed(16))] structure Wide {} "
    let small: utf8 = r"imply Tiny {prefix `-`(self):Self{return self}} "
    let large: utf8 = r"imply Wide {prefix `-`(self):Self{return self}} "
    let run: utf8 = r"micro read()->Tiny{return -128}"
    let missing: utf8 = "valkyrie.typecheck.unresolved_method"
    let range: utf8 = "valkyrie.typecheck.integer_literal_range"
    if literal_receiver_fixture(declarations ++ run).error.code != missing { return -1 }
    if literal_receiver_fixture(declarations ++ r"imply Tiny {micro `-`(self):Self{return self}} " ++ run).error.code != missing { return -2 }
    if literal_receiver_fixture(declarations ++ large ++ run).error.code != missing { return -3 }
    let hidden: ValkyrieCompileResult = valkyrie_run_frontend([
        ValkyrieSourceUnit { package_name: "sample", path: "input.v", source: r"namespace sample; using std.primitive; " ++ run },
        ValkyrieSourceUnit { package_name: "std", path: "base.v", source: r"namespace std.primitive; [primitive(integer.signed(8))] structure Tiny {} imply Tiny { private prefix `-`(self):Self{return self} }" }
    ])
    if hidden.error.code != missing { return -4 }
    let ambiguous: utf8 = small ++ r"trait Copy {prefix `-`(self):Self{return self}} imply Tiny:Copy{} "
    if literal_receiver_fixture(declarations ++ ambiguous ++ run).error.code != "valkyrie.typecheck.ambiguous_method" { return -5 }
    if literal_receiver_fixture(declarations ++ small ++ large ++ run).error.code != range { return -6 }
    if literal_receiver_fixture(declarations ++ large ++ small ++ run).error.code != range { return -7 }
    if literal_receiver_fixture(declarations ++ small ++ r"micro f()->Tiny{return -129}").error.code != range { return -8 }
    if !literal_receiver_fixture(declarations ++ small ++ large ++ r"micro f()->Wide{return -128}").success { return -9 }
    let direct: ValkyrieCompileResult = literal_receiver_fixture(declarations ++ small ++ r"micro f()->Tiny{return -127}")
    if !direct.success { return -10 }
    let mut calls: usize = 0
    let mut constants: usize = 0
    let functions: [MirFunction] = direct.mir_modules⁅0⁆.functions
    let mut i: usize = 0
    while i < functions.length() {
        let mut j: usize = 0
        while j < functions⁅i⁆.blocks.length() {
            let instructions: [MirInstruction] = functions⁅i⁆.blocks⁅j⁆.instructions
            let mut k: usize = 0
            while k < instructions.length() {
                match instructions⁅k⁆.kind {
                    case ConstInt { value }:
                        if value.negative || value.magnitude.bit_length != 7 || value.magnitude.limbs⁅0⁆ != 127 { return -11 }
                        constants = constants + 1
                    case InvokeDirect { declaration, arguments }:
                        if arguments.length() != 1 || declaration.index == functions⁅i⁆.declaration.index { return -12 }
                        calls = calls + 1
                    else: ()
                }
                k = k + 1
            }
            j = j + 1
        }
        i = i + 1
    }
    if calls != 1 || constants != 1 { return -13 }
    let binary: utf8 = declarations ++ r"imply Tiny {infix `++`(self,x:Tiny):Self{return x}} imply Wide {infix `++`(self,x:Wide):Self{return x}} "
    if literal_receiver_fixture(binary ++ r"micro f()->Tiny{return 128 ++ 1}").error.code != range { return -14 }
    if literal_receiver_fixture(binary ++ r"micro f()->Tiny{let x = 128 ++ 1; return x}").success { return -15 }
    if literal_receiver_fixture(binary ++ r"micro f(n:Tiny)->Tiny{let x = 128 ++ n; return x}").error.code != range { return -16 }
    let same: utf8 = r"imply Tiny {infix `++`(self,x:Tiny):Tiny{return self}} "
    let other: utf8 = r"imply Wide {infix `++`(self,x:Wide):Tiny{return 1}} "
    let mixed: utf8 = r"micro f(n:Wide)->Tiny{return 128 ++ n}"
    if !literal_receiver_fixture(declarations ++ same ++ other ++ mixed).success { return -19 }
    if !literal_receiver_fixture(declarations ++ other ++ same ++ mixed).success { return -20 }
    let collision: utf8 = r"imply Tiny {infix `++`(self,x:Wide):Tiny{return self}} "
    if literal_receiver_fixture(declarations ++ collision ++ other ++ mixed).error.code != "valkyrie.typecheck.ambiguous_method" { return -21 }
    if literal_receiver_fixture(declarations ++ other ++ collision ++ mixed).error.code != "valkyrie.typecheck.ambiguous_method" { return -22 }
    let fp: utf8 = r"namespace sample; [primitive(floating.binary16())] structure Small {} "
    let overflow: utf8 = r"micro f()->Small{return -65520.0}"
    if literal_receiver_fixture(fp ++ overflow).error.code != missing { return -17 }
    if literal_receiver_fixture(fp ++ r"imply Small {prefix `-`(self):Self{return self}} " ++ overflow).error.code != "valkyrie.typecheck.float_literal_range" { return -18 }
    return 42
}

[test]
micro `numeric receivers bind before conversion`() {
    if literal_receiver_probe() != 42 { panic("numeric receiver binding order changed") }
}
