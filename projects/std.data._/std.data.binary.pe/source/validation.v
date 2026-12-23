namespace std.data.binary.pe;

using std.data.binary.pe;

# PE 容器入口校验：只检查 DOS 头、PE 签名偏移与签名边界，不涉及节或装载语义。

micro pe_image_signature_valid(bytes: [u8]) -> bool {
    if bytes.length() < 64 {
        return false
    }
    if bytes⁅0⁆ != 77 as u8 || bytes⁅1⁆ != 90 as u8 {
        return false
    }
    let pe_offset: usize = (bytes⁅60⁆ as usize)
        | ((bytes⁅61⁆ as usize) << 8)
        | ((bytes⁅62⁆ as usize) << 16)
        | ((bytes⁅63⁆ as usize) << 24)
    if pe_offset + 4 > bytes.length() {
        return false
    }
    if bytes⁅pe_offset⁆ != 80 as u8 || bytes⁅pe_offset + 1⁆ != 69 as u8 {
        return false
    }
    if bytes⁅pe_offset + 2⁆ != 0 as u8 || bytes⁅pe_offset + 3⁆ != 0 as u8 {
        return false
    }
    return true
}