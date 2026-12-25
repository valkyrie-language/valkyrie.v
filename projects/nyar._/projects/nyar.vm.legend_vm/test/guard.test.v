namespace nyar.vm.legend_vm;

using nyar.vm.legend_vm;
using std.types.{Option, Some, None};

[test]
micro invalidated_guard_reports_mismatched_fact() {
    let mut table: LegendGuardTable<u64, bool> = LegendGuardTable::new()
    let guard: LegendGuard<u64, bool> = LegendGuard {
        kind: ObjectShape, target: 7, observed: true
    }
    let index: usize = table.install(guard)

    let matcher: LegendFactMatch<bool> = LegendFactMatch {
        matches: micro(a: bool, b: bool) -> bool { return a == b }
    }
    let probe: LegendProbe<u64, bool> = LegendProbe {
        observe: micro(id: u64) -> Option<bool> { return Some(false) }
    }

    match table.first_invalid(probe, matcher) {
        case Some(failed):
            if failed != index { panic("wrong guard reported") }
            table.invalidate(failed)
        case None: panic("guard stayed valid after fact changed")
    }

    match table.state_at(index) {
        case Invalidated: ()
        case Valid: panic("invalidated guard still marked valid")
    }
}

[test]
micro matching_fact_keeps_guard_valid() {
    let mut table: LegendGuardTable<u64, bool> = LegendGuardTable::new()
    table.install(LegendGuard { kind: CallTarget, target: 3, observed: true })
    let matcher: LegendFactMatch<bool> = LegendFactMatch {
        matches: micro(a: bool, b: bool) -> bool { return a == b }
    }
    let probe: LegendProbe<u64, bool> = LegendProbe {
        observe: micro(id: u64) -> Option<bool> { return Some(true) }
    }
    match table.first_invalid(probe, matcher) {
        case Some(_): panic("valid guard reported invalid")
        case None: ()
    }
}

[test]
micro invalidation_checkpoint_sits_after_committed_effect() {
    let mut journal: LegendEffectJournal = LegendEffectJournal::new()
    let write: u64 = journal.record(Write)

    let mut table: LegendGuardTable<u64, bool> = LegendGuardTable::new()
    table.install(LegendGuard { kind: MetaTable, target: 7, observed: true })
    let matcher: LegendFactMatch<bool> = LegendFactMatch {
        matches: micro(a: bool, b: bool) -> bool { return a == b }
    }
    let probe: LegendProbe<u64, bool> = LegendProbe {
        observe: micro(id: u64) -> Option<bool> { return Some(false) }
    }
    match table.first_invalid(probe, matcher) {
        case Some(failed): table.invalidate(failed)
        case None: panic("guard stayed valid")
    }

    # 失效落点是该已提交写入之后的精确状态点；回退不得重放已提交写入。
    let invalidation: LegendGuardInvalidation<u64, u64> = LegendGuardInvalidation { target: 7, checkpoint: write + 1 }
    let checkpoint: LegendCheckpoint = LegendCheckpoint { committed_effect: write }
    if checkpoint.committed().replayable_after(invalidation.checkpoint) == false {
        panic("fallback lands before committed effect")
    }
    if journal.contains(write) == false { panic("committed write replayed away") }
}
