namespace nyar.vm.legend_vm;

using nyar.vm.legend_vm;
using std.collection.{ArrayList};

# 副作用类别：回调、写入、抛出与宿主调用。抛出是 guest 可见结果，
# 与协调器自身故障分属两条通道，这里只记录位置，不解释载荷语义。
enums LegendEffectKind {
    Callback
    Write
    Raise
    HostCall
}

structure LegendEffectRecord {
    ordinal: u64
    kind: LegendEffectKind
}

# 效果日志：只追加，序号单调递增；已记录的回调、写入或抛出不能在回退/恢复后重放。
class LegendEffectJournal {
    _records: ArrayList<LegendEffectRecord>
    _next: u64
}

imply LegendEffectJournal {
    micro new() -> Self {
        return LegendEffectJournal { _records: ArrayList::new(0), _next: 1 }
    }

    # 记录一个已发生效果并分配单调序号；同一效果只记录一次。
    micro record(mut self, kind: LegendEffectKind) -> u64 {
        let ordinal: u64 = self._next
        self._next = self._next + 1
        self._records.push(LegendEffectRecord { ordinal: ordinal, kind: kind })
        return ordinal
    }

    micro count(self) -> usize {
        return self._records.length()
    }

    micro contains(self, ordinal: u64) -> bool {
        let mut index: usize = 0
        while index < self._records.length() {
            if self._records⁅index⁆.ordinal == ordinal {
                return true
            }
            index = index + 1
        }
        return false
    }

    micro last_ordinal(self) -> u64 {
        if self._records.length() == 0 {
            return 0
        }
        return self._records⁅self._records.length() - 1⁆.ordinal
    }
}

# 已提交效果上界：checkpoint 之前（含）的效果已落定；回退恢复只从上界之后继续。
structure LegendCommittedEffects { upto: u64 }

imply LegendCommittedEffects {
    # 序号大于上界的效果才允许在恢复后重放；已提交效果不允许重试。
    micro replayable_after(self, ordinal: u64) -> bool {
        return ordinal > self.upto
    }
}

# checkpoint 校准：执行方在发布活跃根前记录已提交效果序号。
# 回到解释器时按该序号判定哪些效果已落定；根与 checkpoint 同属一方持有。
structure LegendCheckpoint {
    committed_effect: u64
}

imply LegendCheckpoint {
    micro committed(self) -> LegendCommittedEffects {
        return LegendCommittedEffects { upto: self.committed_effect }
    }
}
