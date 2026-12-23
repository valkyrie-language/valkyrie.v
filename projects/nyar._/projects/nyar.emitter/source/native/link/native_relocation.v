namespace nyar.emitter.native.link;

using nyar.emitter.native.link;
using std.types.{Result};
using std.data.binary.x64;

# 跨节地址关联与重定位写入：由链接层决定 PC 相对基准、节地址和导入槽地址，
# std.data.binary.x64 只提供指令编码、标签偏移查询与字节写入原语。

micro native_link_apply_x64_relocations(
    module: EncodedModule,
    text_rva: u32,
    rdata_offsets: [X64Label],
    rdata_rva: u32,
    data_offsets: [X64Label],
    data_rva: u32,
    iat_rvas: [u32]
) -> Result<[u8], utf8> {
    let mut out: X64ByteWriter = x64_byte_writer()
    out.push_bytes(module.text)
    let min_disp: i64 = 0 - 2147483647 - 1
    let max_disp: i64 = 2147483647
    if !x64_labels_unique(module.labels) {
        return Fail("重复定义 .text 机器标签")
    }
    if !x64_labels_unique(rdata_offsets) {
        return Fail("重复定义 .rdata 机器标签")
    }
    if !x64_labels_unique(data_offsets) {
        return Fail("重复定义 .data 机器标签")
    }
    let mut index: usize = 0
    while index < module.fixups.length() {
        let fixup: X64Fixup = module.fixups⁅index⁆
        match fixup.kind {
            case RipRelativeRData { label }:
                let target_offset: i32 = x64_label_offset(rdata_offsets, label)
                if target_offset < 0 {
                    return Fail("缺少 .rdata 机器标签")
                }
                let instr_end: u32 = fixup.offset + 4 as u32
                let target_rva: u32 = rdata_rva + target_offset as u32
                let rip: u32 = text_rva + instr_end
                let delta: i64 = target_rva as i64 - rip as i64
                if delta < min_disp || delta > max_disp {
                    return Fail(".rdata rip-relative 溢出")
                }
                out.overwrite_u32_le(fixup.offset as usize, (delta as i32) as u32)
            case RipRelativeData { label }:
                let target_offset: i32 = x64_label_offset(data_offsets, label)
                if target_offset < 0 {
                    return Fail("缺少 .data 机器标签")
                }
                let instr_end: u32 = fixup.offset + 4 as u32
                let target_rva: u32 = data_rva + target_offset as u32
                let rip: u32 = text_rva + instr_end
                let delta: i64 = target_rva as i64 - rip as i64
                if delta < min_disp || delta > max_disp {
                    return Fail(".data rip-relative 溢出")
                }
                out.overwrite_u32_le(fixup.offset as usize, (delta as i32) as u32)
            case ImportSlot { slot }:
                if slot >= iat_rvas.length() {
                    return Fail("导入槽不存在：{slot}")
                }
                let iat_rva: u32 = iat_rvas⁅slot⁆
                let instr_end: u32 = fixup.offset + 4 as u32
                let rip: u32 = text_rva + instr_end
                let delta: i64 = iat_rva as i64 - rip as i64
                if delta < min_disp || delta > max_disp {
                    return Fail("IAT rip-relative 溢出")
                }
                out.overwrite_u32_le(fixup.offset as usize, (delta as i32) as u32)
            case TextRelative { label }:
                let target_offset: i32 = x64_label_offset(module.labels, label)
                if target_offset < 0 {
                    return Fail("缺少 .text 机器标签")
                }
                let instr_end: u32 = fixup.offset + 4 as u32
                let delta: i64 = target_offset as i64 - instr_end as i64
                if delta < min_disp || delta > max_disp {
                    return Fail(".text 相对跳转溢出")
                }
                out.overwrite_u32_le(fixup.offset as usize, (delta as i32) as u32)
            else:
                ()
        }
        index = index + 1
    }
    return Fine(out.finish())
}