namespace std.collection.test;

using std.collection.{ArrayList, ArrayView};
using std.types::{panic};

[test]
micro `list window stays with the previous storage after growth`() {
    let mut list: ArrayList<i64> = ArrayList::new(1)
    list.push(13)
    let window: ArrayView<i64> = list.view()
    list⁅0⁆ = 19
    if window⁅0⁆ != 19 { panic("window must share writes before growth") }
    list.push(23)
    list⁅0⁆ = 29
    if window⁅0⁆ != 19 || window.length() != 1 { panic("growth changed the old window") }
    if list⁅0⁆ != 29 || list⁅1⁆ != 23 { panic("old window must retain the old allocation") }
}

[test]
micro `old suffix follows refills only while it shares the allocation`() {
    let mut list: ArrayList<i64> = ArrayList::new(3)
    list.push(11)
    list.push(22)
    list.push(33)
    let window: ArrayView<i64> = list.view().suffix_view(1).suffix_view(1)
    list.clear()
    list.push(101)
    list.push(102)
    if window.length() != 1 || window⁅0⁆ != 33 { panic("prefix refill changed the retained suffix") }
    list.push(103)
    if window⁅0⁆ != 103 { panic("full refill did not update the shared slot") }
    list.push(104)
    list⁅2⁆ = 105
    if window⁅0⁆ != 103 || list⁅2⁆ != 105 { panic("growth retargeted the window") }
    if !window.suffix_view(1).is_empty() { panic("suffix at end should be empty") }
}

[test]
micro `list insertion publishes only the new tail and truncation preserves old windows`() {
    let mut list: ArrayList<i64> = ArrayList::new(4)
    list.insert(1, 10)
    list.insert(2, 30)
    let window: ArrayView<i64> = list.view().suffix_view(1)
    list.insert(2, 20)
    list.insert(1, 5)
    if list.length() != 4 || list⁅0⁆ != 5 || list⁅1⁆ != 10 || list⁅2⁆ != 20 || list⁅3⁆ != 30 {
        panic("insertion lost or duplicated an element")
    }
    if window.length() != 1 || window⁅0⁆ != 10 {
        panic("in-place insertion did not update the shared slot")
    }
    if list.remove(1).unwrap() != 5 || list.pop().unwrap() != 30 {
        panic("removal returned the wrong element")
    }
    let copy: [i64] = list.to_array()
    list.clear()
    list.reserve(9)
    list.push(99)
    if list.length() != 1 || list⁅0⁆ != 99 || window⁅0⁆ != 20 {
        panic("clearing and replacing the storage invalidated an old window")
    }
    if copy.length() != 2 || copy⁅0⁆ != 10 || copy⁅1⁆ != 20 {
        panic("to_array did not preserve the independent copy")
    }
}
