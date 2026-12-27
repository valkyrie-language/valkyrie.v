namespace nyar.emitter.native.link;

using nyar.emitter.native.link;
using nyar.emitter.native.x64.assembly.{X64EncodedModule, X64Fixup, X64FixupKind, X64FixupSubject, X64TargetReference, X64TargetReferenceKind, Text, RData, Data, RipRelative, TextRelative, ImportSlot, Reference, Import};
using nyar.emitter.native.x64.program.{X64ImportRequest, X64ImportId};
using std.data.binary.{DataLabel, data_label_offset, data_labels_unique, DataByteBuffer, data_byte_buffer};
using std.types.{Result, Fine, Fail, Option, Some, None};

# 跨节地址关联与重定位写入：由链接层决定 PC 相对基准、节地址和导入槽地址。
# 结构化标签/引用/导入身份来自目标汇编层，通用字节回填来自 std.data.binary。

micro native_link_import_slot(imports: [X64ImportRequest], import_id_value: u32) -> Option<u32> {
    let mut index: usize = 0
    while index < imports.length() {
        if imports⁅index⁆.id.value == import_id_value {
            return Some(index as u32)
        }
        index = index + 1
    }
    return None
}

micro native_link_apply_x64_relocations(
    module: X64EncodedModule,
    imports: [X64ImportRequest],
    text_rva: u32,
    rdata_offsets: [DataLabel],
    rdata_rva: u32,
    data_offsets: [DataLabel],
    data_rva: u32,
    iat_rvas: [u32]
) -> Result<[u8], utf8> {
    let mut out: DataByteBuffer = data_byte_buffer()
    out.push_bytes(module.text)
    if !data_labels_unique(module.labels) {
        return Fail("重复定义 .text 机器标签")
    }
    if !data_labels_unique(rdata_offsets) {
        return Fail("重复定义 .rdata 机器标签")
    }
    if !data_labels_unique(data_offsets) {
        return Fail("重复定义 .data 机器标签")
    }
    let mut index: usize = 0
    while index < module.fixups.length() {
        let fixup: X64Fixup = module.fixups⁅index⁆
        match fixup.subject {
            case Reference { reference }:
                match fixup.kind {
                    case RipRelative:
                        let mut target_offset: u32 = 0 as u32
                        match reference.kind {
                            case RData:
                                match data_label_offset(rdata_offsets, reference.label) {
                                    case Some(offset): target_offset = offset
                                    case None: return Fail("缺少 .rdata 机器标签")
                                }
                            case Data:
                                match data_label_offset(data_offsets, reference.label) {
                                    case Some(offset): target_offset = offset
                                    case None: return Fail("缺少 .data 机器标签")
                                }
                            case Text:
                                match data_label_offset(module.labels, reference.label) {
                                    case Some(offset): target_offset = offset
                                    case None: return Fail("缺少 .text 机器标签")
                                }
                        }
                        let instr_end: u32 = fixup.offset + 4 as u32
                        let target_rva: u32 = match reference.kind {
                            case RData: rdata_rva + target_offset
                            case Data: data_rva + target_offset
                            case Text: text_rva + target_offset
                        }
                        let rip: u32 = text_rva + instr_end
                        let delta: i64 = target_rva as i64 - rip as i64
                        if delta < -2147483648 as i64 || delta > 2147483647 as i64 {
                            return Fail("rip-relative 位移溢出")
                        }
                        match out.overwrite_u32_le(fixup.offset as usize, (delta as i32) as u32) {
                            case Fine(_): ()
                            case Fail(error): return Fail(error)
                        }
                    case TextRelative:
                        match data_label_offset(module.labels, reference.label) {
                            case Some(target_offset):
                                let instr_end: u32 = fixup.offset + 4 as u32
                                let delta: i64 = target_offset as i64 - instr_end as i64
                                if delta < -2147483648 as i64 || delta > 2147483647 as i64 {
                                    return Fail(".text 相对跳转溢出")
                                }
                                match out.overwrite_u32_le(fixup.offset as usize, (delta as i32) as u32) {
                                    case Fine(_): ()
                                    case Fail(error): return Fail(error)
                                }
                            case None:
                                return Fail("缺少 .text 机器标签")
                        }
                    case ImportSlot:
                        return Fail("引用修复不能使用导入槽种类")
                }
            case Import { import_id }:
                match fixup.kind {
                    case ImportSlot:
                        match native_link_import_slot(imports, import_id.value) {
                            case Some(slot):
                                if slot as usize >= iat_rvas.length() {
                                    return Fail("导入槽不存在：{slot}")
                                }
                                let iat_rva: u32 = iat_rvas⁅slot as usize⁆
                                let instr_end: u32 = fixup.offset + 4 as u32
                                let rip: u32 = text_rva + instr_end
                                let delta: i64 = iat_rva as i64 - rip as i64
                                if delta < -2147483648 as i64 || delta > 2147483647 as i64 {
                                    return Fail("IAT rip-relative 溢出")
                                }
                                match out.overwrite_u32_le(fixup.offset as usize, (delta as i32) as u32) {
                                    case Fine(_): ()
                                    case Fail(error): return Fail(error)
                                }
                            case None:
                                return Fail("缺少导入声明：{import_id.value}")
                        }
                    else:
                        return Fail("导入修复必须使用导入槽种类")
                }
        }
        index = index + 1
    }
    return Fine(out.finish())
}