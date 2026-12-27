namespace std.primitive;

using std.primitive;

imply u8 {
    infix `+`(self, rhs: Self): Self {
        return ((self as u32) + (rhs as u32)) as u8
    }

    infix `-`(self, rhs: Self): Self {
        return ((self as u32) - (rhs as u32)) as u8
    }

    infix `*`(self, rhs: Self): Self {
        return ((self as u32) * (rhs as u32)) as u8
    }

    infix `/`(self, rhs: Self): Self {
        return ((self as u32) / (rhs as u32)) as u8
    }

    infix `%`(self, rhs: Self): Self {
        return ((self as u32) % (rhs as u32)) as u8
    }

    infix `<`(self, rhs: Self): bool {
        return (self as u32) < (rhs as u32)
    }

    infix `<=`(self, rhs: Self): bool {
        !(rhs < self)
    }

    infix `>`(self, rhs: Self): bool {
        rhs < self
    }

    infix `>=`(self, rhs: Self): bool {
        !(self < rhs)
    }

    bit_and(self, rhs: Self): Self {
        return ((self as u32) & (rhs as u32)) as u8
    }

    bit_or(self, rhs: Self): Self {
        return ((self as u32) | (rhs as u32)) as u8
    }

    bit_xor(self, rhs: Self): Self {
        return ((self as u32) ^ (rhs as u32)) as u8
    }

    bit_shift_left(self, rhs: Self): Self {
        # 窄语义：移位量达到位宽（8）后全部位已移出，结果为 0。
        # 直接拓宽成 u32 再移会保留高位（`0xFF << 8` 在 u32 上是 `0xFF00`），
        # 因此必须显式守卫，不能只靠截断。
        if rhs >= 8 as u8 {
            return 0 as u8
        }
        return ((self as u32) << (rhs as u32)) as u8
    }

    bit_shift_right(self, rhs: Self): Self {
        if rhs >= 8 as u8 {
            return 0 as u8
        }
        return ((self as u32) >> (rhs as u32)) as u8
    }

    infix `&`(self, rhs: Self): Self {
        self.bit_and(rhs)
    }

    infix `|`(self, rhs: Self): Self {
        self.bit_or(rhs)
    }

    infix `^`(self, rhs: Self): Self {
        self.bit_xor(rhs)
    }

    infix `<<`(self, rhs: Self): Self {
        self.bit_shift_left(rhs)
    }

    infix `>>`(self, rhs: Self): Self {
        self.bit_shift_right(rhs)
    }

    bit_not(self): Self {
        self.bit_xor(0xFF as u8)
    }

    # 位元查询：位宽由 `u8` 的 8 位定义，全 0 的前导/尾随零均为 8。
    micro count_ones(self): u32 {
        let mut value: u8 = self
        let mut total: u32 = 0
        while value != 0 as u8 {
            value = value & (value - (1 as u8))
            total = total + 1
        }
        return total
    }

    micro leading_zeros(self): u32 {
        if self == 0 as u8 {
            return 8
        }

        let mut value: u8 = self
        let mut count: u32 = 0
        while (value & (0x80 as u8)) == 0 as u8 {
            value = value << (1 as u8)
            count = count + 1
        }
        return count
    }

    micro trailing_zeros(self): u32 {
        if self == 0 as u8 {
            return 8
        }

        let mut mask: u8 = 1 as u8
        let mut count: u32 = 0
        while (self & mask) == 0 as u8 {
            mask = mask << (1 as u8)
            count = count + 1
        }
        return count
    }

    # 位序反转：8 位宽内最低位成为最高位。
    micro reverse_bits(self): Self {
        let mut result: u8 = 0 as u8
        let mut source_mask: u8 = 1 as u8
        let mut index: u32 = 0
        while index < 8 {
            result = result << (1 as u8)
            if (self & source_mask) != 0 as u8 {
                result = result | (1 as u8)
            }
            source_mask = source_mask << (1 as u8)
            index = index + 1
        }
        return result
    }
}

# 移位守卫与其余算术均在 std 层合成，本文件已无宿主合同。
imply u8: Equal {
    infix `==`(self, rhs: Self): bool {
        return (self as u32) == (rhs as u32)
    }

    infix `!=`(self, rhs: Self): bool {
        return !(self == rhs)
    }
}

imply u8: Identical {
    infix `===`(self, rhs: Self): bool {
        return self == rhs
    }

    infix `=!=`(self, rhs: Self): bool {
        return self != rhs
    }
}

