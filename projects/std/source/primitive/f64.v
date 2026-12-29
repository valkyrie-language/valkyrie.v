namespace std.primitive;

using std.primitive;

imply f64 {
    infix `==`(self, rhs: Self): bool {
        return float64_equal(self, rhs)
    }

    infix `!=`(self, rhs: Self): bool {
        return !float64_equal(self, rhs)
    }

    infix `<`(self, rhs: Self): bool {
        return float64_less(self, rhs)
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

# Operator relations bound to target arithmetic recipes (not compiler built-in type tables).
[x86_64_operator("double.add")]
[wasm_operator("f64.add")]
[clr_operator("f64.add")]
[jvm_operator("double.add")]
private micro __f64_add_rel(lhs: f64, rhs: f64) -> f64

[x86_64_operator("double.subtract")]
[wasm_operator("f64.sub")]
[clr_operator("f64.sub")]
[jvm_operator("double.subtract")]
private micro __f64_sub_rel(lhs: f64, rhs: f64) -> f64

[x86_64_operator("double.multiply")]
[wasm_operator("f64.mul")]
[clr_operator("f64.mul")]
[jvm_operator("double.multiply")]
private micro __f64_mul_rel(lhs: f64, rhs: f64) -> f64

[x86_64_operator("double.divide")]
[wasm_operator("f64.div")]
[clr_operator("f64.div")]
[jvm_operator("double.divide")]
private micro __f64_div_rel(lhs: f64, rhs: f64) -> f64

imply f64 {
    infix `+`(self, rhs: Self): Self {
        return __f64_add_rel(self, rhs)
    }

    infix `-`(self, rhs: Self): Self {
        return __f64_sub_rel(self, rhs)
    }

    infix `*`(self, rhs: Self): Self {
        return __f64_mul_rel(self, rhs)
    }

    infix `/`(self, rhs: Self): Self {
        return __f64_div_rel(self, rhs)
    }

    prefix `-`(self): Self {
        return __f64_sub_rel(0.0, self)
    }
}


