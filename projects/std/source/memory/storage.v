namespace std.memory;

using std.memory;

# A borrowed block is kept alive by the enclosing execution scope. It has no
# individual release operation and cannot be transferred across that scope.
[host_contract]
private micro borrow_storage(bytes: usize, alignment: usize, zeroed: bool) -> ◆u8

[host_contract]
private micro offset_bytes(base: ◆u8, offset: usize) -> ◆u8

[host_contract]
private micro transfer_bytes(destination: ◆u8, source: ◇u8, count: usize) -> unit

# The source must remain readable for the complete count during the copy.
# The result has independent storage; its lifetime never depends on source.
[unsafe]
micro copy_byte_storage(source: ◇u8, count: usize) -> Storage<u8> {
    let block: Storage<u8> = Storage::reserve_slots(count, false)
    if count != 0 { transfer_bytes(block._base, source, count) }
    return block
}

# The caller proves that the selected source range is initialized. Keep the
# source holder in this operation; a data pointer alone does not own the bytes.
[unsafe]
micro copy_byte_storage_range(source: Storage<u8>, start: usize, count: usize) -> Storage<u8> {
    let capacity: usize = source.capacity()
    if start > capacity || count > capacity - start { std::types::panic("Storage copy outside capacity") }
    let mut block: Storage<u8> = Storage::reserve_slots(count, false)
    copy_byte_storage_into(block, 0, source, start, count)
    return block
}

# The caller owns the destination range and proves the source range is
# initialized. The two ranges must not overlap. Empty ranges never form an
# address, and neither pointer escapes the operation.
[unsafe]
micro copy_byte_storage_into(mut destination: Storage<u8>, offset: usize, source: Storage<u8>, start: usize, count: usize) -> unit {
    let source_capacity: usize = source.capacity()
    let destination_capacity: usize = destination.capacity()
    if start > source_capacity || count > source_capacity - start { std::types::panic("Storage copy outside source capacity") }
    if offset > destination_capacity || count > destination_capacity - offset { std::types::panic("Storage copy outside destination capacity") }
    if count != 0 {
        let from: ◇u8 = offset_bytes(source._base, start) as ◇u8
        let to: ◆u8 = offset_bytes(destination._base, offset)
        transfer_bytes(to, from, count)
    }
}

# Only the collection that publishes a range knows which elements are valid.
# Never infer an initialized prefix from capacity or from zeroed bytes.
class Storage<T> {
    _base: ◆u8
    _capacity: usize
    _stride: usize
    _alignment: usize
}

# A read-only grant for an initialized range. Retaining it also retains the
# allocation, independently of the source collection's visible range.
structure StorageWindow<T> {
    _owner: Storage<T>
    _start: usize
    _count: usize
}

imply StorageWindow<T> {
    micro length(self) -> usize { return self._count }

    micro suffix(self, offset: usize) -> Self {
        if offset > self._count { std::types::panic("Storage suffix outside window") }
        return Self { _owner: self._owner, _start: self._start + offset, _count: self._count - offset }
    }

    micro read(self, offset: usize) -> T {
        if offset >= self._count { std::types::panic("Storage read outside window") }
        return self._owner.read_slot(self._start + offset)
    }
}

imply Storage<T> {
    [unsafe]
    micro base_address(self) -> ◇u8 { return self._base as ◇u8 }

    micro reserve_slots(count: usize, zeroed: bool) -> Self {
        let layout: Layout = storage_layout::<T>()
        if !layout.is_valid() || layout.bytes == 0 { std::types::panic("Invalid element layout") }
        let limit: usize = 0_usize - 1_usize
        if !layout.fits_elements(count, limit) { std::types::panic("Storage size overflow") }
        let mask: usize = layout.alignment - 1
        let stride: usize = (layout.bytes + mask) & (limit - mask)
        let mut base: ◆u8 = 0_usize as ◆u8
        if count != 0 {
            base = borrow_storage(count * stride, layout.alignment, zeroed)
            if (base as usize) == 0 { std::types::panic("Cannot allocate storage") }
        }
        return Self { _base: base, _capacity: count, _stride: stride, _alignment: layout.alignment }
    }

    micro capacity(self) -> usize { return self._capacity }

    # The caller proves the complete range is initialized. Capacity alone
    # cannot grant that proof. The window cannot extend its own extent.
    [unsafe]
    micro retain_window(self, start: usize, count: usize) -> StorageWindow<T> {
        if start > self._capacity || count > self._capacity - start {
            std::types::panic("Storage window outside capacity")
        }
        return StorageWindow::<T> { _owner: self, _start: start, _count: count }
    }

    # Callers must prove the slot has been initialized and is still visible.
    [unsafe]
    micro read_slot(self, offset: usize) -> T {
        if offset >= self._capacity { std::types::panic("Storage read outside capacity") }
        let address: ◇T = offset_bytes(self._base, offset * self._stride) as ◇T
        return address.◇
    }

    # The collection owns publication. Initializing its next slot does not
    # grant access to any other slot or change an existing window's extent.
    [unsafe]
    micro initialize_slot(mut self, offset: usize, value: T) -> unit {
        self.store_slot(offset, value)
    }

    # The caller proves that its own window already exposes this slot.
    [unsafe]
    micro replace_slot(mut self, offset: usize, value: T) -> unit {
        self.store_slot(offset, value)
    }

    [unsafe]
    private micro store_slot(mut self, offset: usize, value: T) -> unit {
        if offset >= self._capacity { std::types::panic("Storage write outside capacity") }
        let address: ◆T = offset_bytes(self._base, offset * self._stride) as ◆T
        address.◆ = value
    }
}
