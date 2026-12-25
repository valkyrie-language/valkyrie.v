namespace nyar.vm.legend_vm;

using nyar.vm.legend_vm;
using std.collection.{ArrayList};
using std.types.{Option, Some, None};

# 守卫种类覆盖对象形状、字段、容器、元表、原型、描述符、调用目标与模块状态。
# 协调器只记录这些身份与特化期观察到的事实，不按语言名称解释对象模型。
enums LegendGuardKind {
    ObjectShape
    FieldPresence
    ContainerShape
    MetaTable
    Prototype
    Descriptor
    CallTarget
    ModuleState
}

structure LegendGuard<Id, Fact> {
    kind: LegendGuardKind
    target: Id
    observed: Fact
}

enums LegendGuardState {
    Valid
    Invalidated
}

# 事实比对由语言/对象模型提供：守卫保存特化期固化的事实，协调器不判断事实含义。
structure LegendFactMatch<Fact> {
    matches: micro(Fact, Fact) -> bool
}

# 探针：按目标身份取当前观察事实；取不到事实本身视为守卫不成立。
structure LegendProbe<Id, Fact> {
    observe: micro(Id) -> Option<Fact>
}

structure LegendGuardEntry<Id, Fact> {
    guard: LegendGuard<Id, Fact>
    state: LegendGuardState
}

# 守卫表：身份索引加已固化事实；检查只比对特化期记录的事实，不做名称反查。
class LegendGuardTable<Id, Fact> {
    _entries: ArrayList<LegendGuardEntry<Id, Fact>>
}

imply LegendGuardTable<Id, Fact> {
    micro new() -> Self {
        return LegendGuardTable { _entries: ArrayList::new(0) }
    }

    micro install(mut self, guard: LegendGuard<Id, Fact>) -> usize {
        self._entries.push(LegendGuardEntry { guard: guard, state: Valid })
        return self._entries.length() - 1
    }

    # 用当前观察事实复核全部存活守卫；返回首个失效守卫的索引；全部存活返回 None。
    micro first_invalid(self, probe: LegendProbe<Id, Fact>, matcher: LegendFactMatch<Fact>) -> Option<usize> {
        let mut index: usize = 0
        while index < self._entries.length() {
            let entry: LegendGuardEntry<Id, Fact> = self._entries⁅index⁆
            match entry.state {
                case Valid:
                    match probe.observe(entry.guard.target) {
                        case Some(current):
                            if matcher.matches(entry.guard.observed, current) == false {
                                return Some(index)
                            }
                        case None: return Some(index)
                    }
                case Invalidated: ()
            }
            index = index + 1
        }
        return None
    }

    micro invalidate(mut self, index: usize) -> unit {
        if index < self._entries.length() {
            let entry: LegendGuardEntry<Id, Fact> = self._entries⁅index⁆
            self._entries⁅index⁆ = LegendGuardEntry { guard: entry.guard, state: Invalidated }
        }
    }

    micro state_at(self, index: usize) -> LegendGuardState {
        if index < self._entries.length() {
            return self._entries⁅index⁆.state
        }
        return Invalidated
    }
}

# 失效落点：守卫在某已提交副作用之后的精确 checkpoint 失效；
# 回退只能回到该状态点，不得把已提交的回调、写入或异常当作未发生而重放。
structure LegendGuardInvalidation<Id, C> {
    target: Id
    checkpoint: C
}
