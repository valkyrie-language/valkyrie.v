namespace nyar.emitter.native.link;

using nyar.emitter.native.link;
using std.data.binary.pe;

# 目标制品格式校验：调用宿主只询问结果是否可交付，不自行检查容器魔数。
# 当前原生可交付容器为 PE 映像，校验 DOS 头与 PE 签名偏移均在边界内。

micro native_pe_artifact_valid(bytes: [u8]) -> bool {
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