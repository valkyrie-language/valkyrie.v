namespace std.data.parser;

using std.data.parser;

using std.collection::{ArrayList};
using std.types::{Option};

# 规则缓存：同时记录消费范围与检查范围。
#
# 一条 PEG 规则失败时可能已经检查过比成功消费范围更远的 token（失败分支、
# 前瞻、子规则检查）。编辑落在检查范围内也必须失效该条目，否则会把旧结果
# 错误复用。因此 `examined_end` 是缓存正确性的必要条件，而非性能提示。

structure MemoEntry {
    rule: utf8
    start: usize
    consumed: usize
    examined_end: usize
    ok: bool
    root_offset: i32
    sub_nodes: [GreenNode]
    message: utf8
}

class MemoTable {
    _entries: ArrayList<MemoEntry>
}

imply MemoTable {
    micro new() -> Self {
        return MemoTable {
            _entries: ArrayList::new(64)
        }
    }

    micro length(self) -> usize {
        return self._entries.length()
    }

    micro entry_at(self, index: usize) -> MemoEntry {
        let entries: [MemoEntry] = self._entries.to_array()
        return entries⁅index⁆
    }

    micro lookup(self, rule: utf8, start: usize) -> Option<MemoEntry> {
        let entries: [MemoEntry] = self._entries.to_array()
        let mut index: usize = 0
        while index < entries.length() {
            let entry: MemoEntry = entries⁅index⁆
            if entry.start == start && entry.rule == rule {
                return Some(entry)
            }
            index = index + 1
        }
        return None
    }

    micro store(mut self, entry: MemoEntry) -> unit {
        let entries: [MemoEntry] = self._entries.to_array()
        let mut index: usize = 0
        while index < entries.length() {
            let existing: MemoEntry = entries⁅index⁆
            if existing.start == entry.start && existing.rule == entry.rule {
                self._entries.set_cardinal(index, entry)
                return
            }
            index = index + 1
        }
        self._entries.push(entry)
    }

    # 编辑后按检查范围失效：只保留完全不依赖被改区间的条目。
    # `edit_start` 为 token 下标；`old_length` / `new_length` 为被替换与替换后的 token 数。
    micro invalidate(mut self, edit_start: usize, old_length: usize, new_length: usize) -> unit {
        let edit_end: usize = edit_start + old_length
        let entries: [MemoEntry] = self._entries.to_array()
        let mut kept: ArrayList<MemoEntry> = ArrayList::new(entries.length())
        let mut index: usize = 0
        while index < entries.length() {
            let entry: MemoEntry = entries⁅index⁆
            if entry.start >= edit_end && (old_length > 0 || entry.start >= edit_start) {
                let mut shifted: MemoEntry = entry
                if new_length >= old_length {
                    let delta: usize = new_length - old_length
                    shifted.start = entry.start + delta
                    shifted.examined_end = entry.examined_end + delta
                }
                else {
                    let delta: usize = old_length - new_length
                    shifted.start = entry.start - delta
                    shifted.examined_end = entry.examined_end - delta
                }
                kept.push(shifted)
            }
            else if entry.examined_end <= edit_start {
                kept.push(entry)
            }
            index = index + 1
        }
        self._entries = kept
    }
}
