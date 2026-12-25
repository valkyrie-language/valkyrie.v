namespace nyar.vm;

using nyar.vm;
using std.types.{Result, Fine, Fail};

# 测试替身用不同宽度区分各阶段，出错后不能再发布映像。
micro decode_test(input: u8) -> Result<u16, i32> { return Fine(input as u16) }
micro verify_test(data: u16) -> Result<u32, i32> { return Fine(data as u32) }
micro deny_test(proof: u32) -> Result<u64, i32> { return Fail(proof as i32) }
micro prepare_test(bound: u64) -> Result<i64, i32> { panic("unexpected prepare") }

[test]
micro load_stops_before_prepare() {
    let loader: VmLoader<u8, u16, u32, u64, i64, i32> = VmLoader {
        decode: micro(input: u8) -> Result<u16, i32> { return decode_test(input) },
        verify: micro(data: u16) -> Result<u32, i32> { return verify_test(data) },
        bind: micro(proof: u32) -> Result<u64, i32> { return deny_test(proof) },
        prepare: micro(bound: u64) -> Result<i64, i32> { return prepare_test(bound) }
    }
    match loader.load(19 as u8) {
        case Fail(error):
            match error.stage {
                case Bind: if error.cause != 19 { panic("lost cause") }
                else: panic("wrong stage")
            }
        case Fine(image): panic("unbound image")
    }
}

class CountingState {
    count: usize
}

micro count_step(current: CountingState) -> VmStep<i64, u32, i32> {
    current.count = current.count + 1
    if current.count == 3 { return Returned { result: 42 } }
    return Advanced
}

[test]
micro exhausted_slice_preserves_state() {
    let state: CountingState = CountingState { count: 0 }
    let runner: VmInterpreter<CountingState, i64, u32, i32> = VmInterpreter {
        step: micro(current: CountingState) -> VmStep<i64, u32, i32> { return count_step(current) }
    }
    match runner.run_slice(state, 0) {
        case BudgetReached: if state.count != 0 { panic("executed at zero budget") }
        else: panic("early stop")
    }
    match runner.run_slice(state, 2) {
        case BudgetReached: if state.count != 2 { panic("bad budget") }
        else: panic("early stop")
    }
    match runner.run_slice(state, 8) {
        case Stopped { outcome }:
            match outcome {
                case Returned { result }: if result != 42 || state.count != 3 { panic("replayed") }
                else: panic("wrong stop")
            }
        else: panic("ignored return")
    }
}
