namespace std.collection;

using std.collection;
using std.memory.{StorageWindow};

# A window retains the initialized range it was created from. Changes to
# that range in the same allocation are visible through this read-only view.
# A subsequent resize does not retarget the view.
structure ArrayView<T> {
    _window: StorageWindow<T>
}

micro array_view<T>(source: [T]) -> ArrayView<T> {
    return array_view(source, 0, source.length())
}

micro array_view<T>(source: [T], offset: usize, count: usize) -> ArrayView<T> {
    let size: usize = source.length()
    if offset > size || count > size - offset {
        std::types::panic("Array view outside source range")
    }
    return ArrayView::<T> { _window: source._storage.retain_window(offset, count) }
}

imply ArrayView<T> {
    micro length(self) -> usize { return self._window.length() }

    micro is_empty(self) -> bool { return self.length() == 0 }

    micro suffix_view(self, offset: usize) -> Self {
        return Self { _window: self._window.suffix(offset) }
    }

    suffix `⁅ ⁆`(self, offset: usize) -> T {
        return self._window.read(offset)
    }

    micro get_cardinal(self, offset: usize) -> T { return self⁅offset⁆ }
}
