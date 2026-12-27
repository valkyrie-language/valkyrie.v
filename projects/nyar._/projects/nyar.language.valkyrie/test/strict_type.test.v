namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;

micro strict_fixture(source: utf8) -> ValkyrieCompileResult {
    let env: utf8 = r"""namespace std.primitive;
[primitive(integer.signed(8))] structure i8 {}
[primitive(integer.signed(32))] structure i32 {}
[primitive(integer.signed(64))] structure i64 {}
[primitive(integer.unsigned(8))] structure u8 {}
[primitive(integer.unsigned(64))] structure u64 {}
[primitive(logic.boolean())] structure bool {}
[primitive(core.unit_value())] structure `unit` {}
[primitive(core.null_value())] structure `null` {}
[primitive(core.dynamic_value())] structure `any` {}
"""
    return valkyrie_run_frontend([
        ValkyrieSourceUnit { package_name: "sample", path: "source/main.v", source: source },
        ValkyrieSourceUnit { package_name: "std", path: "source/primitive.v", source: env },
        ValkyrieSourceUnit { package_name: "std", path: "source/array.v", source: r"namespace std.collection; class Array<T> {}" }
    ])
}

micro default_fixture(declarations: utf8, body: utf8) -> ValkyrieCompileResult {
    return valkyrie_run_frontend([
        ValkyrieSourceUnit { package_name: "sample", path: "main.v", source: "namespace sample; using std.primitive; " ++ body },
        ValkyrieSourceUnit { package_name: "std", path: "core.v", source: "namespace std.primitive; " ++ declarations }
    ])
}

micro strict_type_probe() -> i64 {
    let good: ValkyrieCompileResult = strict_fixture(r"""namespace sample;
using std.primitive;
type Alias = i32;
imply i32 { infix `==`(self, rhs:i32): bool { return true } }
micro left(x:Alias)->bool { return 0 == x }
micro right(x:i32)->bool { return x == 0 }
micro explicit(x:i32)->bool { return x.`==`(0) }
""")
    if !good.success { return -1 }
    let mut selected: i64 = -1
    let mut calls: usize = 0
    let mut index: usize = 0
    while index < good.mir_modules⁅0⁆.functions.length() {
        let function: MirFunction = good.mir_modules⁅0⁆.functions⁅index⁆
        if function.name == "left" || function.name == "right" || function.name == "explicit" {
            let block: MirBlock = function.blocks⁅0⁆
            let mut step: usize = 0
            while step < block.instructions.length() {
                match block.instructions⁅step⁆.kind {
                    case InvokeDirect { declaration, arguments }:
                        if arguments.length() != 2 || (selected >= 0 && selected != declaration.index as i64) { return -2 }
                        selected = declaration.index as i64
                        calls = calls + 1
                    else: ()
                }
                step = step + 1
            }
        }
        index = index + 1
    }
    if calls != 3 { return -3 }
    if !strict_fixture(r"""namespace sample;
using std.primitive;
micro choose<T>(first:T, other:T)->T { return first }
micro narrow(x:i32)->i32 { return choose(0,x) }
micro fixed()->[u8] { return [0,255] }
micro empty()->[i32] { return [] }
micro via_value(f:micro(u8)->u8)->u8 { return f(255) }
micro optional(x:i64??)->i64? {return x}
micro maximum()->u64 { return 18446744073709551615 }
""").success { return -4 }
    let case5: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
micro f(x:i64)->u8 {return x}
""")
    if case5.success || case5.error.code != "valkyrie.typecheck.return_mismatch" { return -5 }
    let case6: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
micro f(x:i64)->i64? {return x}
""")
    if case6.success || case6.error.code != "valkyrie.typecheck.return_mismatch" { return -6 }
    let case7: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
micro f()->i64? {return null}
""")
    if case7.success || case7.error.code != "valkyrie.typecheck.return_mismatch" { return -7 }
    let case8: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
micro f(x:&i64)->i64 {return x}
""")
    if case8.success || case8.error.code != "valkyrie.typecheck.return_mismatch" { return -8 }
    let case9: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
micro f(x:i64)->&i64 {return x}
""")
    if case9.success || case9.error.code != "valkyrie.typecheck.return_mismatch" { return -9 }
    let case10: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
micro f(x:any)->◇i64 {return x as ◇i64}
""")
    if case10.success || case10.error.code != "valkyrie.typecheck.cast" { return -10 }
    let case11: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
micro f(x:i64)->u8 {let n:u8 = x; return n}
""")
    if case11.success || case11.error.code != "valkyrie.typecheck.initialization_mismatch" { return -11 }
    let case12: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
micro f(x:i64)->u8 {let mut n:u8 = 0; n = x; return n}
""")
    if case12.success || case12.error.code != "valkyrie.typecheck.assignment_mismatch" { return -12 }
    let case13: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
micro f()->u8 {return 256}
""")
    if case13.success || case13.error.code != "valkyrie.typecheck.integer_literal_range" { return -13 }
    let case14: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
micro f()->u64 {return 18446744073709551616}
""")
    if case14.success || case14.error.code != "valkyrie.typecheck.integer_literal_range" { return -14 }
    let case15: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
micro f()->i8 {return 128i8}
""")
    if case15.success || case15.error.code != "valkyrie.typecheck.integer_literal_range" { return -15 }
    let case16: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
micro f()->[u8] {return [0,1i64]}
""")
    if case16.success || case16.error.code != "valkyrie.typecheck.array_literal" { return -16 }
    let case17: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
class Box<T> {} micro f(x:Box<i64>)->Box<u8> {return x}
""")
    if case17.success || case17.error.code != "valkyrie.typecheck.return_mismatch" { return -17 }
    let case18: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
class Option<T> {} micro f(x:Option<i64>)->i64? {return x}
""")
    if case18.success || case18.error.code != "valkyrie.typecheck.return_mismatch" { return -18 }
    let case19: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
micro accept<T>(x:&T)->bool {return true} micro f(x:i64)->bool {return accept(x)}
""")
    if case19.success || case19.error.code != "valkyrie.typecheck.call_args" { return -19 }
    let case20: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
micro f(x:i32)->bool {return x == 0}
""")
    if case20.success || case20.error.code != "valkyrie.typecheck.unresolved_method" { return -20 }
    let case21: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
imply i32 { micro `==`(self,x:i32)->bool {return true} } micro f(x:i32)->bool {return x == 0}
""")
    if case21.success || case21.error.code != "valkyrie.typecheck.unresolved_method" { return -21 }
    let case22: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
imply i32 { infix `==`(self,x:i32):bool {return true} } micro f(x:i32)->bool {return x == 0i64}
""")
    if case22.success || case22.error.code != "valkyrie.typecheck.method_call_args" { return -22 }
    let case23: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
imply i32 { infix `==`(self,x:i32):bool {return true} } micro f(x:i32,y:i64)->bool {return x == y}
""")
    if case23.success || case23.error.code != "valkyrie.typecheck.method_call_args" { return -23 }
    let case24: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
imply i32 { infix `==`(self,x:i32):bool {return true} } micro f(x:i32)->bool {return 0i64 == x}
""")
    if case24.success || case24.error.code != "valkyrie.typecheck.unresolved_method" { return -24 }
    let case25: ValkyrieCompileResult = strict_fixture(r"""namespace sample; using std.primitive;
class Fake {} imply i32 { infix `==`(self,x:i32):bool {return true} } micro f(x:Fake)->bool {return x == x}
""")
    if case25.success || case25.error.code != "valkyrie.typecheck.unresolved_method" { return -25 }
    let fake: ValkyrieCompileResult = strict_fixture(r"""namespace sample;
structure i32 {}
imply std.primitive.i32 { infix `==`(self,x:std.primitive.i32):bool {return true} }
micro f(x:i32)->bool {return x == x}
""")
    if fake.success || fake.error.code != "valkyrie.typecheck.unresolved_method" { return -26 }
    let hidden: ValkyrieCompileResult = valkyrie_run_frontend([
        ValkyrieSourceUnit { package_name: "sample", path: "source/main.v", source: r"""namespace sample;
using lib;
micro f(x:Box)->Box {return x ++ x}
""" },
        ValkyrieSourceUnit { package_name: "lib", path: "source/lib.v", source: r"""namespace lib;
class Box {}
imply Box { private infix `++`(self,x:Box):Box {return x} }
""" }
    ])
    if hidden.success || hidden.error.code != "valkyrie.typecheck.unresolved_method" { return -27 }
    let partial: ValkyrieCompileResult = strict_fixture(r"namespace sample; using std.primitive; micro partial(x:bool)->i64{if x{return 1}}")
    if partial.success || partial.error.code != "valkyrie.typecheck.missing_return" { return -28 }
    let renamed: ValkyrieCompileResult = valkyrie_run_frontend([
        ValkyrieSourceUnit { package_name: "sample", path: "source/main.v", source: r"namespace sample; structure bool {} micro f()->Truth{return true}" },
        ValkyrieSourceUnit { package_name: "std", path: "source/base.v", source: r"namespace std.primitive; [primitive(logic.boolean())] structure Truth {}" }
    ])
    if !renamed.success { return -29 }
    if strict_fixture(r"namespace sample; structure bool {} micro f()->bool{return true}").success { return -30 }
    let ordinary: utf8 = r"[primitive(integer.unsigned(64))] structure Wide {} "
    let fallback: utf8 = r"[primitive(literal.fallback(integer.unsigned(24)))] structure Tail {} "
    let other: utf8 = r"[primitive(literal.fallback(integer.unsigned(64)))] structure Other {} "
    let pick: utf8 = r"micro pick()->Tail { let n = 255; return n }"
    if !default_fixture(ordinary ++ fallback, pick).success { return -31 }
    if default_fixture(ordinary, r"micro pick()->Wide { let n = 255; return n }").success { return -32 }
    if default_fixture(fallback ++ other, pick).success { return -33 }
    if !default_fixture(fallback ++ other, r"micro pick()->Tail { return 255 }").success { return -34 }
    if default_fixture(fallback, r"micro pick()->Tail { let n = 16777216; return n }").success { return -35 }
    let context: utf8 = r"namespace sample; using std.primitive; structure Table {} imply Table { micro take(xs:[i32])->i64{return 42} } "
    if !strict_fixture(context ++ r"micro run()->i64{return Table::take([])}").success { return -36 }
    if strict_fixture(context ++ r"micro run(x:i64)->i64{return Table::take([x])}").success { return -37 }
    if strict_fixture(context ++ r"micro run()->i64{let xs = []; return 42}").success { return -38 }
    let generic: utf8 = r"namespace sample; using std.primitive; micro keep<T>(x:T)->T{return x} "
    if !strict_fixture(generic ++ r"structure T {} micro run(x:u8)->i32{return keep(x) as i32}").success { return -39 }
    if strict_fixture(generic ++ r"type T = u8; structure Box {} micro run(x:Box)->i32{return keep(x) as i32}").success { return -40 }
    let nested: utf8 = r"namespace sample; using std.primitive; class Batch<T> {} imply Batch<T> { micro make(n:i32):Self{return Self {}} } structure Store { items:Batch<i64> } "
    if !strict_fixture(nested ++ r"micro run()->Store{return Store { items:Batch::make(0) }}").success { return -41 }
    if strict_fixture(nested ++ r"micro run(x:i64)->Store{return Store { items:Batch::make(x) }}").success { return -42 }
    if !strict_fixture(generic ++ r"micro run(x:(i32,i64))->i32{return keep(x).0}").success { return -43 }
    if strict_fixture(generic ++ r"micro run(x:(i32,i64))->i32{return keep(x).1}").success { return -44 }
    if strict_fixture(generic ++ r"micro run(x:(i32,i64))->i32{return keep(x).2}").success { return -45 }
    return 42
}

[test]
micro `literal constraints precede binding and typed values preserve their declaration identity`() {
    if strict_type_probe() != 42 { panic("strict typing probe failed") }
}
