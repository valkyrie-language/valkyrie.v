namespace std.collection;

using std.collection;
using std.collection.array_storage.{allocate_storage, storage_capacity, initialized_length, append_initialized, read_initialized_slot, overwrite_initialized_slot, publish_array};

# A reference to capacity storage. Only its initialized prefix contains T values.
[opaque]
class ArrayStorage<T> { }

imply ArrayStorage<T> {
    micro with_capacity(capacity: usize): Self {
        return allocate_storage::<T>(capacity)
    }

    micro capacity(self): usize {
        return storage_capacity(self)
    }

    micro initialized(self): usize {
        return initialized_length(self)
    }

    # The implementation publishes the value and its tracing frontier together.
    micro initialize(mut self, value: T): unit {
        append_initialized(self, value)
    }

    micro set(mut self, offset: usize, value: T): unit {
        overwrite_initialized_slot(self, offset, value)
    }

    micro get(self, offset: usize): Option<T> {
        if offset >= self.initialized() {
            return None
        }
        return Some(self.read_initialized(offset))
    }

    micro read_initialized(self, offset: usize): T {
        return read_initialized_slot(self, offset)
    }

    micro place(mut self, offset: usize, value: T): unit {
        if offset == self.initialized() {
            self.initialize(value)
            return
        }
        self.set(offset, value)
    }

    micro copy_initialized_prefix(self, count: usize, mut destination: Self) -> unit {
        if count > self.initialized() || count > destination.capacity() || destination.initialized() != 0 {
            std::types::panic("ArrayStorage copy: invalid source range or destination frontier")
        }
        let mut index: usize = 0
        while index < count {
            destination.initialize(self.read_initialized(index))
            index = index + 1
        }
    }

    micro finalize(self): [T] {
        return publish_array(self)
    }

    micro window(self, count: usize): ArrayView<T> {
        return array_storage_view(self, count)
    }
}
