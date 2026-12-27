namespace std.adaptor.clr.collection;

# `std.collection.array` 合同经 `System.Array` 正式导入实现。

private micro checked_array_index(index: usize) -> i32 {
    if index > 2147483647 { std::types::panic("array index exceeds platform limit") }
    return index as i32
}

[host_provider(std::collection::array::length)]
private micro array_host_length<T>(array: [T]): usize {
    return __array_clr_length::<T>(array) as usize
}

[host_provider(std::collection::array::get)]
private micro array_host_get<T>(array: [T], index: usize): T {
    return __array_clr_get::<T>(array, checked_array_index(index))
}

[host_provider(std::collection::array::set)]
private micro array_host_set<T>(array: [T], index: usize, value: T): unit {
    __array_clr_set::<T>(array, value, checked_array_index(index))
}

[clr("System.Runtime", "System.Array", "get_Length"), pure]
private micro __array_clr_length<T>(array: [T]): i32

[clr("System.Runtime", "System.Array", "GetValue"), pure]
private micro __array_clr_get<T>(array: [T], index: i32): T

[clr("System.Runtime", "System.Array", "SetValue")]
private micro __array_clr_set<T>(array: [T], value: T, index: i32): unit
