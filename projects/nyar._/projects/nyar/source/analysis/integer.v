namespace nyar.analysis.integer;

using nyar.analysis.integer;
using std.types.{Option, Some, None};

# The width describes a value domain, never an ABI or a machine register.
structure IntegerDomain {
    width: usize
    signed: bool
}

micro signed(width: usize) -> Option<IntegerDomain> {
    if width == 0 { return None }
    return Some(IntegerDomain { width: width, signed: true })
}

micro unsigned(width: usize) -> Option<IntegerDomain> {
    if width == 0 { return None }
    return Some(IntegerDomain { width: width, signed: false })
}
