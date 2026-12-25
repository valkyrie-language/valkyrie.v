namespace nyar.vm.legend_vm;

using nyar.vm.legend_vm;
using nyar.vm;
using nyar.vm.odin_vm;

micro test_interpret(language: u8, position: i64) -> VmStep<i64, u32, i32> {
    return Returned { result: position }
}

micro test_invalidate(program: OdinEntry, position: i64) -> LegendExit<i64, i64, u32, i32> {
    return Invalidated { checkpoint: position + 1 }
}

[test]
micro invalidation_uses_post_effect_checkpoint() {
    let executor: LegendExecutor<u8, i64, i64, u32, i32> = LegendExecutor {
        interpret: micro(language: u8, position: i64) -> VmStep<i64, u32, i32> {
            return test_interpret(language, position)
        },
        execute: micro(program: OdinEntry, position: i64) -> LegendExit<i64, i64, u32, i32> {
            return test_invalidate(program, position)
        }
    }
    let entry: OdinEntry = OdinEntry {
        instance: OdinInstanceId { value: 7 }, function: OdinFunctionIndex { value: 3 }
    }
    let plan: LegendProjection = Residual { entry: entry }
    match executor.advance(1 as u8, plan, 41 as i64) {
        case Returned { result }: if result != 42 { panic("replayed effect") }
        else: panic("expected fallback")
    }
}
