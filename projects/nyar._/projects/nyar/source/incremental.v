namespace nyar;

using nyar;

using std.collection::{ArrayList};

# Nyar 通用增量查询缓存：只依赖输入身份与依赖集合，不感知具体语言或包管理器。
# 每次查询记录自身身份、值身份和依赖身份；源身份变化时按依赖精确失效。
# 该结构可进程内独立使用，不要求 Legion 或任何工程清单存在。

structure IncrementalQueryEntry {
    key: utf8
    generation: u64
    value: utf8
    dependencies: [utf8]
    valid: bool
}

structure IncrementalCacheStats {
    total: usize
    valid: usize
    invalidated: usize
}

class IncrementalCache {
    _entries: ArrayList<IncrementalQueryEntry>
    _generation: u64
}

imply IncrementalCache {
    micro new() -> Self {
        return IncrementalCache {
            _entries: ArrayList::new(0),
            _generation: 1
        }
    }

    micro generation(self) -> u64 {
        return self._generation
    }

    micro lookup(self, key: utf8) -> IncrementalQueryEntry {
        let mut index: usize = 0
        while index < self._entries.length() {
            let entry: IncrementalQueryEntry = self._entries⁅index⁆
            if entry.key == key {
                return entry
            }
            index = index + 1
        }
        return IncrementalQueryEntry {
            key: key,
            generation: 0,
            value: "",
            dependencies: [],
            valid: false
        }
    }

    micro store(mut self, key: utf8, value: utf8, dependencies: [utf8]) -> unit {
        let mut index: usize = 0
        while index < self._entries.length() {
            let entry: IncrementalQueryEntry = self._entries⁅index⁆
            if entry.key == key {
                self._entries⁅index⁆ = IncrementalQueryEntry {
                    key: key,
                    generation: self._generation,
                    value: value,
                    dependencies: dependencies,
                    valid: true
                }
                return
            }
            index = index + 1
        }
        self._entries.push(IncrementalQueryEntry {
            key: key,
            generation: self._generation,
            value: value,
            dependencies: dependencies,
            valid: true
        })
    }

    # 失效所有直接或间接依赖指定身份的查询；返回被标记失效的条目数。
    micro invalidate(mut self, identity: utf8) -> usize {
        let mut count: usize = 0
        let mut index: usize = 0
        while index < self._entries.length() {
            let entry: IncrementalQueryEntry = self._entries⁅index⁆
            if entry.valid && incremental_list_contains(entry.dependencies, identity) {
                self._entries⁅index⁆ = IncrementalQueryEntry {
                    key: entry.key,
                    generation: entry.generation,
                    value: entry.value,
                    dependencies: entry.dependencies,
                    valid: false
                }
                count = count + 1
            }
            index = index + 1
        }
        return count
    }

    micro invalidate_all(mut self) -> unit {
        let mut index: usize = 0
        while index < self._entries.length() {
            let entry: IncrementalQueryEntry = self._entries⁅index⁆
            if entry.valid {
                self._entries⁅index⁆ = IncrementalQueryEntry {
                    key: entry.key,
                    generation: entry.generation,
                    value: entry.value,
                    dependencies: entry.dependencies,
                    valid: false
                }
            }
            index = index + 1
        }
        self._generation = self._generation + 1
    }

    micro stats(self) -> IncrementalCacheStats {
        let mut valid_count: usize = 0
        let mut index: usize = 0
        while index < self._entries.length() {
            if self._entries⁅index⁆.valid {
                valid_count = valid_count + 1
            }
            index = index + 1
        }
        return IncrementalCacheStats {
            total: self._entries.length(),
            valid: valid_count,
            invalidated: self._entries.length() - valid_count
        }
    }
}

micro incremental_list_contains(items: [utf8], value: utf8) -> bool {
    let mut index: usize = 0
    while index < items.length() {
        if items⁅index⁆ == value {
            return true
        }
        index = index + 1
    }
    return false
}

# 由有序输入身份合成稳定查询身份；分隔符避免相邻段拼接歧义。
micro incremental_identity(parts: [utf8]) -> utf8 {
    let mut identity: utf8 = ""
    let mut index: usize = 0
    while index < parts.length() {
        if index > 0 {
            identity = identity ++ "\u001f"
        }
        identity = identity ++ parts⁅index⁆
        index = index + 1
    }
    return identity
}
