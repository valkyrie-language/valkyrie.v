# std.collection: primitive Hash implementations

namespace std.collection;

using std.collection;
using std.text.{utf8};

# `hash_utf8` 放在 imply 之前：demand graph lowering 在同文件内按序处理，
# 先 lower 的顶层 micro 让后续 imply 方法体内的引用能正确命中。
# Preserve the scalar polynomial while advancing once through UTF-8.
micro hash_utf8(s: utf8) -> usize {
    let mut hash: usize = 0
    let mut i: usize = 0
    let size: usize = s.byte_length()
    while i < size {
        let lead: u8 = s.byte_at(i)
        if lead < 128_u8 {
            hash = hash * 31 + lead as usize
            i = i + 1
        } else {
            hash = hash * 31 + s.character_at_byte(i) as usize
            i = i + s.char_width_at(i)
        }
    }
    return hash
}

imply utf8: Hash {
    micro hash(self) -> usize {
        return hash_utf8(self)
    }
}

imply i32: Hash {
    micro hash(self) -> usize {
        return self as usize
    }
}

imply u32: Hash {
    micro hash(self) -> usize {
        return self as usize
    }
}

imply i64: Hash {
    micro hash(self) -> usize {
        return self as usize
    }
}

imply u64: Hash {
    micro hash(self) -> usize {
        return self as usize
    }
}

# `char` 运行载体是 32 位无符号码位，拓宽到 `usize` 后直接作为哈希值。
# 与 `utf8` 的逐字符混合哈希同口径：同一码位得到同一哈希输入，
# 不同码位在整数哈希上落到不同值（不额外引入随机化）。
imply char: Hash {
    micro hash(self) -> usize {
        return self as usize
    }
}

imply f32: Hash {
    micro hash(self) -> usize {
        return (self * 1000000.0) as usize
    }
}

imply f64: Hash {
    micro hash(self) -> usize {
        return (self * 1000000.0) as usize
    }
}
