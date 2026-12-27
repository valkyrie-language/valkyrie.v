namespace std.primitive;

using std.primitive;
using std.math.{unsigned_quotient, unsigned_remainder, shift_left, shift_logical};
using std.math.{residue_equal, residue_sum, residue_difference, residue_product};
using std.math.{residue_intersection, residue_union, residue_symmetric_difference};

imply u64: std::operator::Equal {
    infix `==`(self, rhs: Self): bool {
        return residue_equal(self, rhs)
    }

    infix `!=`(self, rhs: Self): bool {
        return !(self == rhs)
    }
}

imply u64 {
    infix `+`(self, rhs: Self): Self {
        return residue_sum(self, rhs)
    }

    infix `-`(self, rhs: Self): Self {
        return residue_difference(self, rhs)
    }

    infix `*`(self, rhs: Self): Self {
        return residue_product(self, rhs)
    }

    infix `&`(self, rhs: Self): Self {
        return residue_intersection(self, rhs)
    }

    infix `|`(self, rhs: Self): Self {
        return residue_union(self, rhs)
    }

    infix `^`(self, rhs: Self): Self {
        return residue_symmetric_difference(self, rhs)
    }

    infix `/`(self, rhs: Self): Self {
        return unsigned_quotient(rhs, self)
    }

    infix `%`(self, rhs: Self): Self {
        return unsigned_remainder(rhs, self)
    }

    infix `<<`(self, rhs: Self): Self {
        return shift_left(rhs, self)
    }

    infix `>>`(self, rhs: Self): Self {
        return shift_logical(rhs, self)
    }

    # 半开区间 `[start, end)`；64 位目标 `usize = u64`，本 impl 同时服务 `usize`。
    infix `..`(self, rhs: Self): std::types::Range<u64> {
        return std::types::range(self, rhs)
    }

    # 闭区间 `[start, end]`。
    infix `..=`(self, rhs: Self): std::types::InclusiveRange<u64> {
        return std::types::inclusive_range(self, rhs)
    }

    bit_not(self): Self {
        self ^ (0xFFFFFFFFFFFFFFFF as u64)
    }

    # 位元查询：位宽由 `u64` 的 64 位定义，全 0 的前导/尾随零均为 64。
    micro count_ones(self): u32 {
        let mut value: u64 = self
        let mut total: u32 = 0
        while value != 0 as u64 {
            value = value & (value - (1 as u64))
            total = total + 1
        }
        return total
    }

    micro leading_zeros(self): u32 {
        if self == 0 as u64 {
            return 64
        }

        let mut value: u64 = self
        let mut count: u32 = 0
        let top: u64 = 0x8000000000000000 as u64
        while (value & top) == 0 as u64 {
            value = value << (1 as u64)
            count = count + 1
        }
        return count
    }

    micro trailing_zeros(self): u32 {
        if self == 0 as u64 {
            return 64
        }

        let mut mask: u64 = 1 as u64
        let mut count: u32 = 0
        while (self & mask) == 0 as u64 {
            mask = mask << (1 as u64)
            count = count + 1
        }
        return count
    }

    # 位序反转：64 位宽内最低位成为最高位。自低向高逐位扫描，
    # 每轮把源位搬到结果高位。
    micro reverse_bits(self): Self {
        let mut result: u64 = 0 as u64
        let mut source_mask: u64 = 1 as u64
        let mut index: u32 = 0
        while index < 64 {
            result = result << (1 as u64)
            if (self & source_mask) != 0 as u64 {
                result = result | (1 as u64)
            }
            source_mask = source_mask << (1 as u64)
            index = index + 1
        }
        return result
    }
}

imply u64: Identical {
    infix `===`(self, rhs: Self): bool {
        return self == rhs
    }

    infix `=!=`(self, rhs: Self): bool {
        return self != rhs
    }
}
