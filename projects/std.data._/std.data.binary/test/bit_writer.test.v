namespace std.data.binary.test;

using std.data.binary;

[test]
micro bit_writer_copy_keeps_shared_prefix_and_independent_suffix() -> unit {
    let mut first: DataBitWriter = data_bit_writer(MostSignificantBitFirst)
    let prefix: u8 = 0xA5
    let mut index: usize = 0
    while index < 8 {
        first.write_bit((prefix >> ((7 - index) as u8)) & (1 as u8))
        index = index + 1
    }
    first.write_bit(1)
    let mut second: DataBitWriter = first
    first.write_bit(1)
    second.write_bit(0)
    let left: [u8] = first.finish()
    let right: [u8] = second.finish()
    if left.length() != 2 || right.length() != 2 || left⁅0⁆ != 0xA5 || right⁅0⁆ != 0xA5 {
        std::types::panic("both writers must retain the complete prefix")
    }
    if left⁅1⁆ != 0xC0 || right⁅1⁆ != 0x80 {
        std::types::panic("writer copies must keep independent suffixes and pad with zeroes")
    }
}
