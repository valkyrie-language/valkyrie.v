namespace std.collection;

using std.collection;
using std.memory.{Storage};

# Construction cursor only. Published arrays and windows retain the storage,
# never the cursor. A stored None is a complete element like any other T.
class ArrayStorage<T> {
    _storage: Storage<T>
    _written: usize
}

imply ArrayStorage<T> {
    micro with_capacity(capacity: usize): Self {
        return Self { _storage: Storage::reserve_slots(capacity, false), _written: 0 }
    }

    micro capacity(self): usize { return self._storage.capacity() }
    micro initialized(self): usize { return self._written }

    micro initialize(mut self, value: T): unit {
        if self._written >= self.capacity() { std::types::panic("Array builder is full") }
        self._storage.write_slot(self._written, value)
        self._written = self._written + 1
    }

    micro set(mut self, offset: usize, value: T): unit {
        if offset >= self._written { std::types::panic("Uninitialized array element") }
        self._storage.write_slot(offset, value)
    }

    micro get(self, offset: usize): Option<T> {
        if offset >= self.initialized() {
            return None
        }
        return Some(self.read_initialized(offset))
    }

    micro read_initialized(self, offset: usize): T {
        if offset >= self._written { std::types::panic("Uninitialized array element") }
        return self._storage.read_slot(offset)
    }

    micro place(mut self, offset: usize, value: T): unit {
        if offset == self.initialized() {
            self.initialize(value)
            return
        }
        self.set(offset, value)
    }

    micro finalize(self): [T] {
        if self._written != self.capacity() { std::types::panic("Incomplete array") }
        return Array::<T> { _storage: self._storage }
    }

    micro window(self, count: usize): ArrayView<T> {
        if count > self._written { std::types::panic("Array window outside written range") }
        return ArrayView::<T> { _storage: self._storage, _offset: 0, _length: count }
    }
}
