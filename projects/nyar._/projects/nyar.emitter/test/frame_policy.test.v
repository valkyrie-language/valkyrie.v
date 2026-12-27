namespace nyar.emitter.native.x64.frame.test;

using nyar.emitter.native.x64.abi;
using nyar.emitter.native.x64.frame;
using std.types.{Fine, Fail};

micro frame_bytes(abi: X64Abi, args: usize, locals: usize) -> i64 {
    match x64_plan_frame(abi, args, locals) {
        case Fine(plan): return plan.frame_size as i64
        case Fail(_): return -1
    }
}

micro frame_policy_probe() -> i64 {
    let win: X64Abi = x64_win64_abi()
    let sysv: X64Abi = x64_sysv_abi()
    if frame_bytes(win, 0, 0) != 40 || frame_bytes(sysv, 0, 0) != 8 { return -1 }
    if frame_bytes(win, 4, 507) != 4088 || frame_bytes(win, 4, 508) != -1 { return -2 }
    if frame_bytes(sysv, 6, 511) != 4088 || frame_bytes(sysv, 6, 512) != -1 { return -3 }
    if frame_bytes(win, 5, 505) != 4088 || frame_bytes(win, 5, 506) != -1 { return -4 }
    if frame_bytes(sysv, 7, 509) != 4088 || frame_bytes(sysv, 7, 510) != -1 { return -5 }
    if frame_bytes(sysv, 516, 0) != 4088 || frame_bytes(sysv, 517, 0) != -1 { return -6 }
    if frame_bytes(win, 536870912, 0) != -1 || frame_bytes(sysv, 0, 536870912) != -1 { return -7 }
    return 42
}

[test]
micro `unprobed frames include outgoing arguments and the return address alignment`() {
    if frame_policy_probe() != 42 { panic("invalid frame boundary") }
}
