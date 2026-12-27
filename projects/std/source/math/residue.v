namespace std.math;

using std.primitive.{i64, u64, bool};

# Residues modulo 2^64. The bit pattern is independent of signed interpretation.
[c("residue.lib", "residue_sum")]
micro residue_sum(left: u64, right: u64): u64

[c("residue.lib", "residue_equal")]
micro residue_equal(left: u64, right: u64): bool

[c("residue.lib", "residue_precedes_signed")]
micro residue_precedes_signed(left: i64, right: i64): bool

[c("residue.lib", "residue_precedes_unsigned")]
micro residue_precedes_unsigned(left: u64, right: u64): bool

[c("residue.lib", "residue_difference")]
micro residue_difference(left: u64, right: u64): u64

[c("residue.lib", "residue_product")]
micro residue_product(left: u64, right: u64): u64

[c("residue.lib", "residue_intersection")]
micro residue_intersection(left: u64, right: u64): u64

[c("residue.lib", "residue_union")]
micro residue_union(left: u64, right: u64): u64

[c("residue.lib", "residue_symmetric_difference")]
micro residue_symmetric_difference(left: u64, right: u64): u64

# Win64 passes the count or divisor first. Division faults on zero and
# on a signed quotient outside the destination domain.

[c("residue.lib", "signed_quotient_32")]
micro signed_quotient_32(divisor: i64, value: i64): i64

[c("residue.lib", "signed_remainder_32")]
micro signed_remainder_32(divisor: i64, value: i64): i64

[c("residue.lib", "signed_quotient")]
micro signed_quotient(divisor: i64, value: i64): i64

[c("residue.lib", "signed_remainder")]
micro signed_remainder(divisor: i64, value: i64): i64

[c("residue.lib", "unsigned_quotient")]
micro unsigned_quotient(divisor: u64, value: u64): u64

[c("residue.lib", "unsigned_remainder")]
micro unsigned_remainder(divisor: u64, value: u64): u64

[c("residue.lib", "shift_left")]
micro shift_left(count: u64, value: u64): u64

[c("residue.lib", "shift_logical")]
micro shift_logical(count: u64, value: u64): u64

[c("residue.lib", "shift_arithmetic")]
micro shift_arithmetic(count: i64, value: i64): i64
