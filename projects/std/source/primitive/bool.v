namespace std.primitive;

using std.primitive;

imply bool {
    prefix `!`(self): bool {
        if self {
            return false
        }

        return true
    }

}

imply bool: Equal {
    infix `==`(self, rhs: Self): bool {
        if self {
            return rhs
        }

        return !rhs
    }

    infix `!=`(self, rhs: Self): bool {
        return !(self == rhs)
    }
}

imply bool: Identical {
    infix `===`(self, rhs: Self): bool {
        return self == rhs
    }

    infix `=!=`(self, rhs: Self): bool {
        return self != rhs
    }
}
