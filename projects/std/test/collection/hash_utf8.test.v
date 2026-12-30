namespace std.collection.test;

using std.collection.{hash_utf8};
using std.types.{panic};

[test]
micro `hash text using Unicode scalar values`() {
    if hash_utf8("") != 0_usize || hash_utf8("abc") != 96354_usize {
        panic("unexpected empty or ASCII text hash")
    }
    # Code points 65, 233, 20013, 129517, 90, in that order.
    if hash_utf8("Aé中🧭Z") != 90217778_usize {
        panic("Unicode text hash must count each scalar exactly once")
    }
}
