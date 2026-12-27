namespace std.primitive;

using std.primitive;
using std.math.{signed_quotient, signed_remainder, shift_left, shift_arithmetic};
using std.math.{residue_equal, residue_sum, residue_difference, residue_product};
using std.math.{residue_intersection, residue_union, residue_symmetric_difference};

imply i64: std::operator::Equal {
    infix `==`(self, rhs: Self): bool {
        return residue_equal(self as u64, rhs as u64)
    }

    infix `!=`(self, rhs: Self): bool {
        return !(self == rhs)
    }
}

imply i64 {
    infix `+`(self, rhs: Self): Self {
        return residue_sum(self as u64, rhs as u64) as i64
    }

    infix `-`(self, rhs: Self): Self {
        return residue_difference(self as u64, rhs as u64) as i64
    }

    infix `*`(self, rhs: Self): Self {
        return residue_product(self as u64, rhs as u64) as i64
    }

    infix `&`(self, rhs: Self): Self {
        return residue_intersection(self as u64, rhs as u64) as i64
    }

    infix `|`(self, rhs: Self): Self {
        return residue_union(self as u64, rhs as u64) as i64
    }

    infix `^`(self, rhs: Self): Self {
        return residue_symmetric_difference(self as u64, rhs as u64) as i64
    }

    prefix `-`(self): Self {
        return (0 as i64) - self
    }

    infix `/`(self, rhs: Self): Self {
        return signed_quotient(rhs, self)
    }

    infix `%`(self, rhs: Self): Self {
        return signed_remainder(rhs, self)
    }

    infix `<<`(self, rhs: Self): Self {
        return shift_left(rhs as u64, self as u64) as i64
    }

    infix `>>`(self, rhs: Self): Self {
        return shift_arithmetic(rhs, self)
    }

    # 半开区间 `[start, end)`；64 位目标 `isize = i64`，本 impl 同时服务 `isize`。
    infix `..`(self, rhs: Self): std::types::Range<i64> {
        return std::types::range(self, rhs)
    }

    # 闭区间 `[start, end]`。
    infix `..=`(self, rhs: Self): std::types::InclusiveRange<i64> {
        return std::types::inclusive_range(self, rhs)
    }

    bit_not(self): Self {
        self ^ -1
    }

    # 位元查询按位模式解释 `i64`：负数的最高位为 1，前导零为 0。
    # 只用 `&` / `-` / `<<` 与比较，不依赖右移。
    micro count_ones(self): u32 {
        let mut value: i64 = self
        let mut total: u32 = 0
        while value != 0 as i64 {
            value = value & (value - (1 as i64))
            total = total + 1
        }
        return total
    }

    micro leading_zeros(self): u32 {
        if self == 0 as i64 {
            return 64
        }

        let mut value: i64 = self
        let mut count: u32 = 0
        while (value & ((1 as i64) << (63 as i64))) == 0 as i64 {
            value = value << (1 as i64)
            count = count + 1
        }
        return count
    }

    micro trailing_zeros(self): u32 {
        if self == 0 as i64 {
            return 64
        }

        let mut mask: i64 = 1 as i64
        let mut count: u32 = 0
        while (self & mask) == 0 as i64 {
            mask = mask << (1 as i64)
            count = count + 1
        }
        return count
    }

    # 位序反转：按 64 位位模式解释，最低位成为最高位。负数不做符号特判，
    # 只用 `&` / `<<` / `|` 逐位搬移，不依赖右移。
    micro reverse_bits(self): Self {
        let mut result: i64 = 0 as i64
        let mut source_mask: i64 = 1 as i64
        let mut index: u32 = 0
        while index < 64 {
            result = result << (1 as i64)
            if (self & source_mask) != 0 as i64 {
                result = result | (1 as i64)
            }
            source_mask = source_mask << (1 as i64)
            index = index + 1
        }
        return result
    }
}

imply i64: Identical {
    infix `===`(self, rhs: Self): bool {
        return self == rhs
    }

    infix `=!=`(self, rhs: Self): bool {
        return self != rhs
    }
}
