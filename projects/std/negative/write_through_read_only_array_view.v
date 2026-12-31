namespace std.negative;

using std.collection.{ArrayList, ArrayView};

micro get_window(list: ArrayList<i64>) -> ArrayView<i64> {
    return list.view().suffix_view(0)
}

# A mutable local may replace the view value. It cannot grant write access
# to the storage of a view obtained through a read-only receiver.
[export]
micro write_through_read_only_array_view() -> i64 {
    let mut list: ArrayList<i64> = ArrayList::new(1)
    list.push(19)
    let mut window: ArrayView<i64> = get_window(list)
    window⁅0⁆ = 27
    return list⁅0⁆
}
