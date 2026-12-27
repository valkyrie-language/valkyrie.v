namespace nyar.language.valkyrie.test;

using nyar;
using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;
using std.types.{Option, Some, None, Fine, Fail};

micro evaluation_input(revision: u64, body: utf8) -> SessionInput {
    return SessionInput {
        link_sources: [],
        revision: revision, demand: LibraryExports, packages: ["app", "std"],
        edges: [SessionEdge { from_package: "app", local_name: "std", to_package: "std" }],
        sources: [SessionSource { file: SessionFileId { package_id: "app", path: "app.v" }, version: revision, text: body },
            SessionSource { file: SessionFileId { package_id: "std", path: "truth.v" }, version: 1,
                text: r"namespace std.primitive; [primitive(logic.boolean())] structure bool {}" }],
        options: [SessionOption { name: "package_name.app", value: "app" }, SessionOption { name: "package_name.std", value: "std" }]
    }
}

# Inspect only the value returned from the exported entry. Intermediate
# literals and constants in other bodies cannot satisfy this check.
micro evaluation_answer(checked: ValkyrieVerifiedModules) -> i64 {
    let mut m: usize = 0
    while m < checked.mir_modules.length() {
        let entries: [MirFunction] = checked.mir_modules⁅m⁆.functions
        let mut i: usize = 0
        while i < entries.length() {
            let fn_body: MirFunction = entries⁅i⁆
            if checked.is_root(fn_body.declaration) && fn_body.blocks.length() == 1 {
                let block: MirBlock = fn_body.blocks⁅0⁆
                let result: u32 = match block.terminator {
                    case Return { value }: value
                    else: return -1
                }
                let mut j: usize = 0
                while j < block.instructions.length() {
                    let op: MirInstruction = block.instructions⁅j⁆
                    if op.result == result {
                        match op.kind {
                            case InvokeDirect { declaration, arguments }: return 0
                            case ConstInt { value }:
                                if value.negative || value.magnitude.limbs.length() != 1 { return -2 }
                                return value.magnitude.limbs⁅0⁆ as i64
                            else: return -3
                        }
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        m = m + 1
    }
    return -4
}

micro source_evaluation_probe() -> i64 {
    let mut session: NyarSession = nyar_session_empty()
    let store: ValkyrieCheckStore = ValkyrieCheckStore::new()
    if !valkyrie_register_frontend(session, store) { return -1 }
    let request: SessionPackageRequest = SessionPackageRequest { language: "valkyrie", dialect: "", root_package_id: "app" }
    let common: utf8 = r"""namespace app;
[primitive(integer.signed(24))] structure Word {}
type i24 = Word;
micro pass<T>(x:T)->T { let copy:T = x; return copy }
[host_contract] micro observe(x:Word)->Word
micro choose(flag:bool, a:Word, b:Word)->Word { if flag {return pass(a)}; return pass(b) }
"""
    let head: utf8 = r"imply Word { infix `+`(self, rhs:Self):Self { "
    let tail: utf8 = r" } } [export] micro run()->Word {return 17i24 + 23i24}"
    let mut index: usize = 0
    let cases: [utf8] = ["return choose(true, self, rhs)", "return choose(false, self, rhs)",
        "observe(self); return rhs", "return self + rhs"]
    let expected: [i64] = [17, 23, 0, 0]
    while index < cases.length() {
        let input: SessionInput = evaluation_input(session.next_revision(), common ++ head ++ cases⁅index⁆ ++ tail)
        if !session.install(input) { return -2 }
        let gate: SessionBuildGate = session.check_for_build(request)
        if gate.input.is_none() {
            if gate.check.value.is_some() && gate.check.value.unwrap().length() > 0 { valkyrie_stage_trace(gate.check.value.unwrap()⁅0⁆.code) }
            return -3
        }
        let checked: ValkyrieVerifiedModules = store.checked(input, "app").unwrap()
        if evaluation_answer(checked) != 0 { return -4 }
        if evaluation_answer(checked.prepare_source_calls(input).unwrap()) != 0 { return -14 }
        let mut policy: SessionInput = input
        policy.options = [SessionOption { name: "valkyrie.evaluation_budget", value: "-1" }]
        match checked.prepare_source_calls(policy) {
            case Fine(_): return -15
            case Fail(reason): if reason != "valkyrie.optimize.invalid_evaluation_budget" { return -16 }
        }
        policy.options = [SessionOption { name: "valkyrie.evaluation_budget", value: "0" }]
        if evaluation_answer(checked.prepare_source_calls(policy).unwrap()) != 0 { return -17 }
        policy.options = [SessionOption { name: "valkyrie.evaluation_budget", value: "128" }]
        let reduced: ValkyrieVerifiedModules = match checked.prepare_source_calls(policy) {
            case Fine(result): result
            case Fail(error): return -5
        }
        if evaluation_answer(reduced) != expected⁅index⁆ { return -10 - (index as i64) }
        if evaluation_answer(store.checked(input, "app").unwrap()) != 0 { return -6 }
        if evaluation_answer(checked.reduce_source_calls(1).unwrap()) != 0 { return -7 }
        if index == 0 {
            let mut next: SessionInput = input
            next.revision = session.next_revision()
            next.options = [input.options⁅0⁆, input.options⁅1⁆, policy.options⁅0⁆]
            if !session.install(next) || !session.check_for_build(request).check.reused { return -18 }
            if evaluation_answer(store.checked(next, "app").unwrap().prepare_source_calls(next).unwrap()) != 17 { return -19 }
        }
        index = index + 1
    }
    let patterns: utf8 = r"""namespace app;
[primitive(integer.signed(128))] structure Wide {}
[host_contract] micro observe(x:Wide)->Wide
micro choose(x:Wide)->Wide { match x { case 18446744073709551617: return 17 else: return 23 } }
micro guarded(x:Wide)->Wide { match x { case 18446744073709551617: return 17 else: return observe(x) } }
micro flag(x:bool)->Wide { match x { case true: return 17 else: return 23 } }
""" ++ r"[export] micro run()->Wide { return "
    let expressions: [utf8] = ["choose(18446744073709551617)", "choose(36893488147419103233)", "choose(1)",
        "guarded(18446744073709551617)", "guarded(1)", "flag(true)", "flag(false)"]
    let answers: [i64] = [17, 23, 23, 17, 0, 17, 23]
    let mut branch: usize = 0
    while branch < expressions.length() {
        let example: SessionInput = evaluation_input(session.next_revision(), patterns ++ expressions⁅branch⁆ ++ r" }")
        if !session.install(example) || session.check_for_build(request).input.is_none() { return -30 - (branch as i64) }
        let original: ValkyrieVerifiedModules = store.checked(example, "app").unwrap()
        if evaluation_answer(original.reduce_source_calls(1).unwrap()) != 0 { return -40 }
        if evaluation_answer(original.reduce_source_calls(128).unwrap()) != answers⁅branch⁆ { return -50 - (branch as i64) }
        if evaluation_answer(store.checked(example, "app").unwrap()) != 0 { return -60 }
        branch = branch + 1
    }
    let absent: SessionInput = evaluation_input(session.next_revision(), common ++ r"[export] micro run()->Word {return 17i24 + 23i24}")
    if !session.install(absent) || session.check_for_build(request).input.is_some() { return -9 }
    return 42
}

[test]
micro `source reduction follows the selected body and leaves opaque calls intact`() {
    let status: i64 = source_evaluation_probe()
    if status != 42 { panic("source evaluation failed: {status}") }
}
