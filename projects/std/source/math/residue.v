namespace std.math;

using std.primitive.{u64, bool};

# Residues modulo 2^64. The bit pattern is independent of signed interpretation.
[c("residue.lib", "residue_sum")]
micro residue_sum(left: u64, right: u64): u64

[c("residue.lib", "residue_equal")]
micro residue_equal(left: u64, right: u64): bool
