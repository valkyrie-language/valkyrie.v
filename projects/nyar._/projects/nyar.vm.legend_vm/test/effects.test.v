namespace nyar.vm.legend_vm;

using nyar.vm.legend_vm;

[test]
micro committed_effects_are_not_replayed() {
    let mut journal: LegendEffectJournal = LegendEffectJournal::new()
    let callback: u64 = journal.record(Callback)
    let write: u64 = journal.record(Write)
    let raised: u64 = journal.record(Raise)

    if journal.contains(callback) == false { panic("lost callback") }
    if journal.contains(write) == false { panic("lost write") }
    if journal.contains(raised) == false { panic("lost raise") }

    # 第二个效果提交后守卫失效：checkpoint 上界为 write 序号。
    let checkpoint: LegendCheckpoint = LegendCheckpoint { committed_effect: write }
    let committed: LegendCommittedEffects = checkpoint.committed()

    if committed.replayable_after(callback) { panic("committed callback replayed") }
    if committed.replayable_after(write) { panic("committed write replayed") }
    if committed.replayable_after(raised) == false { panic("uncommitted raise treated as committed") }
    if committed.replayable_after(write + 1) == false { panic("later effect not replayable") }
}

[test]
micro journal_ordinals_are_monotonic_and_unique() {
    let mut journal: LegendEffectJournal = LegendEffectJournal::new()
    let first: u64 = journal.record(HostCall)
    let second: u64 = journal.record(Write)
    let third: u64 = journal.record(Callback)
    if second <= first || third <= second { panic("effect ordinal not monotonic") }
    if journal.count() != 3 { panic("effect count lost") }
    if journal.contains(first) == false || journal.contains(second) == false || journal.contains(third) == false {
        panic("recorded effect missing")
    }
}
