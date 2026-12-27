namespace nyar.emitter.native.link;

using nyar.emitter.native.link;
using nyar.emitter.native.x64.{NativeX64Artifact, NativeX64Export};
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.data.binary.{data_label_offset};

# ELF64 容器装配层：消费容器中立的 NativeX64Artifact，产出 ET_REL 可重定位目标文件字节。
# 本层只做产物到 ELF 符号身份的转换与能力边界收口；PE 装配路径仍归 pe_image/pe_link，
# 两条容器路径互不引用，Linux 能力不下沉到 Win64/PE 模块。

# 结构化能力账本：covered 为本批已受检覆盖的 ELF 模型，omitted 为明确未实施项。
structure ElfLinkCapability {
    covered: [utf8]
    omitted: [utf8]
}

micro elf_link_capability() -> ElfLinkCapability {
    return ElfLinkCapability {
        covered: [
            "ELF64 e_ident（64 位、小端、当前版本）",
            "ET_REL 可重定位目标文件头（EM_X86_64）",
            "ET_EXEC 静态可执行映像：固定非 PIE 基址、PT_LOAD 程序头与节到段映射",
            "ET_EXEC e_entry 入口虚拟地址、段页对齐与文件偏移/虚拟地址同余",
            ".text/.rdata/.data/.symtab/.strtab/.shstrtab 节与节头表",
            "入口与导出函数符号（STB_GLOBAL/STT_FUNC）",
            "ET_REL 按节内偏移回填；ET_EXEC 按最终映像虚拟地址回填 PC 相对修复项",
            "标签唯一性、绝对代码指针与导入槽引用的结构化失败路径"
        ],
        omitted: [
            "Elf64_Rel/Elf64_Rela 重定位记录（跨节 PC32 仍按已解析偏移写出）",
            "动态链接、外部符号 undefined 条目与 GOT/PLT",
            "位置无关可执行映像（PIE）、共享对象与可重定位段外的绝对重定位",
            ".bss 零初始化节与 NOBITS 节",
            "导出数据符号、版本符号与弱符号",
            "真实 Linux 链接、加载与执行验证（仅完成受检字节/结构写出，未在真机加载运行）"
        ]
    }
}

# 把 Artifact 导出列表转为 ELF 符号记录；缺失标签结构化失败。
micro elf_link_build_symbols(
    artifact: NativeX64Artifact,
    entry_offset: u64
) -> Result<[Elf64SymbolRecord], utf8> {
    let mut symbols: ArrayList<Elf64SymbolRecord> = ArrayList::new(artifact.exports.length() + 1)
    let func_info: u8 = ((elf_bind_global() as u32) * 16 + elf_type_func() as u32) as u8
    symbols.push(Elf64SymbolRecord {
        name: "_start",
        info: func_info,
        section: elf_section_text() as u16,
        value: entry_offset,
        size: 0 as u64
    })
    let mut index: usize = 0
    while index < artifact.exports.length() {
        let export_item: NativeX64Export = artifact.exports⁅index⁆
        match data_label_offset(artifact.encoded.labels, export_item.label) {
            case Some(offset):
                symbols.push(Elf64SymbolRecord {
                    name: export_item.name,
                    info: func_info,
                    section: elf_section_text() as u16,
                    value: offset as u64,
                    size: 0 as u64
                })
            case None:
                return Fail("ELF 导出函数缺少标签：{export_item.name}")
        }
        index = index + 1
    }
    return Fine(symbols.to_array())
}

# 链接为 ELF64 可重定位目标文件。
# 含导入请求的产物本批不登记外部符号重定位，显式失败；不静默回退 PE/Win64。
micro native_elf_link_object(artifact: NativeX64Artifact) -> Result<[u8], utf8> {
    if artifact.imports.length() > 0 {
        return Fail("ELF 目标文件：本批尚未登记外部符号重定位（不回退 PE 导入表模型）")
    }
    let entry_offset: u64 = match data_label_offset(artifact.encoded.labels, artifact.entry_label) {
        case Some(offset): offset as u64
        case None: return Fail("缺少入口标签：{artifact.entry_label.value}")
    }
    let symbols: [Elf64SymbolRecord] = match elf_link_build_symbols(artifact, entry_offset) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    return elf_build_relocatable_object(
        artifact.encoded,
        artifact.rdata,
        artifact.data,
        artifact.rdata_labels,
        artifact.data_labels,
        artifact.text_ptr_fixups,
        symbols
    )
}

# 链接为 ELF64 ET_EXEC 静态可执行映像。
# 含导入请求的产物本批不登记外部符号重定位，显式失败；绝对代码指针由映像层结构化拒绝，
# 两条路径都不静默生成伪可执行文件，也不回退 PE/Win64 模型。
micro native_elf_link_executable(artifact: NativeX64Artifact) -> Result<[u8], utf8> {
    if artifact.imports.length() > 0 {
        return Fail("ELF 静态映像：本批尚未登记外部符号重定位（不回退 PE 导入表模型）")
    }
    let entry_offset: u64 = match data_label_offset(artifact.encoded.labels, artifact.entry_label) {
        case Some(offset): offset as u64
        case None: return Fail("缺少入口标签：{artifact.entry_label.value}")
    }
    let symbols: [Elf64SymbolRecord] = match elf_link_build_symbols(artifact, entry_offset) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    return elf_build_executable_image(
        artifact.encoded,
        artifact.rdata,
        artifact.data,
        artifact.rdata_labels,
        artifact.data_labels,
        artifact.text_ptr_fixups,
        symbols,
        entry_offset
    )
}
