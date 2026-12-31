namespace std.operator;

using std.operator;

using std.primitive;
using std.math.{residue_precedes_signed, residue_precedes_unsigned};

# Integer comparison is defined independently of the derived operators.
imply i8: Comparable {
    micro compare(self, other: Self): Ordering {
        return (self as i32).compare(other as i32)
    }
}

imply i16: Comparable {
    micro compare(self, other: Self): Ordering {
        return (self as i32).compare(other as i32)
    }
}

imply i32: Comparable {
    micro compare(self, other: Self): Ordering {
        if residue_precedes_signed(self as i64, other as i64) {
            return Less
        }
        if residue_precedes_signed(other as i64, self as i64) {
            return Greater
        }
        return Equal
    }
}

imply i64: Comparable {
    micro compare(self, other: Self): Ordering {
        if residue_precedes_signed(self, other) {
            return Less
        }
        if residue_precedes_signed(other, self) {
            return Greater
        }
        return Equal
    }
}

imply u8: Comparable {
    micro compare(self, other: Self): Ordering {
        return (self as u32).compare(other as u32)
    }
}

imply u16: Comparable {
    micro compare(self, other: Self): Ordering {
        return (self as u32).compare(other as u32)
    }
}

imply u32: Comparable {
    micro compare(self, other: Self): Ordering {
        if residue_precedes_unsigned(self as u64, other as u64) {
            return Less
        }
        if residue_precedes_unsigned(other as u64, self as u64) {
            return Greater
        }
        return Equal
    }
}

imply u64: Comparable {
    infix `<`(self, other: Self): bool { return residue_precedes_unsigned(self, other) }
    infix `<=`(self, other: Self): bool { return !residue_precedes_unsigned(other, self) }
    infix `>`(self, other: Self): bool { return residue_precedes_unsigned(other, self) }
    infix `>=`(self, other: Self): bool { return !residue_precedes_unsigned(self, other) }

    micro compare(self, other: Self): Ordering {
        if residue_precedes_unsigned(self, other) {
            return Less
        }
        if residue_precedes_unsigned(other, self) {
            return Greater
        }
        return Equal
    }
}

# bool 没有 `<`：先判相等，再按 true > false 二分。
imply bool: Comparable {
    micro compare(self, other: Self): Ordering {
        if self == other {
            return Equal
        }
        if self {
            return Greater
        }
        return Less
    }
}

# char 没有 `<`：显式拓宽到 u32（char 运行载体是 32 位无符号码位，值域完全保持），
# 再比较 u32 的既有 `<`。这是转换，不是复用 char 的算子。
imply char: Comparable {
    micro compare(self, other: Self): Ordering {
        let lhs: u32 = self as u32
        let rhs: u32 = other as u32
        if lhs < rhs {
            return Less
        }
        if rhs < lhs {
            return Greater
        }
        return Equal
    }
}
