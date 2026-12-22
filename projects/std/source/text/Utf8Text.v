namespace std.text;

using std.text;

# Utf8Text 的可移植语义合同：[host_contract] 面在 std 声明签名与口径，
# 实现体由各 target 的 adaptor provider 绑定；未绑定 provider 的 target
# 在 provider 选择门禁处结构化失败，std 侧不以近似实现冒充。

[primitive("std::text::utf8")]
class Utf8Text {
    _repr: [u8]
}

# `split_once` 的结果：分隔符首次出现处的头部与尾部（分隔符本身被丢弃）。
structure SplitParts {
    head: utf8
    tail: utf8
}

imply Utf8Text {
    # 严格入口：整个字节序列必须通过 `validate_utf8`——意外续字节、截断序列、
    # 过长编码、代理区 D800–DFFF 与超过 U+10FFFF 的码位全部拒绝，非法输入
    # 结构化失败，不进入文本值域。
    micro from_bytes(bytes: [u8]) -> Result<Self, Utf8DecodeError> {
        let checked: Result<usize, Utf8DecodeError> = validate_utf8(bytes)
        match checked {
            case Fine(value):
                return Fine { value: Self { _repr: bytes } }
            case Fail(error):
                return Fail { error: error }
        }
    }

    # 前置条件：`bytes` 已是良构 UTF-8（例如由已验证文本重建的字节区间、
    # 或编码内核产出的 ASCII/合法序列）。调用方负责证明该前提；违反前置
    # 条件会把非法数据扩散进类型不变量。
    [unsafe]
    micro from_bytes_unchecked(bytes: [u8]) -> Self {
        return Self { _repr: bytes }
    }

    micro byte_length(self) -> usize {
        return self._repr.length()
    }

    # 字节视图：显式按字节读取内部 UTF-8 存储，与码点索引空间（`Cardinal`/`Ordinal`）分离。
    # 码元、字素、字形各有自己的显式视图/API，不把多种索引口径塞进同一个 `Index`。
    micro bytes(self): [u8] {
        return self._repr
    }

    # 按字节偏移读取单个字节，O(1)；越界结构化失败。
    # 字节访问的唯一显式入口：`⁅ ⁆` 已收口到码点空间，不再委托本方法；
    # 需要 `Option` 语义时自行先比 `byte_length()`。
    micro byte_at(self, offset: usize): u8 {
        if offset >= self._repr.length() {
            std::types::panic("Utf8Text byte_at 越界：offset 超出字节长度")
        }

        return self._repr⁅offset⁆
    }

    # `start`（字节偏移）处码点的 UTF-8 宽度（1..4），O(1)；越界返回 0。
    # 推进宽度 oracle：`length`、`trim`、`replace`、`byte_indicates` 与迭代器共用
    # （单一实现来源）；码点解码本身收口到 `std.text.encoding` 的 `decode_char_at`。
    micro char_width_at(self, start: usize) -> usize {
        if start >= self._repr.length() {
            return 0
        }

        let byte: u32 = self._repr⁅start⁆ as u32
        if byte <= 0x7F {
            return 1
        }

        if byte >= 0xC2 && byte <= 0xDF {
            return 2
        }

        if byte >= 0xE0 && byte <= 0xEF {
            return 3
        }

        if byte >= 0xF0 && byte <= 0xF4 {
            return 4
        }

        return 1
    }

    # 按字节偏移解码一个码点为 `char`（`start` 必须是码点边界，由调用点保证），O(1)。
    # 解码逻辑收口到 `std.text.encoding` 的 `decode_char_at`（唯一实现来源）；
    # 本方法是类型不变量下的裸视图：内部存储只经严格验证或编码内核构造，
    # 边界处解码不可能失败，`unwrap` 不可达。
    # `character_at`、序数合同与迭代器全部经由本方法。
    micro character_at_byte(self, start: usize) -> char {
        let decoded: Result<(char, usize), Utf8DecodeError> = decode_char_at(self._repr, start)
        return decoded.unwrap().0
    }

    # 取第 `index` 个码点（0 基）解码为 `char`。定位需从头扫描，单次 O(n)——
    # 只用于偶发单点查询；顺序扫描一律用 `byte_indicates` / `Utf8Iterator`
    # （均摊 O(1) 前进），把 `character_at` 放进循环就是 O(n²)。
    micro character_at(self, index: usize): char {
        if index >= self.length() {
            std::types::panic("Utf8Text character_at 越界：index 超出元素个数")
        }

        return self.character_at_byte(self.byte_offset(index))
    }

    # Unicode scalar count (std). CLR host_provider must not flatten to String.get_Length.
    # 已验证的 UTF-8 中，码点数等于非续字节（`10xxxxxx` 之外）的字节数，单趟按字节计数。
    [host_contract]
    micro length(self) -> usize {
        let bytes: [u8] = self._repr
        let mut index: usize = 0
        let mut count: usize = 0
        while index < bytes.length() {
            if ((bytes⁅index⁆ as u32) & 0xC0) != 0x80 {
                count = count + 1
            }
            index = index + 1
        }

        return count
    }

    micro is_empty(self) -> bool {
        return self.byte_length() == 0
    }

    [host_contract]
    micro equals(self, other: utf8) -> bool {
        return self == other
    }

    micro not_equals(self, other: utf8) -> bool {
        return self != other
    }

    # 文本拼接是独立运算符 `++`：与算术 `+` 分开建模，避免同一 token 在数值/文本间重载。
    infix `++`(self, other: utf8): utf8 {
        return self.concat(other)
    }

    [host_contract]
    micro concat(self, other: utf8) -> utf8 {
        return self.concat_repr(other)
    }

    [host_contract]
    micro contains(self, value: utf8) -> bool {
        return self.index_of(value).is_some()
    }

    [host_contract]
    micro starts_with(self, prefix: utf8) -> bool {
        let prefix_bytes: [u8] = prefix._repr
        if prefix_bytes.length() > self._repr.length() {
            return false
        }
        let mut index: usize = 0
        while index < prefix_bytes.length() {
            if self._repr⁅index⁆ != prefix_bytes⁅index⁆ {
                return false
            }
            index = index + 1
        }
        return true
    }

    [host_contract]
    micro ends_with(self, suffix: utf8) -> bool {
        let suffix_bytes: [u8] = suffix._repr
        let self_bytes: usize = self._repr.length()
        let suffix_bytes_length: usize = suffix_bytes.length()
        if suffix_bytes_length > self_bytes {
            return false
        }
        let offset: usize = self_bytes - suffix_bytes_length
        let mut index: usize = 0
        while index < suffix_bytes_length {
            if self._repr⁅offset + index⁆ != suffix_bytes⁅index⁆ {
                return false
            }
            index = index + 1
        }
        return true
    }

    # Scalar index of `value` (std). CLR host_provider converts via UTF-16 walk — not String.IndexOf alone.
    [host_contract]
    micro index_of(self, value: utf8) -> Option<usize> {
        return self.index_of_repr(value)
    }

    # 按 Unicode `White_Space` 属性删去首尾连续空白，内部空白原样保留。
    # 空白集合即 `is_whitespace_code_point` 的 25 个码点：U+0009–U+000D、U+0020、
    # U+0085、U+00A0、U+1680、U+2000–U+200A、U+2028、U+2029、U+202F、U+205F、U+3000。
    # U+200B（零宽空格）与 U+FEFF（BOM）不是空白，不删。空串与全空白串返回空串。
    # 不做 ASCII-only 近似，也不提供 TrimStart/TrimEnd 变体——单侧裁剪用显式 `slice`。
    # 宿主 provider 只能是等价加速，语义以本实现为准。
    [host_contract]
    micro trim(self) -> utf8 {
        let size: usize = self.byte_length()
        let mut start_byte: usize = 0
        while start_byte < size && self.is_whitespace_code_point(self.character_at_byte(start_byte)) {
            start_byte = start_byte + self.char_width_at(start_byte)
        }

        let mut end_byte: usize = size
        while end_byte > start_byte {
            # UTF-8 尾字节回退到码点起点：跳过 0x80..0xBF 连续字节。
            let mut boundary: usize = end_byte - 1
            while boundary > start_byte && (self._repr⁅boundary⁆ as u32) & 0xC0 == 0x80 {
                boundary = boundary - 1
            }

            if !self.is_whitespace_code_point(self.character_at_byte(boundary)) {
                break
            }

            end_byte = boundary
        }

        if start_byte == 0 && end_byte == size {
            return self
        }

        # 直接按字节区间重建，避免 `slice` 的别名返回值穿越 impl 边界。
        # 起止都落在码点边界上，区间是已验证文本的子序列，重建无需再校验。
        let mut bytes: ArrayList<u8> = ArrayList::new(end_byte - start_byte)
        let mut index: usize = start_byte
        while index < end_byte {
            bytes.push(self._repr⁅index⁆)
            index = index + 1
        }

        return Utf8Text::from_bytes_unchecked(bytes.to_array())
    }

    # Unicode 默认全映射、locale 无关（不做土耳其语 `I→ı`）。
    # std 只声明签名与语义口径；实现由 `unicode.case`（UCD 版本钉死在该包）经宿主
    # provider 提供，各 target 的 adaptor 负责绑定。未绑定合法 provider 的 target 上，
    # 可达调用在编译边界的 provider 选择门禁结构化失败——std 侧不以恒等映射冒充大小写。
    [host_contract]
    micro to_lower(self) -> utf8

    [host_contract]
    micro to_upper(self) -> utf8

    # 从左到右、非重叠、全部替换；`new_value` 可为空，即删除匹配段。
    # `old_value` 为空（0 码点）时返回 `self`，不做任何插入——这是对 Rust
    # `str::replace`（空模式按字符间插值）的明确偏离。不做正则、不做 Unicode 规范化。
    # 匹配按 UTF-8 字节序列进行：起点始终落在码点边界，整段命中即码点序列相同。
    [host_contract]
    micro replace(self, old_value: utf8, new_value: utf8) -> utf8 {
        let needle: [u8] = old_value._repr
        if needle.length() == 0 {
            return self
        }

        let mut probe: usize = 0
        let mut has_match: bool = false
        while probe + needle.length() <= self._repr.length() {
            if self.byte_prefix_at(probe, needle) {
                has_match = true
                break
            }
            probe = probe + 1
        }
        if !has_match {
            return self
        }

        let mut bytes: ArrayList<u8> = ArrayList::new(self._repr.length())
        let mut cursor: usize = 0
        let mut copied: usize = 0
        while cursor + needle.length() <= self._repr.length() {
            if self.byte_prefix_at(cursor, needle) {
                let mut index: usize = copied
                while index < cursor {
                    bytes.push(self._repr⁅index⁆)
                    index = index + 1
                }

                index = 0
                while index < new_value._repr.length() {
                    bytes.push(new_value._repr⁅index⁆)
                    index = index + 1
                }

                cursor = cursor + needle.length()
                copied = cursor
            }
            else {
                cursor = cursor + self.char_width_at(cursor)
            }
        }

        let mut index: usize = copied
        while index < self._repr.length() {
            bytes.push(self._repr⁅index⁆)
            index = index + 1
        }

        # 输出由「已验证文本的码点对齐片段」与「已验证的 new_value」拼接而成，
        # 每个片段自身良构，拼接保持良构，重建无需再校验。
        return Utf8Text::from_bytes_unchecked(bytes.to_array())
    }

    micro split(self, separator: utf8) -> [utf8] {
        let mut result: ArrayList<utf8> = ArrayList::new(0)
        let separator_length: usize = separator.length()

        if separator_length == 0 {
            result.push(self)
            return result.to_array()
        }

        let mut remaining: utf8 = self
        while true {
            let index_option: Option<usize> = remaining.index_of(separator)
            if index_option.is_none() {
                result.push(remaining)
                return result.to_array()
            }

            let index: usize = index_option.unwrap()
            result.push(remaining.slice(0, index))

            let remaining_length: usize = remaining.length()
            let next_start: usize = index + separator_length
            if next_start >= remaining_length {
                result.push("")
                return result.to_array()
            }

            let next_length: usize = remaining_length - next_start
            remaining = remaining.slice(next_start, next_length)
        }
    }

    # 在分隔符首次出现处切成 `head` / `tail`，两者都不含分隔符。
    # 分隔符为空或未出现时返回 `None`（结构化“无解”，不伪造空切分）。
    micro split_once(self, separator: utf8) -> Option<SplitParts> {
        let separator_length: usize = separator.length()
        if separator_length == 0 {
            return None
        }

        let index_option: Option<usize> = self.index_of(separator)
        if index_option.is_none() {
            return None
        }

        let index: usize = index_option.unwrap()
        let self_length: usize = self.length()
        let tail_start: usize = index + separator_length
        let head: utf8 = self.slice(0, index)
        let tail: utf8 = self.slice(tail_start, self_length - tail_start)
        return Some(SplitParts { head: head, tail: tail })
    }

    # 按 Unicode White_Space 切分并丢弃空段；连续空白算一个分隔符。
    # 空白集合见 `is_whitespace_code_point`。空串或纯空白输入返回空数组。
    micro split_whitespace(self) -> [utf8] {
        let mut result: ArrayList<utf8> = ArrayList::new(0)
        let size: usize = self.byte_length()
        let mut cursor: usize = 0
        let mut position: usize = 0
        while cursor < size {
            while cursor < size && self.is_whitespace_code_point(self.character_at_byte(cursor)) {
                cursor = cursor + self.char_width_at(cursor)
                position = position + 1
            }

            if cursor >= size {
                break
            }

            let word_start: usize = position
            while cursor < size && !self.is_whitespace_code_point(self.character_at_byte(cursor)) {
                cursor = cursor + self.char_width_at(cursor)
                position = position + 1
            }

            result.push(self.slice(word_start, position - word_start))
        }

        return result.to_array()
    }

    # 严格宿主切片：越界区间由宿主结构化失败，不做任何截断。
    # 索引单位是标量（码点）计数，载体为 `usize`：索引空间由 std 合同定义，
    # 目标 VM 的槽位宽度只在 adaptor provider 内部窄化，不回流到作者面。
    # 各 lane 用自身宿主实现覆盖；默认实现按标量边界逐字节拷贝，越界显式失败。
    [host_contract]
    micro host_slice(self, start: usize, count: usize) -> utf8 {
        # 单趟扫描同时定位起止字节并校验码点边界，替代重复的 length/byte_offset 全量扫描。
        let total_bytes: usize = self._repr.length()
        let mut byte_index: usize = 0
        let mut scalar_index: usize = 0
        let mut start_byte: usize = total_bytes
        let mut end_byte: usize = total_bytes
        let mut found_start: bool = false
        let mut found_end: bool = false
        if count == 0 {
            if start > 0 {
                # 仍需校验起点不越界：走到第 start 个码点或串尾。
                while byte_index < total_bytes && scalar_index < start {
                    let width: usize = self.char_width_at(byte_index)
                    if width == 0 {
                        break
                    }
                    byte_index = byte_index + width
                    scalar_index = scalar_index + 1
                }
                if scalar_index < start {
                    std::types::panic("Utf8Text host_slice 越界：start/count 超出标量范围")
                }
            }
            return ""
        }
        while byte_index < total_bytes {
            if scalar_index == start && !found_start {
                start_byte = byte_index
                found_start = true
            }
            if scalar_index == start + count {
                end_byte = byte_index
                found_end = true
                break
            }
            let width: usize = self.char_width_at(byte_index)
            if width == 0 {
                break
            }
            byte_index = byte_index + width
            scalar_index = scalar_index + 1
        }
        if !found_start && scalar_index == start {
            start_byte = byte_index
            found_start = true
        }
        if !found_end && scalar_index == start + count {
            end_byte = byte_index
            found_end = true
        }
        if !found_start || !found_end {
            std::types::panic("Utf8Text host_slice 越界：start/count 超出标量范围")
        }
        let mut bytes: ArrayList<u8> = ArrayList::new(end_byte - start_byte)
        let mut index: usize = start_byte
        while index < end_byte {
            bytes.push(self._repr⁅index⁆)
            index = index + 1
        }

        return Utf8Text { _repr: bytes.to_array() }
    }

    # 总函数（total）：`start` / `count` 越界时静默截断，绝不向调用方暴露失败。
    # 这里显式 clamp 成有效标量区间后再调严格宿主切片——
    # 宿主对越界区间结构化失败，兜底责任在本函数，不在宿主。
    [host_contract]
    micro slice(self, start: usize, count: usize) -> utf8 {
        if count == 0 {
            return ""
        }
        # 码点数不超过字节数：start=0 且 count 覆盖全部字节时必为整串，无需先数标量。
        if start == 0 && count >= self._repr.length() {
            return self
        }
        let scalar_length: usize = self.length()
        let mut begin: usize = start
        if begin > scalar_length {
            begin = scalar_length
        }

        let remaining: usize = scalar_length - begin
        let mut take: usize = count
        if take > remaining {
            take = remaining
        }
        if begin == 0 && take == scalar_length {
            return self
        }

        return self.host_slice(begin, take)
    }

    # 严格路径：`start` 超过长度或 `count` 超过剩余标量数时返回 `None`，不做截断。
    # `count` 只用比较、不与 `start` 相加，因此不存在整数溢出路径。
    micro try_slice(self, start: usize, count: usize) -> Option<utf8> {
        let scalar_length: usize = self.length()
        if start > scalar_length {
            return None
        }

        if count > scalar_length - start {
            return None
        }

        return Some(self.host_slice(start, count))
    }

    private micro byte_offset(self, char_index: usize) -> usize {
        let mut byte_index: usize = 0
        let mut current_char: usize = 0
        while byte_index < self._repr.length() && current_char < char_index {
            let width: usize = self.char_width_at(byte_index)
            if width == 0 {
                return byte_index
            }

            byte_index = byte_index + width
            current_char = current_char + 1
        }

        return byte_index
    }

    # Unicode `White_Space` 判定。码点数据来自 `unicode.types`（UCD 16.0.0，脚本生成），
    # `std` 不内嵌随 UCD 版本漂移的属性表，只保留这段稳定查表算法。
    # 空白集合：U+0009–U+000D、U+0020、U+0085、U+00A0、U+1680、U+2000–U+200A、
    # U+2028、U+2029、U+202F、U+205F、U+3000；U+200B 与 U+FEFF 不是空白。
    private micro is_whitespace_code_point(self, value: char) -> bool {
        let code: u32 = value as u32
        # ASCII 空白直接按码点判定，避免 trim 等逐码点循环为每个字符重建 UCD 区间表。
        if code < 0x80 {
            return code == 0x20 || (code >= 0x09 && code <= 0x0D)
        }
        let ranges: [char] = unicode::types::unicode_white_space_ranges()
        let mut low: usize = 0
        let mut high: usize = ranges.length() / 2
        while low < high {
            let mid: usize = (low + high) / 2
            let start: u32 = ranges⁅mid * 2⁆ as u32
            let end: u32 = ranges⁅mid * 2 + 1⁆ as u32
            if code < start {
                high = mid
            }
            else if code > end {
                low = mid + 1
            }
            else {
                return true
            }
        }

        return false
    }

    private micro index_of_repr(self, value: utf8) -> Option<usize> {
        if value._repr.length() == 0 {
            return Some(0)
        }

        if value._repr.length() > self._repr.length() {
            return None
        }

        let mut offset: usize = 0
        while offset + value._repr.length() <= self._repr.length() {
            let mut matched: bool = true
            let mut inner: usize = 0
            while inner < value._repr.length() {
                if self._repr⁅offset + inner⁆ != value._repr⁅inner⁆ {
                    matched = false
                    break
                }

                inner = inner + 1
            }

            if matched {
                let mut char_index: usize = 0
                let mut byte_index: usize = 0
                while byte_index < offset {
                    byte_index = byte_index + self.char_width_at(byte_index)
                    char_index = char_index + 1
                }

                return Some(char_index)
            }

            offset = offset + self.char_width_at(offset)
        }

        return None
    }

    micro chars(self) -> Utf8Iterator {
        return Utf8Iterator::new(self)
    }
}

imply Utf8Text: std::iterator::IntoIterator {
    type Item = char;
    type Iter = Utf8Iterator;

    micro into_iterator(self): Utf8Iterator {
        return self.chars()
    }
}

imply Utf8Text {
    private micro equals_repr(self, other_repr: [u8]) -> bool {
        if self._repr.length() != other_repr.length() {
            return false
        }
        let mut index: usize = 0
        while index < self._repr.length() {
            if self._repr⁅index⁆ != other_repr⁅index⁆ {
                return false
            }
            index = index + 1
        }
        return true
    }

    # 字节级前缀比对：`start` 必须是码点边界；`needle` 是完整 UTF-8 编码串，
    # 整段命中即码点序列相同（UTF-8 自同步，不会跨码点误配）。
    private micro byte_prefix_at(self, start: usize, needle: [u8]) -> bool {
        if start + needle.length() > self._repr.length() {
            return false
        }

        let mut index: usize = 0
        while index < needle.length() {
            if self._repr⁅start + index⁆ != needle⁅index⁆ {
                return false
            }

            index = index + 1
        }

        return true
    }

    private micro concat_repr(self, other: utf8) -> utf8 {
        let mut bytes: ArrayList<u8> = ArrayList::new(self._repr.length() + other._repr.length())
        let mut index: usize = 0
        while index < self._repr.length() {
            bytes.push(self._repr⁅index⁆)
            index = index + 1
        }

        index = 0
        while index < other._repr.length() {
            bytes.push(other._repr⁅index⁆)
            index = index + 1
        }

        return Utf8Text { _repr: bytes.to_array() }
    }
}

# 0 基码点索引合同：`⁅ ⁆` 的元素是 `char`，与序数 `[ ]`（1 基码点）同源，
# 只差基址；读取委托 `character_at`，写入按码点重建内部存储（不做字节近似）。
# 字节访问是独立显式视图：`bytes` / `byte_at` / `byte_length`，不经本算子。
# `char` 是 32 位无符号码位（Unicode 标量）：astral 标量（U+10000 以上）按完整码位
# 读写，UTF-8 编码为 4 字节；索引口径仍是码点，与字节视图分离。
imply Utf8Text: std::operator::Cardinal {
    type Element = char;
    type Index = usize;

    # 0 基码点读取，单次 O(n)；越界结构化失败。元素个数与 `length()` 码点计数一致。
    suffix `⁅ ⁆`(self, offset: usize): char {
        return self.character_at(offset)
    }

    # 0 基码点写入：与序数 `[ ]=` 同源，按码点重建内部存储（单标量替换单标量，
    # 元素个数不变、字节长度可变）。越界结构化失败。
    suffix `⁅ ⁆=`(mut self, offset: usize, value: char): unit {
        if offset >= self.length() {
            std::types::panic("Utf8Text ⁅ ⁆= 越界：offset 超出码点个数")
        }

        # 定位到该码点的字节边界，三段字节拼接重建：前缀 + 新码点编码 + 后缀。
        # 与序数 `[ ]=` 同源，不做字节近似；单个标量替换单个标量，元素个数不变。
        let start: usize = self.byte_offset(offset)
        let end: usize = self.byte_offset(offset + 1)
        let replacement: Utf8Text = encode_char_as_utf8(value)
        let mut bytes: ArrayList<u8> = ArrayList::new(self._repr.length())
        let mut index: usize = 0
        while index < start {
            bytes.push(self._repr⁅index⁆)
            index = index + 1
        }

        index = 0
        while index < replacement._repr.length() {
            bytes.push(replacement._repr⁅index⁆)
            index = index + 1
        }

        index = end
        while index < self._repr.length() {
            bytes.push(self._repr⁅index⁆)
            index = index + 1
        }

        self._repr = bytes.to_array()
    }

    # 与 `⁅ ⁆` 同源：命名方法形态，互为委托。
    micro get_cardinal(self, offset: usize): char {
        return self.character_at(offset)
    }

    # 与 `⁅ ⁆=` 同源：命名方法形态，互为委托。
    micro set_cardinal(mut self, offset: usize, value: char): unit {
        self⁅offset⁆ = value
    }
}

# 1 基序数读写合同：`[ ]` / `[ ]=` 与同源的 `get` / `set`，索引空间是 Unicode
# 标量（码点）。定位第 index 个字符必须从头扫描，单次 O(n)——只用于偶发单点
# 查询；顺序扫描一律用 `byte_indicates` / `Utf8Iterator`（均摊 O(1) 前进），
# 把 `text[index]` 放进循环就是 O(n²)，热路径禁止。`Index` 取 `isize`（负数落入
# 越界判定，下标结构化失败、可恢复形态走 `get`）；实际访问委托 `character_at`，
# 本 impl 不内联解码。
imply Utf8Text: std::operator::Ordinal {
    type Index = isize;
    type Element = char;

    # 序数 1 基，裸 `char` 读取；越界结构化失败。单次 O(n)。
    suffix `[ ]`(self, ordinal: isize): char {
        if ordinal < 1 || ordinal > self.length() as isize {
            std::types::panic("Ordinal [ ] 越界：序数超出 [1, 元素个数]")
        }

        return self.character_at((ordinal - 1) as usize)
    }

    # 命名读路径：可恢复形态，越界返回 `None`。单次 O(n)。
    micro get(self, ordinal: isize): Option<char> {
        if ordinal < 1 || ordinal > self.length() as isize {
            return None
        }

        return Some(self.character_at((ordinal - 1) as usize))
    }

    # 按标量写入 `char`：新旧字符的 UTF-8 宽度可以不同，委托 0 基码点写入重建内部
    # 存储；替换一个标量为一个标量，元素个数不变，字节长度可变。越界结构化失败。
    # 与 `⁅ ⁆=` 同源，本 impl 不重复实现重建逻辑。
    suffix `[ ]=`(mut self, ordinal: isize, value: char): unit {
        if ordinal < 1 || ordinal > self.length() as isize {
            std::types::panic("Ordinal [ ]= 越界：序数超出 [1, 元素个数]")
        }

        self.set_cardinal((ordinal - 1) as usize, value)
    }

    # 与 `[ ]=` 同源：命名方法形态，互为委托。
    micro set(mut self, ordinal: isize, value: char): unit {
        self[ordinal] = value
    }
}

# ── 线性扫描迭代器 ─────────────────────────────────────────────
# `byte_indicates`：一次线性扫描同时产出字节偏移与字符（`(usize, char)` 二元组）。
# 总代价 O(n)、均摊 O(1)/元素（解出字符后直接跳过整个码点，不重新从头扫）；
# 产出的偏移是字节偏移，可直接用于 `slice` / `byte_at`。
structure Utf8ByteIndicator {
    text: &Utf8Text
    offset: usize
    _peek: Option<(usize, char)>
    _peeked: bool
}

micro byte_indicates(text: &Utf8Text) -> Utf8ByteIndicator {
    return Utf8ByteIndicator { text: text, offset: 0, _peek: None, _peeked: false }
}

# 从指定字节偏移起步（切片/回退重扫用）：`offset` 必须落在码点边界；
# 不在边界（指向续字节）或越出字节长度即结构化失败。
micro byte_indicates_from(text: &Utf8Text, offset: usize) -> Utf8ByteIndicator {
    if offset > text.byte_length() {
        std::types::panic("byte_indicates_from 越界：offset 超出字节长度")
    }
    if offset < text.byte_length() {
        let lead: u32 = text.byte_at(offset) as u32
        if (lead & 0xC0) == 0x80 {
            std::types::panic("byte_indicates_from 的 offset 不在码点边界")
        }
    }
    return Utf8ByteIndicator { text: text, offset: offset, _peek: None, _peeked: false }
}

imply Utf8ByteIndicator: std::iterator::Iterator {
    type Item = (usize, char);

    micro next(mut self) -> Option<(usize, char)> {
        if self._peeked {
            self._peeked = false
            let cached: Option<(usize, char)> = self._peek
            let empty: Option<(usize, char)> = None
            self._peek = empty
            return cached
        }

        if self.offset >= self.text.byte_length() {
            return None
        }

        let start: usize = self.offset
        let ch: char = self.text.character_at_byte(start)
        self.offset = self.offset + self.text.char_width_at(start)
        return Some((start, ch))
    }

    # 幂等观察：一格缓存。缓存空时恰好解码一个 `(偏移, 字符)` 存入缓存并推进偏移；
    # 重复调用命中缓存，不再解码、不再推进。
    micro has_next(mut self): bool {
        if !self._peeked {
            if self.offset < self.text.byte_length() {
                let start: usize = self.offset
                let ch: char = self.text.character_at_byte(start)
                self.offset = self.offset + self.text.char_width_at(start)
                self._peek = Some((start, ch))
            }

            self._peeked = true
        }

        return self._peek.is_some()
    }
}

# `char`（32 位无符号码位）的 UTF-8 编码：1 至 4 字节。
# 编码内核收口到 `std.text.encoding`（`encode_char`），与 `Utf8Builder.append` 同源；
# astral 标量（> U+FFFF）按 4 字节编码，不做代理对合成。
# 非 Unicode 标量码位（代理项、> U+10FFFF）在编码边界显式失败，不产出畸形字节。
micro encode_char_as_utf8(code: char): utf8 {
    return Utf8Text::from_bytes_unchecked(encode_char(code))
}

imply Utf8Text: std::operator::Equal {
    infix `==`(self, other: utf8): bool {
        return self.equals_repr(other._repr)
    }

    infix `!=`(self, other: utf8): bool {
        return !(self == other)
    }
}

# 字节序比较：按内部 UTF-8 字节逐字节无符号比较，前缀关系以长度决胜
# （短者为 `Less`）。这是编码字节的字典序，不引入区域规则、大小写折叠或
# Unicode 规范化；返回 `Equal` 当且仅当两侧字节完全相同，与 `==` 一致。
imply Utf8Text: std::operator::Comparable {
    micro compare(self, other: Self): std::operator::Ordering {
        let left: [u8] = self._repr
        let right: [u8] = other._repr
        let left_length: usize = left.length()
        let right_length: usize = right.length()
        let mut limit: usize = right_length
        if left_length < right_length {
            limit = left_length
        }

        let mut index: usize = 0
        while index < limit {
            # 字节按无符号值直接比较：`u8` 的先后即 UTF-8 字节字典序，
            # 不把字节扩宽到其他整数载体来绕开算子。
            if left⁅index⁆ < right⁅index⁆ {
                return std::operator::Ordering.Less
            }
            if left⁅index⁆ > right⁅index⁆ {
                return std::operator::Ordering.Greater
            }
            index = index + 1
        }

        if left_length < right_length {
            return std::operator::Ordering.Less
        }
        if left_length > right_length {
            return std::operator::Ordering.Greater
        }
        return std::operator::Ordering.Equal
    }
}

imply Utf8Text: std::operator::Identical {
    infix `===`(self, other: utf8): bool {
        return self == other
    }

    infix `=!=`(self, other: utf8): bool {
        return self != other
    }
}
