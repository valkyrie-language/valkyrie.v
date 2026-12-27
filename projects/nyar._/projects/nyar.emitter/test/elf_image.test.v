namespace nyar.emitter.native.link;

using nyar.emitter.native.link;
using nyar.emitter.native.x64.assembly.{
    X64AssemblyItem, X64EncodedModule, X64TargetReference, RData,
    x64_assemble, Instruction, LeaReference
};
using nyar.emitter.native.x64.{native_x64_module_emitter, NativeX64Artifact, NativeX64ModuleEmitter};
using std.data.binary.x64.{Ret, Rax};
using std.data.binary.{LabelId, data_label_id};
using std.types.{Result, Fine, Fail};

# ELF64 目标文件镜像装配的字节/结构读回证据。

micro elf_test_u16(bytes: [u8], offset: usize) -> u16 {
    return (bytes⁅offset⁆ as u16) | ((bytes⁅offset + 1⁆ as u16) << 8)
}

micro elf_test_u32(bytes: [u8], offset: usize) -> u32 {
    let b0: u32 = bytes⁅offset⁆ as u32
    let b1: u32 = bytes⁅offset + 1⁆ as u32
    let b2: u32 = bytes⁅offset + 2⁆ as u32
    let b3: u32 = bytes⁅offset + 3⁆ as u32
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
}

micro elf_test_u64(bytes: [u8], offset: usize) -> u64 {
    let low: u64 = elf_test_u32(bytes, offset) as u64
    let high: u64 = elf_test_u32(bytes, offset + 4) as u64
    return low | (high << 32)
}

micro elf_test_minimal_artifact() -> NativeX64Artifact {
    let mut builder: NativeX64ModuleEmitter = native_x64_module_emitter()
    let entry: LabelId = data_label_id(1 as u32)
    builder.label(entry)
    builder.push(Ret)
    match builder.finish(entry, []) {
        case Fine(artifact): artifact
        case Fail(error): panic("x64 发射不应失败：" ++ error)
    }
}

[test]
micro test_elf_image_writes_elf64_header_and_text_section() -> unit {
    let artifact: NativeX64Artifact = elf_test_minimal_artifact()
    let symbols: [Elf64SymbolRecord] = [
        Elf64SymbolRecord { name: "fact", info: (((1 as u32) << 4) | 2) as u8, section: 1 as u16, value: 0 as u64, size: 0 as u64 }
    ]
    let image: [u8] = match elf_build_relocatable_object(
        artifact.encoded,
        artifact.rdata,
        artifact.data,
        artifact.rdata_labels,
        artifact.data_labels,
        artifact.text_ptr_fixups,
        symbols
    ) {
        case Fine(bytes): bytes
        case Fail(error): panic("ELF 目标文件装配不应失败：" ++ error)
    }

    if image.length() < 64 {
        panic("ELF 映像至少应容纳 64 字节头")
    }
    if image⁅0⁆ != 0x7F as u8 || image⁅1⁆ != 69 as u8 || image⁅2⁆ != 76 as u8 || image⁅3⁆ != 70 as u8 {
        panic("e_ident 魔数应为 \\17F ELF")
    }
    if image⁅4⁆ != 2 as u8 { panic("EI_CLASS 应为 ELFCLASS64") }
    if image⁅5⁆ != 1 as u8 { panic("EI_DATA 应为 ELFDATA2LSB") }
    if image⁅6⁆ != 1 as u8 { panic("EI_VERSION 应为 EV_CURRENT") }
    if elf_test_u16(image, 16) != 1 as u16 { panic("e_type 应为 ET_REL") }
    if elf_test_u16(image, 18) != 62 as u16 { panic("e_machine 应为 EM_X86_64") }
    if elf_test_u64(image, 24) != 0 as u64 { panic("ET_REL 不应设置入口地址") }
    if elf_test_u64(image, 32) != 0 as u64 { panic("ET_REL 不应设置程序头偏移") }
    let shoff: u64 = elf_test_u64(image, 40)
    if shoff == 0 as u64 { panic("节头表偏移不应为零") }
    if elf_test_u16(image, 52) != 64 as u16 { panic("e_ehsize 应为 64") }
    if elf_test_u16(image, 58) != 64 as u16 { panic("e_shentsize 应为 64") }
    if elf_test_u16(image, 60) != 7 as u16 { panic("节数量应为 7（含空节）") }
    if elf_test_u16(image, 62) != 6 as u16 { panic("e_shstrndx 应指向 .shstrtab") }

    # .text 节头（索引 1）：标志 ALLOC|EXEC，长度为单条 Ret。
    let text_header: usize = shoff as usize + 64
    let text_flags: u64 = elf_test_u64(image, text_header + 8)
    if text_flags != 6 as u64 { panic(".text 标志应为 ALLOC|EXEC") }
    let text_size: u64 = elf_test_u64(image, text_header + 32)
    if text_size != 1 as u64 { panic(".text 长度应为单条 Ret") }
    let text_offset: u64 = elf_test_u64(image, text_header + 24)
    if image⁅text_offset as usize⁆ != 0xC3 as u8 { panic(".text 首字节应为 Ret(0xC3)") }

    # .symtab（索引 4）应容纳空符号 + 一个导出符号。
    let symtab_header: usize = shoff as usize + 4 * 64
    let symtab_size: u64 = elf_test_u64(image, symtab_header + 32)
    if symtab_size != 48 as u64 { panic(".symtab 应容纳 2 个 24 字节符号") }
}

[test]
micro test_elf_image_rejects_absolute_code_pointer_fixup() -> unit {
    let mut builder: NativeX64ModuleEmitter = native_x64_module_emitter()
    let entry: LabelId = data_label_id(1 as u32)
    let slot: LabelId = data_label_id(2 as u32)
    builder.label(entry)
    builder.push(Ret)
    builder.add_rdata_text_ptr(slot, entry)
    let artifact: NativeX64Artifact = match builder.finish(entry, []) {
        case Fine(value): value
        case Fail(error): panic("x64 发射不应失败：" ++ error)
    }
    match elf_build_relocatable_object(
        artifact.encoded,
        artifact.rdata,
        artifact.data,
        artifact.rdata_labels,
        artifact.data_labels,
        artifact.text_ptr_fixups,
        []
    ) {
        case Fine(_): panic("绝对代码指针应在 ELF 目标文件中结构化失败")
        case Fail(error):
            if !error.contains("基址重定位") {
                panic("拒绝原因应指明缺少基址重定位：" ++ error)
            }
    }
}

[test]
micro test_elf_image_rejects_missing_reference_label() -> unit {
    let missing: LabelId = data_label_id(9 as u32)
    let module: X64EncodedModule = match x64_assemble([
        LeaReference { dst: Rax, reference: X64TargetReference { kind: RData, label: missing } },
        Instruction { instruction: Ret }
    ]) {
        case Fine(value): value
        case Fail(error): panic("汇编不应失败：" ++ error)
    }
    # 引用一个未登记到 rdata/data/text 表的标签：由中性重定位层结构化失败。
    match elf_build_relocatable_object(module, [], [], [], [], [], []) {
        case Fine(_): panic("缺少引用标签应结构化失败")
        case Fail(error):
            if !error.contains("标签") {
                panic("失败原因应指出缺失标签：" ++ error)
            }
    }
}

# ── ET_EXEC 静态可执行映像读回证据 ────────────────────────────────────────────

micro elf_exec_test_one_segment_artifact() -> NativeX64Artifact {
    let mut builder: NativeX64ModuleEmitter = native_x64_module_emitter()
    let entry: LabelId = data_label_id(1 as u32)
    builder.label(entry)
    builder.push(Ret)
    match builder.finish(entry, []) {
        case Fine(artifact): artifact
        case Fail(error): panic("x64 发射不应失败：" ++ error)
    }
}

micro elf_exec_test_executable_symbols() -> [Elf64SymbolRecord] {
    return [
        Elf64SymbolRecord { name: "_start", info: (((1 as u32) << 4) | 2) as u8, section: 1 as u16, value: 0 as u64, size: 0 as u64 }
    ]
}

# 最小静态映像：ET_EXEC 头、e_entry 落在 .text 段虚拟地址，单个 R|X PT_LOAD 覆盖 .text。
[test]
micro test_elf_image_executable_writes_header_entry_and_text_segment() -> unit {
    let artifact: NativeX64Artifact = elf_exec_test_one_segment_artifact()
    let image: [u8] = match elf_build_executable_image(
        artifact.encoded,
        artifact.rdata,
        artifact.data,
        artifact.rdata_labels,
        artifact.data_labels,
        artifact.text_ptr_fixups,
        elf_exec_test_executable_symbols(),
        0 as u64
    ) {
        case Fine(bytes): bytes
        case Fail(error): panic("ELF 静态映像装配不应失败：" ++ error)
    }

    if image.length() < 64 {
        panic("ELF 映像至少应容纳 64 字节头")
    }
    if image⁅0⁆ != 0x7F as u8 || image⁅1⁆ != 69 as u8 || image⁅2⁆ != 76 as u8 || image⁅3⁆ != 70 as u8 {
        panic("e_ident 魔数应为 \\17F ELF")
    }
    if image⁅4⁆ != 2 as u8 { panic("EI_CLASS 应为 ELFCLASS64") }
    if image⁅5⁆ != 1 as u8 { panic("EI_DATA 应为 ELFDATA2LSB") }
    if image⁅6⁆ != 1 as u8 { panic("EI_VERSION 应为 EV_CURRENT") }
    if elf_test_u16(image, 16) != 2 as u16 { panic("e_type 应为 ET_EXEC") }
    if elf_test_u16(image, 18) != 62 as u16 { panic("e_machine 应为 EM_X86_64") }

    # 单段布局：程序头紧跟 ELF 头（偏移 64），.text 按 4 KiB 对齐到文件偏移 4096。
    let text_offset: u64 = 4096 as u64
    let text_vaddr: u64 = 0x401000 as u64
    let entry: u64 = elf_test_u64(image, 24)
    if entry != text_vaddr { panic("e_entry 应等于 .text 段虚拟地址，实际：" ++ entry) }
    if elf_test_u64(image, 32) != 64 as u64 { panic("e_phoff 应指向紧随 ELF 头的程序头表") }
    if elf_test_u16(image, 52) != 56 as u16 { panic("e_phentsize 应为 56") }
    if elf_test_u16(image, 54) != 1 as u16 { panic("最小映像应只有 1 个 PT_LOAD 段") }
    let shoff: u64 = elf_test_u64(image, 40)
    if shoff == 0 as u64 { panic("ET_EXEC 节头表偏移不应为零") }

    # 程序头 0（偏移 64）：PT_LOAD、R|X、文件偏移/虚拟地址/长度对齐。
    let phdr: usize = 64
    if elf_test_u32(image, phdr) != 1 as u32 { panic("p_type 应为 PT_LOAD") }
    if elf_test_u32(image, phdr + 4) != 5 as u32 { panic(".text 段权限应为 R|X") }
    if elf_test_u64(image, phdr + 8) != text_offset { panic("p_offset 应等于 .text 文件偏移") }
    if elf_test_u64(image, phdr + 16) != text_vaddr { panic("p_vaddr 应等于 .text 虚拟地址") }
    if elf_test_u64(image, phdr + 32) != 1 as u64 { panic("p_filesz 应为单条 Ret") }
    if elf_test_u64(image, phdr + 40) != 1 as u64 { panic("p_memsz 应等于 p_filesz") }
    if elf_test_u64(image, phdr + 48) != 4096 as u64 { panic("p_align 应为 4 KiB") }
    if image⁅text_offset as usize⁆ != 0xC3 as u8 { panic(".text 首字节应为 Ret(0xC3)") }
}

# 含 .rdata 与 .data 的映像：三个 PT_LOAD 段，分别 R|X / R / R|W，段内地址与偏移页对齐一致。
[test]
micro test_elf_image_executable_emits_three_segments_for_rdata_and_data() -> unit {
    let mut builder: NativeX64ModuleEmitter = native_x64_module_emitter()
    let entry: LabelId = data_label_id(1 as u32)
    let rdata_label: LabelId = data_label_id(2 as u32)
    let data_label: LabelId = data_label_id(3 as u32)
    builder.label(entry)
    builder.push(Ret)
    builder.add_rdata(rdata_label, [0x10 as u8, 0x20 as u8, 0x30 as u8, 0x40 as u8])
    builder.add_data(data_label, [1 as u8, 2 as u8, 3 as u8, 4 as u8])
    let artifact: NativeX64Artifact = match builder.finish(entry, []) {
        case Fine(value): value
        case Fail(error): panic("x64 发射不应失败：" ++ error)
    }

    let image: [u8] = match elf_build_executable_image(
        artifact.encoded,
        artifact.rdata,
        artifact.data,
        artifact.rdata_labels,
        artifact.data_labels,
        artifact.text_ptr_fixups,
        elf_exec_test_executable_symbols(),
        0 as u64
    ) {
        case Fine(bytes): bytes
        case Fail(error): panic("ELF 静态映像装配不应失败：" ++ error)
    }

    if elf_test_u16(image, 54) != 3 as u16 { panic("含 .rdata/.data 的映像应有 3 个 PT_LOAD 段") }

    # 段 0：.text R|X，文件偏移 4096，虚拟地址 0x401000，长度 1。
    let text_phdr: usize = 64
    if elf_test_u32(image, text_phdr) != 1 as u32 { panic("段 0 p_type 应为 PT_LOAD") }
    if elf_test_u32(image, text_phdr + 4) != 5 as u32 { panic("段 0 权限应为 R|X") }
    if elf_test_u64(image, text_phdr + 8) != 4096 as u64 { panic("段 0 p_offset 应为 4096") }
    if elf_test_u64(image, text_phdr + 16) != 0x401000 as u64 { panic("段 0 p_vaddr 应为 0x401000") }
    if elf_test_u64(image, text_phdr + 32) != 1 as u64 { panic("段 0 p_filesz 应为单条 Ret") }

    # 段 1：.rdata R，文件偏移 8192，虚拟地址 0x402000，长度 5（4 字节数据 + 尾部 NUL）。
    let rdata_phdr: usize = 64 + 56
    if elf_test_u32(image, rdata_phdr) != 1 as u32 { panic("段 1 p_type 应为 PT_LOAD") }
    if elf_test_u32(image, rdata_phdr + 4) != 4 as u32 { panic("段 1 权限应为 R") }
    if elf_test_u64(image, rdata_phdr + 8) != 8192 as u64 { panic("段 1 p_offset 应为 8192") }
    if elf_test_u64(image, rdata_phdr + 16) != 0x402000 as u64 { panic("段 1 p_vaddr 应为 0x402000") }
    if elf_test_u64(image, rdata_phdr + 32) != 5 as u64 { panic("段 1 p_filesz 应为 rdata 长度 5") }

    # 段 2：.data R|W，文件偏移 12288，虚拟地址 0x403000，长度 4。
    let data_phdr: usize = 64 + 2 * 56
    if elf_test_u32(image, data_phdr) != 1 as u32 { panic("段 2 p_type 应为 PT_LOAD") }
    if elf_test_u32(image, data_phdr + 4) != 6 as u32 { panic("段 2 权限应为 R|W") }
    if elf_test_u64(image, data_phdr + 8) != 12288 as u64 { panic("段 2 p_offset 应为 12288") }
    if elf_test_u64(image, data_phdr + 16) != 0x403000 as u64 { panic("段 2 p_vaddr 应为 0x403000") }
    if elf_test_u64(image, data_phdr + 32) != 4 as u64 { panic("段 2 p_filesz 应为 data 长度 4") }
}

# 绝对代码指针（文本外指针槽）在静态映像中结构化失败，不回退 PE 基址模型。
[test]
micro test_elf_image_executable_rejects_absolute_code_pointer_fixup() -> unit {
    let mut builder: NativeX64ModuleEmitter = native_x64_module_emitter()
    let entry: LabelId = data_label_id(1 as u32)
    let slot: LabelId = data_label_id(2 as u32)
    builder.label(entry)
    builder.push(Ret)
    builder.add_rdata_text_ptr(slot, entry)
    let artifact: NativeX64Artifact = match builder.finish(entry, []) {
        case Fine(value): value
        case Fail(error): panic("x64 发射不应失败：" ++ error)
    }
    match elf_build_executable_image(
        artifact.encoded,
        artifact.rdata,
        artifact.data,
        artifact.rdata_labels,
        artifact.data_labels,
        artifact.text_ptr_fixups,
        [],
        0 as u64
    ) {
        case Fine(_): panic("绝对代码指针应在 ELF 静态映像中结构化失败")
        case Fail(error):
            if !error.contains("基址重定位") {
                panic("拒绝原因应缺少固定基址重定位：" ++ error)
            }
    }
}
