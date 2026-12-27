namespace std.adaptor.jvm.collection;

# `std.collection.array` 合同经 `java.lang.reflect.Array` 正式导入实现。

private micro checked_array_index(index: usize) -> i32 {
    if index > 2147483647 { std::types::panic("array index exceeds platform limit") }
    return index as i32
}

[host_provider(std::collection::array::length)]
private micro array_host_length<T>(array: [T]): usize {
    return __array_jvm_length::<T>(array) as usize
}

[host_provider(std::collection::array::get)]
private micro array_host_get<T>(array: [T], index: usize): T {
    return __array_jvm_get::<T>(array, checked_array_index(index))
}

[host_provider(std::collection::array::set)]
private micro array_host_set<T>(array: [T], index: usize, value: T): unit {
    __array_jvm_set::<T>(array, checked_array_index(index), value)
}

[jvm("java.lang.reflect.Array", "getLength"), pure]
private micro __array_jvm_length<T>(array: [T]): i32

[jvm("java.lang.reflect.Array", "get"), pure]
private micro __array_jvm_get<T>(array: [T], index: i32): T

[jvm("java.lang.reflect.Array", "set")]
private micro __array_jvm_set<T>(array: [T], index: i32, value: T): unit
