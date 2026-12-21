namespace std.data.parser;

using std.data.parser;

# 不可变源码快照与编辑描述。
# 快照只承载文本本身；绝对位置由语法树视图按当前快照重新计算。

structure SourceSnapshot {
    text: utf8
}

# 单次文本编辑：`[start, start + old_length)` 被替换为 `new_text`。
# 偏移为 utf8 码点口径，与 std.data.text.valkyrie 的 span 口径一致。
structure SourceEdit {
    start: usize
    old_length: usize
    new_text: utf8
}

micro source_snapshot(text: utf8) -> SourceSnapshot {
    return SourceSnapshot {
        text: text
    }
}

micro source_edit(start: usize, old_length: usize, new_text: utf8) -> SourceEdit {
    return SourceEdit {
        start: start,
        old_length: old_length,
        new_text: new_text
    }
}

micro apply_source_edit(snapshot: SourceSnapshot, edit: SourceEdit) -> SourceSnapshot {
    let text: utf8 = snapshot.text
    let total: usize = text.length()
    let mut begin: usize = edit.start
    if begin > total {
        begin = total
    }
    let head: utf8 = text.slice(0, begin)
    let mut removed: usize = edit.old_length
    if begin + removed > total {
        removed = total - begin
    }
    let tail_start: usize = begin + removed
    let tail: utf8 = text.slice(tail_start, total - tail_start)
    return SourceSnapshot {
        text: head ++ edit.new_text ++ tail
    }
}
