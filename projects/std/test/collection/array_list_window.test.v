namespace std.collection.test;

using std.collection.{ArrayList, ArrayView};
using std.types::{panic};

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