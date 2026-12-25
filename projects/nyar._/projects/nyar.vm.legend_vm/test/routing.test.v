namespace nyar.vm.legend_vm;

using nyar.vm.legend_vm;
using nyar.vm.odin_vm.{OdinEntry, OdinInstanceId, OdinFunctionIndex};

[test]
micro routes_do_not_cross_targets() {
    let router: LegendRouter<u64> = LegendRouter {
        route: micro(entry: u64) -> LegendResidualTarget {
            if entry < 10 { return Odin }
            if entry < 20 { return Jvm }
            if entry < 30 { return Clr }
            if entry < 40 { return Wasm }
            return Interpreted
        }
    }

    let odin: LegendRoute<u64> = router.resolve(3)
    match odin.target {
        case Odin: ()
        else: panic("odin entry cross-wired")
    }
    match odin.frame_owner {
        case TargetFrame: ()
        case InterpreterFrame: panic("odin target frame borrowed interpreter")
    }

    let jvm: LegendRoute<u64> = router.resolve(13)
    match jvm.target {
        case Jvm: ()
        else: panic("jvm entry cross-wired")
    }

    let clr: LegendRoute<u64> = router.resolve(23)
    match clr.target {
        case Clr: ()
        else: panic("clr entry cross-wired")
    }

    let wasm: LegendRoute<u64> = router.resolve(33)
    match wasm.target {
        case Wasm: ()
        else: panic("wasm entry cross-wired")
    }

    let interp: LegendRoute<u64> = router.resolve(50)
    match interp.target {
        case Interpreted: ()
        else: panic("interpreted entry cross-wired")
    }
    match interp.frame_owner {
        case InterpreterFrame: ()
        case TargetFrame: panic("interpreted target owns frame")
    }
}

[test]
micro native_target_routes_to_its_own_chain() {
    let router: LegendRouter<u64> = LegendRouter {
        route: micro(entry: u64) -> LegendResidualTarget { return Native }
    }
    let route: LegendRoute<u64> = router.resolve(1)
    match route.target {
        case Native: ()
        else: panic("native entry cross-wired to odin")
    }
}

[test]
micro odin_entry_keeps_public_identity() {
    let entry: OdinEntry = legend_odin_entry(OdinInstanceId { value: 7 }, OdinFunctionIndex { value: 3 })
    if entry.instance.value != 7 { panic("instance identity lost") }
    if entry.function.value != 3 { panic("function identity lost") }
}
