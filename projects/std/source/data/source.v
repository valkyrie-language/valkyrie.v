namespace std.data;

using std.primitive.{usize};

using std.text.{utf8};

# 来源身份与修订。`serial` 标识一次来源创建；`label` 只用于展示，不参与身份比较。
# 内容指纹不属于身份，也不得单独证明修订当前有效。
structure DataSourceIdentity {
    serial: usize
    label: utf8
}

micro new_data_source_identity(serial: usize, label: utf8) -> DataSourceIdentity {
    return DataSourceIdentity {
        serial: serial,
        label: label
    }
}

micro data_source_identity_equal(left: DataSourceIdentity, right: DataSourceIdentity) -> bool {
    return left.serial == right.serial
}

structure DataRevision {
    source: DataSourceIdentity
    generation: usize
}

micro new_data_revision(source: DataSourceIdentity, generation: usize) -> DataRevision {
    return DataRevision {
        source: source,
        generation: generation
    }
}

micro data_revision_initial(source: DataSourceIdentity) -> DataRevision {
    return DataRevision {
        source: source,
        generation: 0
    }
}

micro data_revision_advance(revision: DataRevision) -> DataRevision {
    return DataRevision {
        source: revision.source,
        generation: revision.generation + 1
    }
}

micro data_revision_belongs_to(revision: DataRevision, source: DataSourceIdentity) -> bool {
    return data_source_identity_equal(revision.source, source)
}

# 范围必须显式带单位；所有区间均为半开区间 [start, end)。
enums DataRangeUnit {
    UnicodeScalar
    Utf8Byte
    Utf16CodeUnit
    BinaryByte
    BinaryBit
}

structure DataRange {
    unit: DataRangeUnit
    start: usize
    end: usize
}

micro new_data_range(unit: DataRangeUnit, start: usize, end: usize) -> DataRange {
    return DataRange {
        unit: unit,
        start: start,
        end: end
    }
}

micro data_range_unit_equal(left: DataRangeUnit, right: DataRangeUnit) -> bool {
    match left {
        case UnicodeScalar:
            match right {
                case UnicodeScalar:
                    return true
                case Utf8Byte:
                    return false
                case Utf16CodeUnit:
                    return false
                case BinaryByte:
                    return false
                case BinaryBit:
                    return false
            }
        case Utf8Byte:
            match right {
                case Utf8Byte:
                    return true
                case UnicodeScalar:
                    return false
                case Utf16CodeUnit:
                    return false
                case BinaryByte:
                    return false
                case BinaryBit:
                    return false
            }
        case Utf16CodeUnit:
            match right {
                case Utf16CodeUnit:
                    return true
                case UnicodeScalar:
                    return false
                case Utf8Byte:
                    return false
                case BinaryByte:
                    return false
                case BinaryBit:
                    return false
            }
        case BinaryByte:
            match right {
                case BinaryByte:
                    return true
                case UnicodeScalar:
                    return false
                case Utf8Byte:
                    return false
                case Utf16CodeUnit:
                    return false
                case BinaryBit:
                    return false
            }
        case BinaryBit:
            match right {
                case BinaryBit:
                    return true
                case UnicodeScalar:
                    return false
                case Utf8Byte:
                    return false
                case Utf16CodeUnit:
                    return false
                case BinaryByte:
                    return false
            }
    }
}

# `limit` 按同一单位给出总长度；越界或倒序一律非法，不静默截短。
micro data_range_is_valid(range: DataRange, limit: usize) -> bool {
    return range.start <= range.end && range.end <= limit
}

micro data_range_is_empty(range: DataRange) -> bool {
    return range.start == range.end
}

micro data_range_length(range: DataRange) -> usize {
    if range.end < range.start {
        return 0
    }
    return range.end - range.start
}

micro data_range_contains(outer: DataRange, inner: DataRange) -> bool {
    if !data_range_unit_equal(outer.unit, inner.unit) {
        return false
    }
    return inner.start >= outer.start && inner.end <= outer.end
}

micro data_range_is_within(range: DataRange, outer: DataRange) -> bool {
    return data_range_contains(outer, range)
}

# 诊断位置绑定：来源、修订、单位范围缺一不可；`related` 可以由消费方另附。
structure DataOrigin {
    revision: DataRevision
    range: DataRange
}

micro new_data_origin(revision: DataRevision, range: DataRange) -> DataOrigin {
    return DataOrigin {
        revision: revision,
        range: range
    }
}

micro data_origin_range(origin: DataOrigin) -> DataRange {
    return origin.range
}

micro data_origin_revision(origin: DataOrigin) -> DataRevision {
    return origin.revision
}

# 范围之外不提供“猜测当前修订”的入口。调用方必须同时持有所属修订并显式验证。
micro data_origin_is_current(origin: DataOrigin, revision: DataRevision) -> bool {
    if origin.revision.generation != revision.generation {
        return false
    }
    return data_source_identity_equal(origin.revision.source, revision.source)
}