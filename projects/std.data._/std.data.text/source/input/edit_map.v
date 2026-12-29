namespace std.data.text;

using std.data.{
    DataOutcome,
    DataRevision,
    data_outcome_failed,
    data_outcome_of,
    data_revision_advance,
    data_revision_belongs_to
};
using std.diagnostic.{Diagnostic, Error, Span, new_span};
using std.data.text.{TextSource};
using std.text.{utf8, Utf8Builder};
using std.types.{Option, Some, None};

# 一次文本替换，范围按 UTF-8 字节半开区间 [start, end) 表示。
structure TextEdit {
    start: usize
    end: usize
    replacement: utf8
}

micro new_text_edit(start: usize, end: usize, replacement: utf8) -> TextEdit {
    return TextEdit {
        start: start,
        end: end,
        replacement: replacement
    }
}

enums TextInsertionAffinity {
    BeforeInsertions
    AfterInsertions
}

structure TextEditMapRange {
    start: usize
    end: usize
}

# 批量编辑按旧坐标升序；非空替换不得重叠，同点纯插入按数组顺序生效。
structure TextEditMap {
    base: DataRevision
    base_length: usize
    edits: [TextEdit]
}

private micro text_edit_is_scalar_boundary(text: utf8, offset: usize) -> bool {
    let length: usize = text.byte_length()
    if offset > length {
        return false
    }
    if offset == length {
        return true
    }
    let lead: u32 = text.byte_at(offset) as u32
    return (lead & 0xC0) != 0x80
}

micro text_edit_map_new(
    base: DataRevision,
    base_length: usize,
    edits: [TextEdit]
) -> Option<TextEditMap> {
    let mut index: usize = 0
    let mut previous_start: usize = 0
    let mut previous_end: usize = 0
    while index < edits.length() {
        let edit: TextEdit = edits⁅index⁆
        if edit.end < edit.start || edit.end > base_length {
            return None
        }
        if index > 0 {
            if edit.start < previous_start || edit.start < previous_end {
                return None
            }
        }
        previous_start = edit.start
        previous_end = edit.end
        index = index + 1
    }
    return Some(TextEditMap {
        base: base,
        base_length: base_length,
        edits: edits
    })
}

micro text_edit_map_is_current(map: TextEditMap, revision: DataRevision) -> bool {
    if map.base.generation != revision.generation {
        return false
    }
    return data_revision_belongs_to(map.base, revision.source)
}

# 将文本重放到旧修订的新快照；任一边界/重叠/错版错误都返回失败，不夹界。
micro text_source_apply_edits(
    source: TextSource,
    edits: [TextEdit]
) -> DataOutcome<TextSource> {
    let base_length: usize = source.byte_length
    let mut index: usize = 0
    let mut previous_start: usize = 0
    let mut previous_end: usize = 0
    while index < edits.length() {
        let edit: TextEdit = edits⁅index⁆
        if edit.end < edit.start || edit.end > base_length {
            return data_outcome_failed::<TextSource>([Diagnostic {
                code: "text.edit.range_invalid",
                severity: Error,
                message: "edit range is outside the immutable snapshot",
                span: new_span(edit.start, edit.end),
                related: new_span(0, 0)
            }])
        }
        if !text_edit_is_scalar_boundary(source.text, edit.start) || !text_edit_is_scalar_boundary(source.text, edit.end) {
            return data_outcome_failed::<TextSource>([Diagnostic {
                code: "text.edit.scalar_boundary",
                severity: Error,
                message: "edit range splits a UTF-8 scalar",
                span: new_span(edit.start, edit.end),
                related: new_span(0, 0)
            }])
        }
        if index > 0 {
            if edit.start < previous_start || edit.start < previous_end {
                return data_outcome_failed::<TextSource>([Diagnostic {
                    code: "text.edit.overlap_or_order",
                    severity: Error,
                    message: "batch edits must be sorted and must not overlap",
                    span: new_span(edit.start, edit.end),
                    related: new_span(previous_start, previous_end)
                }])
            }
        }
        previous_start = edit.start
        previous_end = edit.end
        index = index + 1
    }

    let mut capacity: usize = base_length
    index = 0
    while index < edits.length() {
        capacity = capacity + edits⁅index⁆.replacement.byte_length()
        index = index + 1
    }
    let mut builder: Utf8Builder = Utf8Builder::new(capacity)
    let mut old_offset: usize = 0
    index = 0
    while index < edits.length() {
        let edit: TextEdit = edits⁅index⁆
        if edit.start > old_offset {
            builder.append(source.text.byte_slice(old_offset, edit.start - old_offset))
        }
        builder.append(edit.replacement)
        old_offset = edit.end
        index = index + 1
    }
    if old_offset < base_length {
        builder.append(source.text.byte_slice(old_offset, base_length - old_offset))
    }
    let next_text: utf8 = builder.build()
    let next: TextSource = text_source_with_revision(
        data_revision_advance(source.revision),
        next_text
    )
    return data_outcome_of::<TextSource>(next)
}

# 将旧偏移映射到新修订；旧偏移若严格落在被替换区间内部则拒绝映射。
micro text_edit_map_offset(
    map: TextEditMap,
    old_offset: usize,
    affinity: TextInsertionAffinity
) -> Option<usize> {
    if old_offset > map.base_length {
        return None
    }
    let mut removed: usize = 0
    let mut inserted: usize = 0
    let mut index: usize = 0
    while index < map.edits.length() {
        let edit: TextEdit = map.edits⁅index⁆
        if edit.start > old_offset {
            break
        }
        if edit.start == edit.end && edit.start == old_offset {
            match affinity {
                case AfterInsertions:
                    inserted = inserted + edit.replacement.byte_length()
                case BeforeInsertions:
                    ()
            }
            index = index + 1
            continue
        }
        if edit.start < old_offset && old_offset < edit.end {
            return None
        }
        if edit.end <= old_offset {
            removed = removed + (edit.end - edit.start)
            inserted = inserted + edit.replacement.byte_length()
        }
        index = index + 1
    }
    if removed > old_offset {
        return None
    }
    return Some(old_offset - removed + inserted)
}

# 保守映射旧范围：与任何替换或边界插入相交即返回 None，由增量层重解析该区。
micro text_edit_map_range(
    map: TextEditMap,
    start: usize,
    end: usize
) -> Option<TextEditMapRange> {
    if end < start || end > map.base_length {
        return None
    }
    let mut index: usize = 0
    while index < map.edits.length() {
        let edit: TextEdit = map.edits⁅index⁆
        let insertion_inside: bool = edit.start == edit.end && edit.start > start && edit.start < end
        let insertion_at_edge: bool = edit.start == edit.end && (edit.start == start || edit.start == end)
        let intersects: bool = edit.start < end && edit.end > start
        if intersects || insertion_inside || insertion_at_edge {
            return None
        }
        index = index + 1
    }
    match text_edit_map_offset(map, start, BeforeInsertions) {
        case Some(mapped_start):
            match text_edit_map_offset(map, end, BeforeInsertions) {
                case Some(mapped_end):
                    return Some(TextEditMapRange {
                        start: mapped_start,
                        end: mapped_end
                    })
                case None:
                    return None
            }
        case None:
            return None
    }
}