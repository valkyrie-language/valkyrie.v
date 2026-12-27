namespace std.collection.test;

using std.collection.{ArrayStorage, ArrayList, ArrayView};
using std.types.{Option, Some, None, panic};

[test]
micro `initialized None is an element and publication shares its storage`() {
    let mut storage: ArrayStorage<Option<i64>> = ArrayStorage::with_capacity(2)
    if storage.capacity() != 2 || storage.initialized() != 0 || storage.get(0).is_some() {
        panic("new capacity already contains an element")
    }
    let absent: Option<i64> = None
    storage.initialize(absent)
    if storage.initialized() != 1 || storage.get(0).is_none() || storage.get(0).unwrap().is_some() || storage.get(1).is_some() {
        panic("initialized None was confused with uninitialized capacity")
    }

    let mut window: ArrayView<Option<i64>> = storage.window(1)
    storage.initialize(Some(11_i64))
    let mut array: [Option<i64>] = storage.finalize()
    window⁅0⁆ = Some(42_i64)
    if array.length() != 2 || array⁅0⁆.unwrap() != 42 || array⁅1⁆.unwrap() != 11 {
        panic("publishing storage changed window aliasing")
    }
    array⁅0⁆ = absent
    if window⁅0⁆.is_some() || window.length() != 1 {
        panic("fixed array writes must remain visible in the original window")
    }
}

[test]
micro `list window stays with the previous storage after growth`() {
    let mut list: ArrayList<i64> = ArrayList::new(1)
    list.push(13)
    let mut window: ArrayView<i64> = list.view()
    list⁅0⁆ = 19
    if window⁅0⁆ != 19 { panic("window must share writes before growth") }
    list.push(23)
    list⁅0⁆ = 29
    if window⁅0⁆ != 19 || window.length() != 1 { panic("growth changed the old window") }
    window⁅0⁆ = 31
    if list⁅0⁆ != 29 || list⁅1⁆ != 23 { panic("old window must retain the old allocation") }
}
