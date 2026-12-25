namespace nyar.vm;

using nyar.vm;

class ResumeState {
    count: usize
}

micro suspension_step(state: ResumeState) -> VmStep<i64, ResumeState, i32> {
    state.count = state.count + 1
    return Suspended { suspension: state }
}

micro suspension_resume(handle: ResumeState, decision: VmResume<i64>) -> VmStep<i64, ResumeState, i32> {
    if handle.count != 1 { return Raised { cause: 9 } }
    match decision {
        case Provided { input }: return Returned { result: input + 1 }
        case Cancelled: return Raised { cause: 7 }
    }
}

[test]
micro suspended_session_resumes_without_reentry() {
    let session: VmSession<ResumeState, i64, ResumeState, i64, i32> = VmSession {
        step: micro(state: ResumeState) -> VmStep<i64, ResumeState, i32> {
            return suspension_step(state)
        },
        resume: micro(handle: ResumeState, decision: VmResume<i64>) -> VmStep<i64, ResumeState, i32> {
            return suspension_resume(handle, decision)
        }
    }
    let state: ResumeState = ResumeState { count: 0 }
    match session.run(state, 4) {
        case Stopped { outcome }:
            match outcome {
                case Suspended { suspension }:
                    if state.count != 1 { panic("step replayed") }
                    match session.provide(suspension, 41 as i64) {
                        case Returned { result }: if result != 42 { panic("bad resume input") }
                        else: panic("resume did not return")
                    }
                    match session.cancel(suspension) {
                        case Raised { cause }: if cause != 7 { panic("bad cancel marker") }
                        else: panic("cancel did not reach engine")
                    }
                else: panic("expected suspension")
            }
        else: panic("expected stop")
    }
}