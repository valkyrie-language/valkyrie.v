namespace std.operator.test;

using std.operator.{reference_equal};

class IdentityCell { value: i64 }
structure IdentityPair { left: IdentityCell, right: IdentityCell }

private micro pass_reference(cell: IdentityCell) -> IdentityCell { return cell }

# Both objects stay live across the call. Moving a reference through a field
# and a return value must preserve the original object, not the storage slot.
micro reference_equal_probe(value: i64) -> i64 {
    let first: IdentityCell = IdentityCell { value: value }
    let pair: IdentityPair = IdentityPair { left: first, right: IdentityCell { value: value } }
    let other: IdentityCell = pass_reference(pair.right)
    let alias: IdentityCell = pass_reference(pair.left)
    if reference_equal(first, other) { return -1 }
    if reference_equal(other, alias) { return -2 }
    if reference_equal(alias, first) {
        if reference_equal(pair.right, other) { return 42 }
    }
    return -3
}

[test]
micro test_reference_equal() {
    if reference_equal_probe(17) != 42 {
        panic("object identity changed or distinct allocations were conflated")
    }
}
