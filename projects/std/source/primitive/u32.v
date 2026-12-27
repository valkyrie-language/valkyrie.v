namespace std.primitive;

using std.primitive;
using std.math.{unsigned_quotient, unsigned_remainder, shift_left, shift_logical};
using std.math.{residue_equal, residue_sum, residue_difference, residue_product};
using std.math.{residue_intersection, residue_union, residue_symmetric_difference};

imply u32: std::operator::Equal {
    infix `==`(self, rhs: Self): bool {
        return residue_equal(self as u64, rhs as u64)
    }

    infix `!=`(self, rhs: Self): bool {
        return !(self == rhs)
    }
}

imply u32 {
    infix `+`(self, rhs: Self): Self {
        return residue_sum(self as u64, rhs as u64) as u32
    }

    infix `-`(self, rhs: Self): Self {
        return residue_difference(self as u64, rhs as u64) as u32
    }

    infix `*`(self, rhs: Self): Self {
        return residue_product(self as u64, rhs as u64) as u32
    }

    infix `&`(self, rhs: Self): Self {
        return residue_intersection(self as u64, rhs as u64) as u32
    }

    infix `|`(self, rhs: Self): Self {
        return residue_union(self as u64, rhs as u64) as u32
    }

    infix `^`(self, rhs: Self): Self {
        return residue_symmetric_difference(self as u64, rhs as u64) as u32
    }

    infix `/`(self, rhs: Self): Self {
        return unsigned_quotient(rhs as u64, self as u64) as u32
    }

    infix `%`(self, rhs: Self): Self {
        return unsigned_remainder(rhs as u64, self as u64) as u32
    }

    infix `<<`(self, rhs: Self): Self {
        return shift_left(rhs as u64, self as u64) as u32
    }

    infix `>>`(self, rhs: Self): Self {
        return shift_logical(rhs as u64, self as u64) as u32
    }

    # 半开区间 `[start, end)`；32 位目标 `usize = u32`，本 impl 同时服务 `usize`。
    infix `..`(self, rhs: Self): std::types::Range<u32> {
        return std::types::range(self, rhs)
    }

    # 闭区间 `[start, end]`。
    infix `..=`(self, rhs: Self): std::types::InclusiveRange<u32> {
        return std::types::inclusive_range(self, rhs)
    }

    bit_not(self): Self {
        self ^ (0xFFFFFFFF as u32)
    }

    # 位元查询：位宽由 `u32` 的 32 位定义，全 0 的前导/尾随零均为 32。
    # 只用 `&` / `-` / `<<` 与比较：`>>` 在 wasm 上仍被 lower 成左旋。
    micro count_ones(self): u32 {
        let mut value: u32 = self
        let mut total: u32 = 0
        while value != 0 as u32 {
            value = value & (value - (1 as u32))
            total = total + 1
        }
        return total
    }

    micro leading_zeros(self): u32 {
        if self == 0 as u32 {
            return 32
        }

        let mut value: u32 = self
        let mut count: u32 = 0
        while (value & (0x80000000 as u32)) == 0 as u32 {
            value = value << (1 as u32)
            count = count + 1
        }
        return count
    }

    micro trailing_zeros(self): u32 {
        if self == 0 as u32 {
            return 32
        }

        let mut mask: u32 = 1 as u32
        let mut count: u32 = 0
        while (self & mask) == 0 as u32 {
            mask = mask << (1 as u32)
            count = count + 1
        }
        return count
    }

    # 位序反转：32 位宽内最低位成为最高位。只用 `&` / `<<` / `|` 逐位搬移，
    # 不依赖右移（wasm 上 `>>` 仍被 lower 成左旋）。
    micro reverse_bits(self): Self {
        let mut result: u32 = 0 as u32
        let mut source_mask: u32 = 1 as u32
        let mut index: u32 = 0
        while index < 32 {
            result = result << (1 as u32)
            if (self & source_mask) != 0 as u32 {
                result = result | (1 as u32)
            }
            source_mask = source_mask << (1 as u32)
            index = index + 1
        }
        return result
    }
}

imply u32: Identical {
    infix `===`(self, rhs: Self): bool {
        return self == rhs
    }

    infix `=!=`(self, rhs: Self): bool {
        return self != rhs
    }
}
