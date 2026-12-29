namespace std.data.text;

using std.data.{DataOutcome, data_outcome_of, data_outcome_partial, data_outcome_failed};
using std.data.text.{TextSource, TextEdit, TextEditMap, text_edit_map_new, text_source_apply_edits, text_edit_map_is_current};
using std.diagnostic.{Diagnostic, Error, Span, new_span};
using std.types.{Option};

# ---------- 受检局部替换 ----------

# 受检替换的产物：新不可变快照与旧坐标到新坐标的映射。旧快照仍可读。
structure CheckedReplacement {
    source: TextSource
    map: TextEditMap
}

micro checked_replacement_source(replacement: CheckedReplacement) -> TextSource {
    return replacement.source
}

micro checked_replacement_map(replacement: CheckedReplacement) -> TextEditMap {
    return replacement.map
}

# 对当前快照做受检批量替换。校验：基准修订一致、编辑升序非重叠、范围不越界、
# 边界不切分 UTF-8 标量；陈旧修订、冲突、非法边界一律拒绝，不夹界、不静默截断。
# 范围外原文保持；需要扩大重写区时由格式层复查受影响语法边界后另走结构替换。
micro apply_checked_replacement(source: TextSource, edits: [TextEdit]) -> DataOutcome<TextSource> {
    let result: DataOutcome<CheckedReplacement> = apply_checked_replacement_with_map(source, edits)
    match result {
        case Fine(value):
            return data_outcome_of(value.source)
        case Partial(value, diagnostics):
            return data_outcome_partial(value.source, diagnostics)
        case Failed(diagnostics):
            return data_outcome_failed::<TextSource>(diagnostics)
    }
}

# 同时返回旧→新坐标映射，供增量层按锚点重定位候选结果。
micro apply_checked_replacement_with_map(source: TextSource, edits: [TextEdit]) -> DataOutcome<CheckedReplacement> {
    let map: Option<TextEditMap> = text_edit_map_new(source.revision, source.byte_length, edits)
    if map.is_none() {
        return data_outcome_failed::<CheckedReplacement>([Diagnostic {
            code: "text.edit.invalid_batch",
            severity: Error,
            message: "edits must be sorted, non-overlapping and within the snapshot",
            span: new_span(0, 0),
            related: new_span(0, 0)
        }])
    }
    let bound_map: TextEditMap = map.unwrap()
    if !text_edit_map_is_current(bound_map, source.revision) {
        return data_outcome_failed::<CheckedReplacement>([Diagnostic {
            code: "text.edit.stale_revision",
            severity: Error,
            message: "replacement base revision does not match the immutable snapshot",
            span: new_span(0, 0),
            related: new_span(0, 0)
        }])
    }
    match text_source_apply_edits(source, edits) {
        case Fine(next):
            return data_outcome_of(CheckedReplacement { source: next, map: bound_map })
        case Partial(next, diagnostics):
            return data_outcome_partial(CheckedReplacement { source: next, map: bound_map }, diagnostics)
        case Failed(diagnostics):
            return data_outcome_failed::<CheckedReplacement>(diagnostics)
    }
}
