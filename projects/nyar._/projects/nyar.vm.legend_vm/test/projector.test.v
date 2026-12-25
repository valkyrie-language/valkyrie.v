namespace nyar.vm.legend_vm;

using nyar.vm.legend_vm;
using std.types.{Result, Fine, Fail};

[test]
micro rejected_projector_keeps_interpret_path() {
    let projector: LegendProjector<u8, u8, u8, u16, [u64], i32> = LegendProjector {
        project: micro(interpreter: u8, program: u8, static_input: LegendStaticInput<u8>) -> Result<LegendResidual<u16, [u64]>, i32> {
            return Fail(1)
        }
    }
    match projector.decide(1 as u8, 2 as u8, LegendStaticInput { value: 3 as u8 }) {
        case Rejected { reason }:
            if reason != 1 { panic("reject reason lost") }
        case Specialized { residual }: panic("unexpected specialized residual")
    }
}

[test]
micro specialized_projector_carries_residual_and_closure() {
    let projector: LegendProjector<u8, u8, u8, u16, [u64], i32> = LegendProjector {
        project: micro(interpreter: u8, program: u8, static_input: LegendStaticInput<u8>) -> Result<LegendResidual<u16, [u64]>, i32> {
            return Fine(LegendResidual { program: 9 as u16, dependencies: [7, 11] })
        }
    }
    match projector.decide(1 as u8, 2 as u8, LegendStaticInput { value: 3 as u8 }) {
        case Specialized { residual }:
            if residual.program != 9 { panic("residual program lost") }
            if residual.dependencies⁅0⁆ != 7 { panic("dependency edge lost") }
        case Rejected { reason }: panic("unexpected reject")
    }
}

[test]
micro static_input_stays_out_of_dynamic_request() {
    let request: LegendSpecializeRequest<u8, u8> = LegendSpecializeRequest {
        program: 2 as u8, static_input: LegendStaticInput { value: 3 as u8 }
    }
    if request.program != 2 { panic("program lost") }
    if request.static_input.value != 3 { panic("static input lost") }
}
