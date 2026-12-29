namespace std.primitive;

using std.primitive;

imply f32 {
    infix `==`(self, rhs: Self): bool {
        return float32_equal(self, rhs)
    }

    infix `!=`(self, rhs: Self): bool {
        return !float32_equal(self, rhs)
    }

    infix `<`(self, rhs: Self): bool {
        return float32_less(self, rhs)
    }

    infix `<=`(self, rhs: Self): bool {
        if self < rhs {
            return true
        }

        return self == rhs
    }

    infix `>`(self, rhs: Self): bool {
        rhs < self
    }

    infix `>=`(self, rhs: Self): bool {
        if rhs < self {
            return true
        }

        return self == rhs
    }
}


