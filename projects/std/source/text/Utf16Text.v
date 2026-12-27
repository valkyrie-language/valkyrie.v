namespace std.text;

using std.text;

⍝ UTF-16 编码的字符串
imply Utf16Text {
    # 由码元数组直接落成文本：码元是 UTF-16 的原始表示，标量配对是否良构
    # 不是类型不变量；落单代理项由码位视图（`chars` → `decode_utf16_at`）
    # 结构化失败，码元视图（`⁅ ⁆` / `units`）始终按码元原样呈现。
    micro from_units(units: [u16]) -> Self {
        return Utf16Text { _repr: units }
    }

    # 码元视图：显式按码元读取内部 UTF-16 存储，与码位视图分离。
    micro units(self) -> [u16] {
        return self._repr
    }

    micro length(self) -> usize {
        return self._repr.length()
    }

    micro is_empty(self) -> bool {
        if self.length() == 0 {
            return true
        }

        return false
    }

    # 固定空白集合只含 BMP 中的非代理码元。裁剪不拆代理对，也不改写落单代理项。
    micro trim(self) -> utf16 {
        let mut start: usize = 0
        let mut end: usize = self.length()
        while start < end && is_text_whitespace(self._repr⁅start⁆ as u32) {
            start = start + 1
        }
        while end > start && is_text_whitespace(self._repr⁅end - 1⁆ as u32) {
            end = end - 1
        }
        if start == 0 && end == self.length() { return self }
        let mut units: ArrayList<u16> = ArrayList::new(end - start)
        while start < end {
            units.push(self._repr⁅start⁆)
            start = start + 1
        }
        return Utf16Text::from_units(units.to_array())
    }

    micro to_utf8(self) -> Result<utf8, Utf16DecodeError> {
        let mut text: Utf8Builder = Utf8Builder::new(self.length())
        let mut offset: usize = 0
        while offset < self.length() {
            match decode_utf16_at(self._repr, offset) {
                case Fine(pair):
                    text.append(pair.0)
                    offset = offset + pair.1
                case Fail(error): return Fail { error: error }
            }
        }
        return Fine { value: text.build() }
    }

    # 以下方法均为宿主契约：std 只声明签名与语义口径（索引空间为 UTF-16 码元），
    # 不携带实现体。提供真实宿主字符串能力的目标在其 adaptor 绑定 provider；
    # 未绑定合法 provider 的目标上，可达调用在编译边界的 provider 选择门禁
    # （unbound-contract）结构化失败，std 侧不以运行期 panic shell 冒充该门。
    [host_contract]
    micro slice(self, start: usize, count: usize) -> utf16

    [host_contract]
    micro concat(self, other: utf16) -> utf16

    [host_contract]
    micro contains(self, value: utf16) -> bool

    [host_contract]
    micro starts_with(self, prefix: utf16) -> bool

    [host_contract]
    micro ends_with(self, suffix: utf16) -> bool

    [host_contract]
    micro index_of(self, value: utf16) -> Option<usize>

    [host_contract]
    micro replace(self, old_value: utf16, new_value: utf16) -> utf16

    [host_contract]
    micro equals(self, other: utf16) -> bool

    micro chars(self) -> Utf16Iterator {
        return Utf16Iterator::new(self)
    }
}

# 码位视图：`Utf16Iterator` 经 `std.text.encoding` 的 `decode_utf16_at` 把代理对
# 合成为完整 `char` 码位，与码元索引合同分离；落单代理项在该视图显式失败。
imply Utf16Text: std::iterator::IntoIterator {
    type Item = char;
    type Iter = Utf16Iterator;

    micro into_iterator(self): Utf16Iterator {
        return self.chars()
    }
}

# 0 基码元索引读写合同：`⁅ ⁆` / `⁅ ⁆=` 与同源的 `get_cardinal` / `set_cardinal`。
# 索引空间选定为 UTF-16 码元（code unit，与 `length` 的计数单位一致），元素即
# `u16` 码元本体，不是 `char` 码位：索引、长度与越界错误位置统一按码元空间；
# 码位语义只由 `Utf16Iterator` 的显式代理对合成视图提供，本合同不掺入码位解释，
# 也不设第二套索引空间。与 `Utf8Text` 的 0 基码点合同同构——都按各自 repr 的字符
# 单位计，只是单位不同（UTF-16 码元、UTF-8 码点）；字素口径未来以显式视图 API
# 单独开，不混入本合同。元素个数由 `length` 承担，与本合同无关。
imply Utf16Text: std::operator::Cardinal {
    type Element = u16;
    type Index = usize;

    # 0 基码元索引自动取值；越界结构化失败（合同语义见 `std::operator::Cardinal`）。
    # 读取只此一份：直接落在 `_repr` 的 0 基数组合同，与 `⁅ ⁆=` 的 `array::set` 对称。
    # 返回裸 `u16` 码元；代理半区以原值呈现，不在这里合成码位。
    suffix `⁅ ⁆`(self, offset: usize): u16 {
        if offset >= self.length() {
            std::types::panic("Utf16Text ⁅ ⁆ 越界：offset 超出元素个数")
        }

        return std::collection::array::get(self._repr, offset)
    }

    # 0 基 code unit 索引写入，只改元素不改元素个数；越界结构化失败，不许静默丢弃写入。
    # 参数即 `u16` 码元，天然落在码元值域内，不设码位范围判定；完整 astral 码位的
    # 写入属字符级 API（以 `char` 为参、内部做代理对拆分），不经单格码元写。
    suffix `⁅ ⁆=`(mut self, offset: usize, value: u16): unit {
        if offset >= self.length() {
            std::types::panic("Utf16Text ⁅ ⁆= 越界：offset 超出元素个数")
        }

        std::collection::array::set(self._repr, offset, value)
    }

    # 与 `⁅ ⁆` 同源：命名方法形态，互为委托，不维护第二套索引访问逻辑。
    micro get_cardinal(self, offset: usize): u16 {
        return self⁅offset⁆
    }

    # 与 `⁅ ⁆=` 同源：命名方法形态，互为委托。
    micro set_cardinal(mut self, offset: usize, value: u16): unit {
        self⁅offset⁆ = value
    }
}

# 1 基序数读写合同：`[ ]` / `[ ]=` 与同源的 `get` / `set`，索引空间同为码元。
# `Index` 取 `isize`（负数落入越界判定，读返回 `None`）；实际访问委托 `Cardinal`
# 的 0 基码元偏移，本 impl 不重复存储访问逻辑。
imply Utf16Text: std::operator::Ordinal {
    type Index = isize;
    type Element = u16;

    # 序数 1 基，裸 `u16` 码元读取；越界结构化失败。
    suffix `[ ]`(self, ordinal: isize): u16 {
        if ordinal < 1 || ordinal > self.length() as isize {
            std::types::panic("Ordinal [ ] 越界：序数超出 [1, 元素个数]")
        }

        return self.get_cardinal((ordinal - 1) as usize)
    }

    # 越界写结构化失败，不许静默丢弃写入。
    suffix `[ ]=`(mut self, ordinal: isize, value: u16): unit {
        if ordinal < 1 || ordinal > self.length() as isize {
            std::types::panic("Ordinal [ ]= 越界：序数超出 [1, 元素个数]")
        }

        self.set_cardinal((ordinal - 1) as usize, value)
    }

    # 命名读路径：可恢复形态，越界返回 `None`。
    micro get(self, ordinal: isize): Option<u16> {
        if ordinal < 1 || ordinal > self.length() as isize {
            return None
        }

        return Some(self.get_cardinal((ordinal - 1) as usize))
    }

    # 与 `[ ]=` 同源：命名方法形态，互为委托。
    micro set(mut self, ordinal: isize, value: u16): unit {
        self[ordinal] = value
    }
}

