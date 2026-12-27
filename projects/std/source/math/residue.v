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
