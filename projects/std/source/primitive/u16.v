namespace std.primitive;

using std.primitive;

⍝ 无符号 16 位整数。
⍝ 适合中小范围无符号计数与索引。
[primitive("std::primitive::u16")]
structure u16 { }

imply u16 {
    # `u16` 与 `u8` 同族：后端只承认 Integer32/Integer64/Character 载体，
    # 不提供 Integer16。算术与比较一律在 u32 载体上计算，结果窄化回 u16；
    # 窄化按位截断（实测 `65536 as u16 == 0`），等价于模 65536 的环运算，
    # 语义由「值域完整落在 u32 低 16 位」保证。
    infix `+`(self, rhs: Self): Self {
        return ((self as u32) + (rhs as u32)) as u16
    }

    infix `-`(self, rhs: Self): Self {
        return ((self as u32) - (rhs as u32)) as u16
    }

    infix `*`(self, rhs: Self): Self {
        return ((self as u32) * (rhs as u32)) as u16
    }

    infix `/`(self, rhs: Self): Self {
        return ((self as u32) / (rhs as u32)) as u16
    }

    infix `%`(self, rhs: Self): Self {
        return ((self as u32) % (rhs as u32)) as u16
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
        return ((self as u32) & (rhs as u32)) as u16
    }

    bit_or(self, rhs: Self): Self {
        return ((self as u32) | (rhs as u32)) as u16
    }

    bit_xor(self, rhs: Self): Self {
        return ((self as u32) ^ (rhs as u32)) as u16
    }

    bit_shift_left(self, rhs: Self): Self {
        # 窄语义：移位量达到位宽（16）后全部位已移出，结果为 0。
        # 拓宽到 u32 再移会保留高位，因此必须显式守卫。
        if rhs >= 16 as u16 {
            return 0 as u16
        }
        return ((self as u32) << (rhs as u32)) as u16
    }

    bit_shift_right(self, rhs: Self): Self {
        if rhs >= 16 as u16 {
            return 0 as u16
        }
        # u32 载体的 `>>` 在 wasm 上仍被 lower 成左旋（见 06 卡点），
        # 逻辑右移改写成除以 2^n，两个 lane 都精确。
        return ((self as u32) / ((1 as u32) << (rhs as u32))) as u16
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
        self.bit_xor(0xFFFF as u16)
    }

    # 位元查询：位宽由 `u16` 的 16 位定义，全 0 的前导/尾随零均为 16。
    # 与 `u8` 同族，只用 `&` / `-` / `<<` 与比较，不依赖右移。
    micro count_ones(self): u32 {
        let mut value: u16 = self
        let mut total: u32 = 0
        while value != 0 as u16 {
            value = value & (value - (1 as u16))
            total = total + 1
        }
        return total
    }

    micro leading_zeros(self): u32 {
        if self == 0 as u16 {
            return 16
        }

        let mut value: u16 = self
        let mut count: u32 = 0
        while (value & (0x8000 as u16)) == 0 as u16 {
            value = value << (1 as u16)
            count = count + 1
        }
        return count
    }

    micro trailing_zeros(self): u32 {
        if self == 0 as u16 {
            return 16
        }

        let mut mask: u16 = 1 as u16
        let mut count: u32 = 0
        while (self & mask) == 0 as u16 {
            mask = mask << (1 as u16)
            count = count + 1
        }
        return count
    }

    # 位序反转：16 位宽内最低位成为最高位。只用 `&` / `<<` / `|` 逐位搬移，
    # 不依赖右移（wasm 上 `>>` 仍被 lower 成左旋）。
    micro reverse_bits(self): Self {
        let mut result: u16 = 0 as u16
        let mut source_mask: u16 = 1 as u16
        let mut index: u32 = 0
        while index < 16 {
            result = result << (1 as u16)
            if (self & source_mask) != 0 as u16 {
                result = result | (1 as u16)
            }
            source_mask = source_mask << (1 as u16)
            index = index + 1
        }
        return result
    }
}

# 移位守卫与其余算术均在 std 层合成，本文件已无宿主合同。
imply u16: Equal {
    # u16 值域 0..=65535 完整落在 u32 位宽内，拓宽后按位判定即精确等值。
    infix `==`(self, rhs: Self): bool {
        return (self as u32) == (rhs as u32)
    }

    infix `!=`(self, rhs: Self): bool {
        return !(self == rhs)
    }
}

imply u16: Identical {
    infix `===`(self, rhs: Self): bool {
        return self == rhs
    }

    infix `=!=`(self, rhs: Self): bool {
        return self != rhs
    }
}

