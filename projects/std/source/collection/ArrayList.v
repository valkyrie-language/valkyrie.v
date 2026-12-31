namespace std.collection;

using std.collection;

using std.memory.{Storage, copy_byte_storage_into, copy_byte_storage_range};

# Only _length publishes elements. A window retains the storage it saw at
# construction, independently of later changes to the list or its capacity.
class ArrayList<T> {
    _storage: Storage<T>
    _length: usize
}

# Append the initialized source as a batch. Arrays own independent storage
# from lists; a previously published list window continues to own its block.
micro append_byte_array(mut list: ArrayList<u8>, source: [u8]) -> unit {
    let count: usize = source.length()
    if count == 0 { return }
    let size: usize = list._length
    let required: usize = size + count
    if required < size { std::types::panic("List capacity overflow") }
    let input: Storage<u8> = source._storage
    let mut current: Storage<u8> = list._storage
    let capacity: usize = list.capacity()
    if required > capacity {
        let doubled: usize = capacity * 2
        let mut next: usize = required
        if doubled > capacity && doubled > required { next = doubled }
        let mut grown: Storage<u8> = Storage::reserve_slots(next, false)
        copy_byte_storage_into(grown, 0, current, 0, size)
        copy_byte_storage_into(grown, size, input, 0, count)
        list._storage = grown
    }
    else {
        copy_byte_storage_into(current, size, input, 0, count)
    }
    list._length = required
}

# Copy only the published prefix. The result and the list have independent
# storage, just as for ArrayList.to_array.
micro copy_byte_list(list: ArrayList<u8>) -> [u8] {
    return Array::<u8> { _storage: copy_byte_storage_range(list._storage, 0, list._length) }
}

imply ArrayList<T> {
    micro new(capacity: usize): Self {
        return Self { _storage: Storage::reserve_slots(capacity, true), _length: 0 }
    }

    micro new_unchecked(capacity: usize): Self {
        return Self { _storage: Storage::reserve_slots(capacity, false), _length: 0 }
    }

    # 拼接：返回新列表，元素按 `self` 后 `other` 的顺序复制，两端均不被改写。
    infix `++`(self, other: ArrayList<T>): ArrayList<T> {
        let left: usize = self._length
        let right: usize = other._length
        if left + right < left { std::types::panic("List concatenation overflow") }
        let mut merged: ArrayList<T> = ArrayList::new(left + right)
        let mut index: usize = 0
        while index < left {
            merged.push(self._storage.read_slot(index))
            index = index + 1
        }

        let mut offset: usize = 0
        while offset < right {
            merged.push(other._storage.read_slot(offset))
            offset = offset + 1
        }

        return merged
    }

    # 容量（存储槽位总数）。
    micro capacity(self): usize {
        return self._storage.capacity()
    }

    # 原地追加：容量内前沿落子，满时倍增扩容。O(1) 摊还。
    micro push(mut self, value: T): unit {
        if self._length >= self._storage.capacity() {
            self.reserve_grow()
        }

        let size: usize = self._length
        self._storage.initialize_slot(size, value)
        self._length = size + 1
    }

    # 扩容到至少 `self._length + additional` 的容量（只增不减；已满足时不动）。
    micro reserve(mut self, additional: usize): unit {
        let required: usize = self._length + additional
        if required < self._length { std::types::panic("List capacity overflow") }
        if required <= self._storage.capacity() {
            return
        }

        self.grow_to(required)
    }

    # 清空逻辑内容，保留存储（后续 push 复用既有容量）。
    micro clear(mut self): unit {
        self.truncate(0)
    }

    # Keep the requested prefix; never expose a slot past the logical length.
    micro truncate(mut self, length: usize): unit {
        if length < self._length {
            self._length = length
        }
    }

    micro pop(mut self): Option<T> {
        let size: usize = self._length
        if size == 0 {
            return None
        }

        let removed: T = self._storage.read_slot(size - 1)
        self.truncate(size - 1)
        return Some(removed)
    }

    # 序数 1 基插入：`ordinal == 1` 即插到最前。越界（`ordinal == 0` 或
    # `ordinal > length + 1`）为无操作。
    micro insert(mut self, ordinal: usize, value: T): unit {
        let size: usize = self._length
        if ordinal == 0 || ordinal - 1 > size {
            return
        }

        if size >= self._storage.capacity() {
            self.reserve_grow()
        }

        let offset: usize = ordinal - 1
        if offset == size {
            self._storage.initialize_slot(size, value)
            self._length = size + 1
            return
        }

        # Keep the former tail as a value while shifting the visible slots.
        # Reads may materialize values. Keep the size and published range
        # unchanged until those reads complete and the new tail is ready.
        let last: T = self._storage.read_slot(size - 1)
        let mut cursor: usize = size - 1
        while cursor >= ordinal {
            let moved: T = self._storage.read_slot(cursor - 1)
            self._storage.replace_slot(cursor, moved)
            cursor = cursor - 1
        }

        self._storage.replace_slot(offset, value)
        self._storage.initialize_slot(size, last)
        self._length = size + 1
    }

    # 序数 1 基移除：返回被移除元素，后续元素左移一格。越界返回 `None`。
    micro remove(mut self, ordinal: usize): Option<T> {
        let size: usize = self._length
        if ordinal == 0 || ordinal > size {
            return None
        }

        let removed: T = self._storage.read_slot(ordinal - 1)
        let mut cursor: usize = ordinal - 1
        while cursor < size - 1 {
            let moved: T = self._storage.read_slot(cursor + 1)
            self._storage.replace_slot(cursor, moved)
            cursor = cursor + 1
        }

        self.truncate(size - 1)
        return Some(removed)
    }

    micro length(self): usize {
        return self._length
    }

    micro is_empty(self): bool {
        return self._length == 0
    }

    micro first(self): Option<T> {
        return self.get(1)
    }

    micro last(self): Option<T> {
        let size: usize = self._length
        if size == 0 {
            return None
        }

        return self.get(size as isize)
    }

    # 原地反序：首尾成对交换，O(n/2)。空表不进入循环；单元素自换一次为无操作。
    # 只改逻辑区 `[0, _length)`，容量余量不参与。
    micro reverse(mut self): unit {
        let mut left: usize = 0
        let mut right: usize = self._length
        while left < right {
            right = right - 1
            let kept: T = self._storage.read_slot(left)
            let other: T = self._storage.read_slot(right)
            self._storage.replace_slot(left, other)
            self._storage.replace_slot(right, kept)
            left = left + 1
        }
    }

    # 集合族统一的回调式遍历 API；与 `IntoIterator`/`for-in` 是两件事：
    # 这里只按现有 `loop` 协议遍历本列表，不新增遍历协议，也不改变迭代顺序。
    micro iter(self, f: micro(T) -> unit) -> unit {
        loop item in self {
            f(item)
        }
    }

    # 下标 `[ ]` 即裸值读取，1 基序数，越界结构化失败。
    micro at(self, ordinal: usize): T {
        # 与 `get` 同口径：1 基序数，越界结构化失败（位置缺失在调用点不可恢复）。
        return self[ordinal as isize]
    }

    micro contains(self, value: T): bool
        where T: Equal
    {
        let mut index: usize = 0
        while index < self._length {
            if self._storage.read_slot(index) == value {
                return true
            }

            index = index + 1
        }

        return false
    }

    # 零拷贝视图：逻辑内容的只读窗口（`[0, length)`）。
    # 视图与列表共享底层存储；本列表随后扩容重分配时，旧视图仍指向旧存储。
    micro view(self): ArrayView<T> {
        return ArrayView::<T> { _storage: self._storage, _offset: 0, _length: self._length }
    }

    # 冻结为定长 `[T]`：按逻辑长度精确取得容量载体并逐项显式初始化后终局化。
    # 这是显式的最终化拷贝（一次性），与逐 push 复制整表无关。
    micro to_array(self): [T] {
        let mut copied: Storage<T> = Storage::reserve_slots(self._length, false)
        self.initialize_copy(copied)
        return Array::<T> { _storage: copied }
    }

    # 倍增扩容：空载体从 4 起步，否则翻倍；`required` 之下不够时直接取 `required`。
    micro reserve_grow(mut self): unit {
        let capacity: usize = self._storage.capacity()
        let required: usize = self._length + 1
        if required == 0 { std::types::panic("List capacity overflow") }
        let mut next: usize = capacity * 2
        if capacity == 0 {
            next = 4
        }
        if next < required {
            next = required
        }
        self.grow_to(next)
    }

    private micro initialize_copy(self, mut destination: Storage<T>): unit {
        if self._length > destination.capacity() { std::types::panic("List copy exceeds capacity") }
        let mut i: usize = 0
        while i < self._length {
            destination.initialize_slot(i, self._storage.read_slot(i))
            i = i + 1
        }
    }

    micro grow_to(mut self, next: usize): unit {
        if next <= self.capacity() { return }
        let mut grown: Storage<T> = Storage::reserve_slots(next, true)
        self.initialize_copy(grown)
        self._storage = grown
    }
}

# 0 基索引读写合同：`⁅ ⁆` / `⁅ ⁆=` 与同源的 `get_cardinal` / `set_cardinal`；
# 序数语义（1 基）由 `Ordinal` 委托本合同实现。计数由 `length` 承担。
# 读写都只对逻辑长度（`[0, _length)`）开放，容量余量不对索引暴露。
imply ArrayList<T>: std::operator::Cardinal {
    type Element = T;
    type Index = usize;

    # 0 基索引自动取值；越界结构化失败（合同语义见 `std::operator::Cardinal`）。
    suffix `⁅ ⁆`(self, offset: usize): T {
        if offset >= self._length {
            std::types::panic("Cardinal ⁅ ⁆ 越界：offset 超出元素个数")
        }

        return self._storage.read_slot(offset)
    }

    # 0 基索引写入，只改元素不改元素个数；越界结构化失败，不许静默丢弃写入。
    suffix `⁅ ⁆=`(mut self, offset: usize, value: T): unit {
        if offset >= self._length {
            std::types::panic("Cardinal ⁅ ⁆= 越界：offset 超出元素个数")
        }

        self._storage.replace_slot(offset, value)
    }

    # 与 `⁅ ⁆` 同源：命名方法形态，互为委托，不维护第二套索引访问逻辑。
    micro get_cardinal(self, offset: usize): T {
        return self⁅offset⁆
    }

    # 与 `⁅ ⁆=` 同源：命名方法形态，互为委托。
    micro set_cardinal(mut self, offset: usize, value: T): unit {
        self⁅offset⁆ = value
    }
}

# 1 基序数读写合同：算子 `[ ]` / `[ ]=` 与同源的命名 `get` / `set` 全部由本 impl 提供。
# 主访问返回裸 `T`，越界结构化失败；可恢复形态走 `get`（越界返回 `None`）。
# `Index` 取 `isize`：负数落入越界判定。实际访问一律落到 `Cardinal`
# （0 基偏移 `ordinal - 1`），本 impl 不重复存储访问逻辑。
# 类型自有 `usize` glue 方法 `at` 保留在固有 impl，同源委托算子。
imply ArrayList<T>: std::operator::Ordinal {
    type Index = isize;
    type Element = T;

    # 序数 1 基，裸值读取；越界结构化失败。
    suffix `[ ]`(self, ordinal: isize): T {
        if ordinal < 1 || ordinal > self._length as isize {
            std::types::panic("Ordinal [ ] 越界：序数超出 [1, 元素个数]")
        }

        return self.get_cardinal((ordinal - 1) as usize)
    }

    # 越界写结构化失败，不许静默丢弃写入。
    suffix `[ ]=`(mut self, ordinal: isize, value: T): unit {
        if ordinal < 1 || ordinal > self._length as isize {
            std::types::panic("Ordinal [ ]= 越界：序数超出 [1, 元素个数]")
        }

        self.set_cardinal((ordinal - 1) as usize, value)
    }

    # 命名读路径：可恢复形态，越界返回 `None`（位置缺失由调用方处理）。
    micro get(self, ordinal: isize): Option<T> {
        if ordinal < 1 || ordinal > self._length as isize {
            return None
        }

        return Some(self.get_cardinal((ordinal - 1) as usize))
    }

    # 与 `[ ]=` 同源：命名方法形态，互为委托。
    micro set(mut self, ordinal: isize, value: T): unit {
        self[ordinal] = value
    }
}

imply ArrayList<T>: LiteralSequence<T> {
    micro with_length(n: usize): Self {
        return Self::new(n)
    }

    micro append(mut self, value: T): unit {
        self.push(value)
    }
}

structure ArrayListIterator<T> {
    _list: ArrayList<T>
    _index: usize
}

imply ArrayList<T>: std::iterator::IntoIterator {
    type Item = T;
    type Iter = ArrayListIterator<T>;

    micro into_iterator(self): ArrayListIterator<T> {
        return ArrayListIterator {
            _list: self,
            _index: 0,
        }
    }
}

imply ArrayList<T>: std::iterator::FromIterator {
    type Item = T;

    micro from_iterator<I>(iter: I) -> Self
        where I: std::iterator::Iterator<Item = T>
    {
        let mut result: Self = Self::new(0)
        while true {
            let item: Option<T> = iter.next()
            if item.is_none() {
                break
            }

            result.push(item.unwrap())
        }

        return result
    }
}

imply ArrayListIterator<T>: std::iterator::Iterator {
    type Item = T;

    micro next(mut self): Option<T> {
        if self._index >= self._list.length() {
            return None
        }

        let value: T = self._list.get((self._index + 1) as isize).unwrap()
        self._index = self._index + 1
        return Some(value)
    }

    # 幂等观察：迭代器持有列表副本，逻辑长度在迭代期间只读——纯计算直接判定，
    # 不触碰元素、不推进游标，重复调用答案不变。
    micro has_next(mut self): bool {
        return self._index < self._list.length()
    }
}
