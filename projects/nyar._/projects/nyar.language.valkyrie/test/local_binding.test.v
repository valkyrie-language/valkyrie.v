namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.mir;
using std.types.{Fine, Fail};

micro local_fixture(source: utf8) -> ValkyrieCompileResult {
    return valkyrie_run_frontend([ValkyrieSourceUnit { package_name: "sample", path: "source/main.v", source: source },
        ValkyrieSourceUnit { package_name: "std", path: "source/primitive.v", source: r"""namespace std.primitive;
[primitive(integer.signed(64))] structure i64 {}
[primitive(logic.boolean())] structure bool {}
[primitive(core.unit_value())] structure unit {}
""" },
        ValkyrieSourceUnit { package_name: "std", path: "source/text.v", source: r"namespace std.text; [primitive(text.utf8_value())] structure utf8 {}" }])
}

micro local_binding_probe() -> i64 {
    let shadow: ValkyrieCompileResult = local_fixture(r"""namespace sample;
micro shadow(x:i64,b:bool)->i64 { if b { let x:i64 = 13; let g = micro()->i64 {return x}; g() }; let g = micro()->i64 {return x}; return g() }
""")
    if !shadow.success { return -1 }
    let module: MirModule = shadow.mir_modules⁅0⁆
    let bindings: MirCallableIndex = mir_index_callables(shadow.mir_modules).unwrap()
    let mut captured_param: bool = false
    let mut captured_inner: bool = false
    let mut f: usize = 0
    while f < module.functions.length() {
        let function: MirFunction = module.functions⁅f⁆
        if function.name == "shadow" {
            let mut b: usize = 0
            while b < function.blocks.length() {
                let block: MirBlock = function.blocks⁅b⁆
                let mut step: usize = 0
                while step < block.instructions.length() {
                    match block.instructions⁅step⁆.kind {
                        case Closure { declaration, captures }:
                            if captures.length() != 1 || captures⁅0⁆.shared { return -2 }
                            if mir_closure_bound(bindings, module.type_table, function, declaration, [], block.instructions⁅step⁆.ty) { return -3 }
                            let source: LocalId = captures⁅0⁆.source
                            if source.owner.index != function.declaration.index { return -4 }
                            if source.index == function.params⁅0⁆.local.index { captured_param = true }
                            if source.index >= function.params.length() { captured_inner = true }
                        else: ()
                    }
                    step = step + 1
                }
                b = b + 1
            }
        }
        f = f + 1
    }
    if !captured_inner || !captured_param { return -5 }
    let shared: ValkyrieCompileResult = local_fixture(r"""namespace sample;
micro outer(x:i64)->i64 { let mut a:i64 = x; let read = micro()->i64 { return a }; let set = micro(y:i64)->i64 { a = y; return a }; set(4); return read() }
""")
    if !shared.success { return -6 }
    let mut source_slot: i64 = -1
    let mut envs: usize = 0
    let mut writes: usize = 0
    let mut reads: usize = 0
    let mut calls: usize = 0
    f = 0
    while f < shared.mir_modules⁅0⁆.functions.length() {
        let function: MirFunction = shared.mir_modules⁅0⁆.functions⁅f⁆
        if function.captures.length() > 0 {
            if function.captures.length() != 1 || !function.captures⁅0⁆.shared { return -7 }
            let source: LocalId = function.captures⁅0⁆.source
            if source_slot >= 0 && source_slot != source.index as i64 { return -8 }
            source_slot = source.index as i64
            envs = envs + 1
        }
        let mut step: usize = 0
        let block: MirBlock = function.blocks⁅0⁆
        while step < block.instructions.length() {
            match block.instructions⁅step⁆.kind {
                case LoadCapture { field }: reads = reads + 1
                case StoreCapture { field, value }: writes = writes + 1
                case InvokeValue { callee, arguments }: calls = calls + 1
                else: ()
            }
            step = step + 1
        }
        f = f + 1
    }
    if envs != 2 || writes != 1 || reads != 2 || calls != 2 { return -9 }
    let nested: ValkyrieCompileResult = local_fixture(r"""namespace sample;
micro nested(x:i64)->i64 { let f = micro()->i64 { let g = micro()->i64 { return x }; return g() }; return f() }
""")
    if !nested.success { return -10 }
    let mut forwarded: bool = false
    f = 0
    while f < nested.mir_modules⁅0⁆.functions.length() {
        let function: MirFunction = nested.mir_modules⁅0⁆.functions⁅f⁆
        if function.captures.length() == 1 {
            let mut step: usize = 0
            let block: MirBlock = function.blocks⁅0⁆
            while step < block.instructions.length() {
                match block.instructions⁅step⁆.kind {
                    case Closure { declaration, captures }:
                        if captures.length() != 1 || captures⁅0⁆.source.index != function.captures⁅0⁆.local.index { return -11 }
                        forwarded = true
                    else: ()
                }
                step = step + 1
            }
        }
        f = f + 1
    }
    if !forwarded { return -12 }
    let rejected: ValkyrieCompileResult = local_fixture(r"""namespace sample;
micro target(a:i64)->i64{return a}
micro invalid(target:i64, x:i64)->i64{return target(x)}
""")
    if rejected.success || rejected.error.code != "valkyrie.typecheck.call_target_invalid" { return -13 }
    let values: ValkyrieCompileResult = local_fixture(r"""namespace sample;
micro target(a:bool)->bool{return a}
micro invoke(target:micro(i64)->i64, x:i64)->i64{return target(x)}
structure Box { f: micro(i64)->i64 }
micro apply(x:i64)->i64 { let b = Box { f: micro(y:i64)->i64 { return x } }; return b.f(x) }
unite U { [constructor] Pair { left: i64, right: i64 } }
micro read(x:U)->i64 { return match x { case Pair { left, right }: right } }
micro passthrough(v:i64)->i64 { return v }
micro use_named(x:i64)->i64 { let f = passthrough; return f(passthrough(x)) }
""")
    if !values.success { return -14 }
    match mir_index_callables([values.mir_modules⁅0⁆, values.mir_modules⁅0⁆]) {
        case Fine(_): return -15
        case Fail(error): if error.code != "valkyrie.mir.duplicate_callable" { return -15 }
    }
    let alternatives: ValkyrieCompileResult = local_fixture(r"""namespace sample;
unite Pair { [constructor] A { x: i64 } [constructor] B { y: i64 } }
micro read(p: Pair)->i64 { return match p { case A(x) | B(x): x } }
""")
    if !alternatives.success { return -16 }
    let patterns: [HirMatchPattern] = alternatives.hir_modules⁅0⁆.match_patterns
    if patterns.length() != 2 || patterns⁅0⁆.bindings.length() != 1 || patterns⁅1⁆.bindings.length() != 1
        || patterns⁅0⁆.bindings⁅0⁆.local.index != patterns⁅1⁆.bindings⁅0⁆.local.index { return -17 }
    let mismatched: ValkyrieCompileResult = local_fixture(r"""namespace sample;
unite Pair { [constructor] A { x: i64 } [constructor] B { y: i64 } }
micro read(p: Pair,x:i64)->i64 { return match p { case A(x) | B(y): x } }
""")
    if mismatched.success || mismatched.error.code != "valkyrie.typecheck.inconsistent_pattern_bindings" { return -18 }
    let different: ValkyrieCompileResult = local_fixture(r"""namespace sample;
unite Pair { [constructor] A { x: i64 } [constructor] B { y: bool } }
micro read(p: Pair)->i64 { return match p { case A(x) | B(x): 3 } }
""")
    if different.success || different.error.code != "valkyrie.typecheck.inconsistent_pattern_bindings" { return -19 }
    let empty_text: ValkyrieCompileResult = local_fixture(r"""namespace sample;
micro choose(a: utf8) -> i64 { match a { case "": return 2 else: return 3 } }
""")
    if !empty_text.success { return -20 }
    let first: MirBlock = empty_text.mir_modules⁅0⁆.functions⁅0⁆.blocks⁅0⁆
    match first.terminator {
        case LiteralBranch { value: subject, literal, then_target, else_target }:
            match literal {
                case PatternText { value }: if value.length() != 0 { return -21 }
                else: return -21
            }
        else: return -21
    }
    let quoted_digit: ValkyrieCompileResult = local_fixture(r"""namespace sample;
micro choose(a: i64) -> i64 { match a { case "1": return 2 else: return 3 } }
""")
    if quoted_digit.success || quoted_digit.error.code != "valkyrie.typecheck.pattern_literal" { return -22 }
    let outside: ValkyrieCompileResult = local_fixture(r"""namespace sample;
let c:i64 = if true { let x:i64 = 9; x } else { 0 }
micro f()->i64 {return 1}
""")
    if outside.success || outside.error.code != "valkyrie.typecheck.local_owner_missing" { return -23 }
    return 42
}

[test]
micro `lexical shadowing, shared captures and indirect calls retain their binding identities`() {
    if local_binding_probe() != 42 { panic("local binding mismatch") }
}
