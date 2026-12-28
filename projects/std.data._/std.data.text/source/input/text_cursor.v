namespace std.data.text;

using std.data.text;
using std.types.{Option, Some, None};

# 有界游标：同一份不可变文本快照上的连续视图。
#
# - 位置以 UTF-8 字节偏移计；移动始终跨越完整码点。
# - 游标只观察界内字节，并记录已观察边界（`examined_end`）与是否观察到文末，
#   作为词法缓存失效判定的读依赖。
# - 回溯恢复位置，不清除已观察事实。
# - 界内偏移必须落在码点边界；构造时收敛越界，子视图截在编码单元中部时拒绝。

structure TextCursor {
    source: utf8
    bound_start: usize
    bound_end: usize
    byte_offset: usize
    examined_end: usize
    observed_end_of_input: bool
}

# 位置检查点：只记录可回退的消费位置；观察边界是单调读依赖，不随回溯回退。
structure TextCursorCheckpoint {
    byte_offset: usize
}

micro text_cursor(source: utf8) -> TextCursor {
    let length: usize = source.byte_length()
    return TextCursor {
        source: source,
        bound_start: 0,
        bound_end: length,
        byte_offset: 0,
        examined_end: 0,
        observed_end_of_input: false
    }
}

# 初始界为 [0, length]；起止收敛到 [0, length] 且保持 start <= end。
micro text_cursor_bounded(source: utf8, start: usize, stop: usize) -> TextCursor {
    let length: usize = source.byte_length()
    let mut begin: usize = start
    if begin > length {
        begin = length
    }
    let mut end: usize = stop
    if end > length {
        end = length
    }
    if end < begin {
        end = begin
    }
    return TextCursor {
        source: source,
        bound_start: begin,
        bound_end: end,
        byte_offset: begin,
        examined_end: begin,
        observed_end_of_input: false
    }
}

# 码点边界判定；offset 允许等于文本字节长度（文末）。
private micro text_cursor_is_boundary(source: utf8, offset: usize) -> bool {
    let length: usize = source.byte_length()
    if offset > length {
        return false
    }
    if offset == length {
        return true
    }
    let lead: u32 = source.byte_at(offset) as u32
    return (lead & 0xC0) != 0x80
}

imply TextCursor {
    micro position(self) -> usize {
        return self.byte_offset
    }

    micro at_end(self) -> bool {
        return self.byte_offset >= self.bound_end
    }

    micro byte_length(self) -> usize {
        return self.bound_end - self.bound_start
    }

    micro remaining(self) -> usize {
        return self.bound_end - self.byte_offset
    }

    private micro observe_scalar(mut self, offset: usize) -> usize {
        if offset >= self.bound_end {
            self.observed_end_of_input = true
            return 0
        }
        let width: usize = self.source.char_width_at(offset)
        let mut stop: usize = offset + width
        if stop > self.bound_end {
            stop = self.bound_end
        }
        if stop > self.examined_end {
            self.examined_end = stop
        }
        return width
    }

    # 观察当前码点但不消费；界尽头返回 None 并记录文末已观察。
    micro peek(mut self) -> Option<char> {
        if self.byte_offset >= self.bound_end {
            self.observed_end_of_input = true
            return None
        }
        let offset: usize = self.byte_offset
        self.observe_scalar(offset)
        return Some(self.source.character_at_byte(offset))
    }

    # 观察相对当前位置向后第 distance 个码点（0 为当前），不移动位置。
    micro lookahead(mut self, distance: usize) -> Option<char> {
        let mut offset: usize = self.byte_offset
        let mut steps: usize = 0
        while steps < distance {
            if offset >= self.bound_end {
                self.observed_end_of_input = true
                return None
            }
            offset = offset + self.source.char_width_at(offset)
            steps = steps + 1
        }
        if offset >= self.bound_end {
            self.observed_end_of_input = true
            return None
        }
        self.observe_scalar(offset)
        return Some(self.source.character_at_byte(offset))
    }

    # 消费当前码点并前进；界尽头返回 None。
    micro advance(mut self) -> Option<char> {
        if self.byte_offset >= self.bound_end {
            self.observed_end_of_input = true
            return None
        }
        let offset: usize = self.byte_offset
        let width: usize = self.observe_scalar(offset)
        self.byte_offset = offset + width
        return Some(self.source.character_at_byte(offset))
    }

    micro checkpoint(self) -> TextCursorCheckpoint {
        return TextCursorCheckpoint {
            byte_offset: self.byte_offset
        }
    }

    # 回溯到检查点；已扩展的观察边界与文末观察事实保留。
    micro restore(mut self, checkpoint: TextCursorCheckpoint) -> unit {
        if checkpoint.byte_offset >= self.bound_start && checkpoint.byte_offset <= self.bound_end {
            self.byte_offset = checkpoint.byte_offset
        }
    }

    # 在当前界内取子视图 [from, stop)（绝对字节偏移）。
    # 越出当前界或截入编码单元中部时返回 None，不收敛到相邻边界。
    micro bounded(self, from: usize, stop: usize) -> Option<TextCursor> {
        if from < self.bound_start || stop > self.bound_end || stop < from {
            return None
        }
        if !text_cursor_is_boundary(self.source, from) || !text_cursor_is_boundary(self.source, stop) {
            return None
        }
        return Some(TextCursor {
            source: self.source,
            bound_start: from,
            bound_end: stop,
            byte_offset: from,
            examined_end: from,
            observed_end_of_input: false
        })
    }
}