namespace std.collection;

using std.collection;

# ArrayView: a zero-copy window retaining the object that owns its elements.
#
# 语义：
# - 视图覆盖创建时刻源数组的 `[offset, offset + length)` 区间；元素不复制，
#   头部（基址与区间描述）按值共享底层存储。
# - 视图与源在源未重分配时互通读写；源随后扩容重分配时，视图仍指向旧存储
#   （旧存储由 GC 保活），看不到新内容——视图是「创建时刻的窗口」，不是活绑定。
# - 本类型只承载不变语义面（计数 + 索引访问）；扩容、追加等可变语义归 `ArrayList`。
unite ArrayViewSource<T> {
    ArrayViewArray { array: [T] },
    ArrayViewStorage { storage: ArrayStorage<T> },
}

structure ArrayView<T> {
    _source: ArrayViewSource<T>
    _offset: usize
    _length: usize
}

# 全窗视图：覆盖 `source` 的全部元素。
micro array_view<T>(source: [T]) -> ArrayView<T> {
    return array_view(source, 0, source.length())
}

# 区间窗口：覆盖 `source` 的 `[offset, offset + count)`。
# `offset + count` 超出源长度时结构化失败，不截断、不钳制。
micro array_view<T>(source: [T], offset: usize, count: usize) -> ArrayView<T> {
    let size: usize = source.length
    if offset > size || count > size - offset {
        std::types::panic("array_view 越界：窗口超出源数组范围")
    }

    let retained: ArrayViewSource<T> = ArrayViewArray { array: source }
    return ArrayView { _source: retained, _offset: offset, _length: count }
}

micro array_storage_view<T>(source: ArrayStorage<T>, count: usize) -> ArrayView<T> {
    if count > source.initialized() {
        std::types::panic("ArrayStorage window: outside initialized prefix")
    }
    let retained: ArrayViewSource<T> = ArrayViewStorage { storage: source }
    return ArrayView { _source: retained, _offset: 0, _length: count }
}

imply ArrayView<T> {
    # 窗口长度（元素个数）。
    micro length(self): usize {
        return self._length
    }

    micro is_empty(self): bool {
        return self._length == 0
    }

    micro suffix_view(self, offset: usize): Self {
        if offset > self._length {
            std::types::panic("ArrayView suffix: outside window")
        }
        return ArrayView { _source: self._source, _offset: self._offset + offset, _length: self._length - offset }
    }
}

# 0 基索引读写合同：与 `std::operator::Cardinal` 同语义，索引按窗口计数；
# 写经窗口落到底层存储（写穿），越界结构化失败。
imply ArrayView<T>: std::operator::Cardinal {
    type Element = T;
    type Index = usize;

    suffix `⁅ ⁆`(self, offset: usize): T {
        if offset >= self._length {
            std::types::panic("Cardinal ⁅ ⁆ 越界：offset 超出窗口元素个数")
        }

        let index: usize = self._offset + offset
        match self._source {
            case ArrayViewArray { array }: return array⁅index⁆
            case ArrayViewStorage { storage }: return storage.read_initialized(index)
        }
    }

    suffix `⁅ ⁆=`(mut self, offset: usize, value: T): unit {
        if offset >= self._length {
            std::types::panic("Cardinal ⁅ ⁆= 越界：offset 超出窗口元素个数")
        }

        let index: usize = self._offset + offset
        match self._source {
            case ArrayViewArray { array }: array⁅index⁆ = value
            case ArrayViewStorage { storage }: storage.set(index, value)
        }
    }

    micro get_cardinal(self, offset: usize): T {
        return self⁅offset⁆
    }

    micro set_cardinal(mut self, offset: usize, value: T): unit {
        self⁅offset⁆ = value
    }
}
