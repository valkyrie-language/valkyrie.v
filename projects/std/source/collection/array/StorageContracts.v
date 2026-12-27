namespace std.collection.array_storage;

using std.collection.{ArrayStorage};

# Allocation starts with an empty initialized prefix, including zero capacity.
[host_contract]
micro allocate_storage<T>(capacity: usize): ArrayStorage<T>

[host_contract]
micro storage_capacity<T>(storage: ArrayStorage<T>): usize

[host_contract]
micro initialized_length<T>(storage: ArrayStorage<T>): usize

# Append exactly at the current frontier. Reject a full object; before any
# safepoint the new value and its trace range must both be published.
[host_contract]
micro append_initialized<T>(mut storage: ArrayStorage<T>, value: T): unit

# Reads and overwrites reject offsets outside the initialized prefix.
[host_contract]
micro read_initialized_slot<T>(storage: ArrayStorage<T>, offset: usize): T

[host_contract]
micro overwrite_initialized_slot<T>(mut storage: ArrayStorage<T>, offset: usize, value: T): unit

# Only a fully initialized object can expose a fixed-length array. The array
# and any existing windows share the element storage and preserve its lifetime.
[host_contract]
micro publish_array<T>(storage: ArrayStorage<T>): [T]
