namespace nyar.vm.clr;

using nyar.vm.clr;
using nyar.vm.{VmLoadStage, VmLoadError};
using std.types.{Result, Fine, Fail};

micro decode_ok(input: u8) -> Result<u16, i32> { return Fine(input as u16) }
micro decode_fail(input: u8) -> Result<u16, i32> { return Fail(1) }
micro verify_ok(data: u16) -> Result<u32, i32> { return Fine(data as u32) }
micro verify_fail(proof: u32) -> Result<u32, i32> { return Fail(2) }
micro resolve_ok(proof: u32) -> Result<u64, i32> { return Fine(proof as u64) }
micro resolve_fail(proof: u32) -> Result<u64, i32> { return Fail(3) }
micro instantiate_ok(resolved: u64) -> Result<u32, i32> { return Fine(resolved as u32) }
micro instantiate_fail(resolved: u64) -> Result<u32, i32> { return Fail(4) }
micro discard_reason(reason: i32) -> unit { return () }

[test]
micro loader_reports_failing_stage_and_discards() {
    let chain: ClrLoadChain<u8, u16, u32, u64, u32, i32> = ClrLoadChain {
        decode: micro(input: u8) -> Result<u16, i32> { return decode_fail(input) },
        validate: micro(data: u16) -> Result<u32, i32> { return verify_ok(data) },
        resolve: micro(proof: u32) -> Result<u64, i32> { return resolve_ok(proof) },
        instantiate: micro(resolved: u64) -> Result<u32, i32> { return instantiate_ok(resolved) },
        discard: micro(reason: i32) -> unit { return discard_reason(reason) }
    }
    match chain.load(7 as u8) {
        case Fail(error):
            match error.stage {
                case Decode: if error.cause != 1 { panic("cause lost") }
                else: panic("wrong decode stage")
            }
        case Fine(_): panic("half instance accepted")
    }

    let verify_chain: ClrLoadChain<u8, u16, u32, u64, u32, i32> = ClrLoadChain {
        decode: micro(input: u8) -> Result<u16, i32> { return decode_ok(input) },
        validate: micro(data: u16) -> Result<u32, i32> { return verify_fail(data as u32) },
        resolve: micro(proof: u32) -> Result<u64, i32> { return resolve_ok(proof) },
        instantiate: micro(resolved: u64) -> Result<u32, i32> { return instantiate_ok(resolved) },
        discard: micro(reason: i32) -> unit { return discard_reason(reason) }
    }
    match verify_chain.load(7 as u8) {
        case Fail(error):
            match error.stage {
                case Verify: if error.cause != 2 { panic("cause lost") }
                else: panic("wrong verify stage")
            }
        case Fine(_): panic("half instance accepted")
    }

    let resolve_chain: ClrLoadChain<u8, u16, u32, u64, u32, i32> = ClrLoadChain {
        decode: micro(input: u8) -> Result<u16, i32> { return decode_ok(input) },
        validate: micro(data: u16) -> Result<u32, i32> { return verify_ok(data) },
        resolve: micro(proof: u32) -> Result<u64, i32> { return resolve_fail(proof) },
        instantiate: micro(resolved: u64) -> Result<u32, i32> { return instantiate_ok(resolved) },
        discard: micro(reason: i32) -> unit { return discard_reason(reason) }
    }
    match resolve_chain.load(7 as u8) {
        case Fail(error):
            match error.stage {
                case Bind: if error.cause != 3 { panic("cause lost") }
                else: panic("wrong resolve stage")
            }
        case Fine(_): panic("half instance accepted")
    }

    let instantiate_chain: ClrLoadChain<u8, u16, u32, u64, u32, i32> = ClrLoadChain {
        decode: micro(input: u8) -> Result<u16, i32> { return decode_ok(input) },
        validate: micro(data: u16) -> Result<u32, i32> { return verify_ok(data) },
        resolve: micro(proof: u32) -> Result<u64, i32> { return resolve_ok(proof) },
        instantiate: micro(resolved: u64) -> Result<u32, i32> { return instantiate_fail(resolved) },
        discard: micro(reason: i32) -> unit { return discard_reason(reason) }
    }
    match instantiate_chain.load(7 as u8) {
        case Fail(error):
            match error.stage {
                case Instantiate: if error.cause != 4 { panic("cause lost") }
                else: panic("wrong instantiate stage")
            }
        case Fine(_): panic("half instance accepted")
    }
}

[test]
micro successful_chain_publishes_closed_instance() {
    let chain: ClrLoadChain<u8, u16, u32, u64, u32, i32> = ClrLoadChain {
        decode: micro(input: u8) -> Result<u16, i32> { return decode_ok(input) },
        validate: micro(data: u16) -> Result<u32, i32> { return verify_ok(data) },
        resolve: micro(proof: u32) -> Result<u64, i32> { return resolve_ok(proof) },
        instantiate: micro(resolved: u64) -> Result<u32, i32> { return instantiate_ok(resolved) },
        discard: micro(reason: i32) -> unit { return discard_reason(reason) }
    }
    match chain.load(7 as u8) {
        case Fine(closure): if closure != 7 { panic("closure lost") }
        case Fail(_): panic("valid chain rejected")
    }
}
