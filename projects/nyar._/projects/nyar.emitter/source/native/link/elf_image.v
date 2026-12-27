namespace nyar.emitter.native.link;

using nyar.emitter.native.link;
using nyar.emitter.native.x64.assembly.{X64EncodedModule};
using nyar.emitter.native.x64.{X64TextPointerFixup};
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail};
using std.data.binary.{DataLabel, data_labels_unique};

# ELF64 可重定位目标文件（ET_REL, EM_X86_64）镜像装配。
# 本层只消费容器中立的 x86-64 发射产物与结构化标签/修复项，产出受检 ELF64 字节；
# 指令编码、ABI 帧布局归 x64 目标层，通用字节缓冲归 std.data.binary。
#
# 本批能力边界（详见 elf_link.v 的 elf_link_capability）：
#  - 同时写 ET_REL 目标文件与 ET_EXEC 静态可执行映像；ET_EXEC 含 PT_LOAD 程序头、
#    节到段映射、固定基址 e_entry、段页对齐与文件偏移；动态链接/PIE/共享对象未做；
#  - .text/.rdata/.data 的 PC 相对修复项复用既有中性重定位回填，ET_REL 按节内偏移、
#    ET_EXEC 按最终映像虚拟地址解析；
#  - 不产出 Elf64_Rel 重定位记录；绝对代码指针、跨节/导入槽引用在本批结构化失败，
#    不静默生成伪可执行文件，也不回退 PE/Win64。

# ── ELF64 格式常数（具名零参函数，不散落裸数字） ─────────────────────────────

micro elf_class_64() -> u8 { return 2 as u8 }
micro elf_data_little_endian() -> u8 { return 1 as u8 }
micro elf_version_current() -> u8 { return 1 as u8 }
micro elf_type_relocatable() -> u16 { return 1 as u16 }
micro elf_machine_x86_64() -> u16 { return 62 as u16 }

micro elf_section_null() -> u32 { return 0 as u32 }
micro elf_section_text() -> u32 { return 1 as u32 }
micro elf_section_rdata() -> u32 { return 2 as u32 }
micro elf_section_data() -> u32 { return 3 as u32 }
micro elf_section_symtab() -> u32 { return 4 as u32 }
micro elf_section_strtab() -> u32 { return 5 as u32 }
micro elf_section_shstrtab() -> u32 { return 6 as u32 }
micro elf_section_count() -> u32 { return 7 as u32 }

micro elf_sht_null() -> u32 { return 0 as u32 }
micro elf_sht_progbits() -> u32 { return 1 as u32 }
micro elf_sht_symtab() -> u32 { return 2 as u32 }
micro elf_sht_strtab() -> u32 { return 3 as u32 }

micro elf_flag_write() -> u64 { return 1 as u64 }
micro elf_flag_alloc() -> u64 { return 2 as u64 }
micro elf_flag_exec() -> u64 { return 4 as u64 }

micro elf_bind_global() -> u8 { return 1 as u8 }
micro elf_type_object() -> u8 { return 1 as u8 }
micro elf_type_func() -> u8 { return 2 as u8 }

micro elf_header_size() -> u64 { return 64 as u64 }
micro elf_section_header_size() -> u64 { return 64 as u64 }
micro elf_symbol_size() -> u64 { return 24 as u64 }

# ── ET_EXEC 静态映像常数（具名零参函数，不散落裸数字） ──────────────────────────

micro elf_type_executable() -> u16 { return 2 as u16 }
micro elf_program_header_size() -> u64 { return 56 as u64 }
micro elf_p_type_load() -> u32 { return 1 as u32 }
micro elf_pf_read() -> u32 { return 4 as u32 }
micro elf_pf_write() -> u32 { return 2 as u32 }
micro elf_pf_exec() -> u32 { return 1 as u32 }
micro elf_segment_alignment() -> u64 { return 4096 as u64 }
# 固定非 PIE 静态映像加载基址：Linux x86-64 传统可执行映像低负载地址。
micro elf_load_base() -> u64 { return 0x400000 as u64 }

# ── 结构化记录 ──────────────────────────────────────────────────────────────

# 外部传入的导出/入口符号身份：名字、绑定与类型合成 info、所属节、节内偏移与大小。
structure Elf64SymbolRecord {
    name: utf8
    info: u8
    section: u16
    value: u64
    size: u64
}

# 节布局结果：文件偏移、节长度与节名字在 .shstrtab 内的偏移。
structure Elf64SectionPlacement {
    offset: u64
    size: u64
    name_offset: u32
}

# ET_EXEC 段记录：一个 PT_LOAD 段与其所属节、文件偏移、虚拟地址、文件/内存长度、权限与对齐。
# 段到节的映射只记录归属节索引；地址区间覆盖关系由程序头 offset/vaddr/size 表达。
structure Elf64SegmentRecord {
    section: u32
    flags: u32
    offset: u64
    vaddr: u64
    filesz: u64
    memsz: u64
    align: u64
}

# ET_EXEC 布局结果：节放置表与段记录表成对产出。
structure Elf64ExecLayout {
    placements: [Elf64SectionPlacement]
    segments: [Elf64SegmentRecord]
}

# 本地字节写出器：仅提供本层需要的小端定宽追加与计量。
class ElfByteWriter {
    bytes: ArrayList<u8>
}

micro elf_byte_writer() -> ElfByteWriter {
    return ElfByteWriter { bytes: ArrayList::new(0) }
}

imply ElfByteWriter {
    micro position(self) -> usize {
        return self.bytes.length()
    }

    micro push_u8(mut self, value: u8) -> unit {
        self.bytes.push(value)
    }

    micro push_u16_le(mut self, value: u16) -> unit {
        self.bytes.push((value & 255 as u16) as u8)
        self.bytes.push(((value >> 8) & 255 as u16) as u8)
    }

    micro push_u32_le(mut self, value: u32) -> unit {
        self.bytes.push((value & 255 as u32) as u8)
        self.bytes.push(((value >> 8) & 255 as u32) as u8)
        self.bytes.push(((value >> 16) & 255 as u32) as u8)
        self.bytes.push(((value >> 24) & 255 as u32) as u8)
    }

    micro push_u64_le(mut self, value: u64) -> unit {
        self.bytes.push((value & 255 as u64) as u8)
        self.bytes.push(((value >> 8) & 255 as u64) as u8)
        self.bytes.push(((value >> 16) & 255 as u64) as u8)
        self.bytes.push(((value >> 24) & 255 as u64) as u8)
        self.bytes.push(((value >> 32) & 255 as u64) as u8)
        self.bytes.push(((value >> 40) & 255 as u64) as u8)
        self.bytes.push(((value >> 48) & 255 as u64) as u8)
        self.bytes.push(((value >> 56) & 255 as u64) as u8)
    }

    micro push_bytes(mut self, bytes: [u8]) -> unit {
        let mut index: usize = 0
        while index < bytes.length() {
            self.bytes.push(bytes⁅index⁆)
            index = index + 1
        }
    }

    micro align_to(mut self, alignment: usize) -> unit {
        if alignment == 0 {
            return
        }
        let remainder: usize = self.position() % alignment
        if remainder == 0 {
            return
        }
        let mut pad: usize = alignment - remainder
        while pad > 0 {
            self.bytes.push(0 as u8)
            pad = pad - 1
        }
    }

    micro finish(self) -> [u8] {
        return self.bytes.to_array()
    }
}

# ── 字符串表构造 ────────────────────────────────────────────────────────────

# 由符号名表构造 .strtab：首字节为 NUL，每个名字追加 NUL 分隔；返回名字串与各自偏移。
structure ElfStringTable {
    bytes: [u8]
    offsets: [u32]
}

micro elf_build_strtab(names: [utf8]) -> ElfStringTable {
    let mut writer: ElfByteWriter = elf_byte_writer()
    writer.push_u8(0 as u8)
    let mut offsets: ArrayList<u32> = ArrayList::new(names.length())
    let mut index: usize = 0
    while index < names.length() {
        offsets.push(writer.position() as u32)
        let repr: [u8] = names⁅index⁆.bytes()
        let mut byte_index: usize = 0
        while byte_index < repr.length() {
            writer.push_u8(repr⁅byte_index⁆)
            byte_index = byte_index + 1
        }
        writer.push_u8(0 as u8)
        index = index + 1
    }
    return ElfStringTable { bytes: writer.finish(), offsets: offsets.to_array() }
}

# 构造 .shstrtab：固定收录六个具名节，返回各节名偏移。
micro elf_build_shstrtab(names: [utf8]) -> ElfStringTable {
    return elf_build_strtab(names)
}

# ── 符号表构造 ──────────────────────────────────────────────────────────────

micro elf_symtab_bytes(symbols: [Elf64SymbolRecord], strtab_offsets: [u32]) -> [u8] {
    let mut writer: ElfByteWriter = elf_byte_writer()
    # 第 0 项：全零局部未定义符号。
    let mut zero: usize = 0
    while zero < elf_symbol_size() as usize {
        writer.push_u8(0 as u8)
        zero = zero + 1
    }
    let mut index: usize = 0
    while index < symbols.length() {
        let symbol: Elf64SymbolRecord = symbols⁅index⁆
        let name_offset: u32 = strtab_offsets⁅index⁆
        writer.push_u32_le(name_offset)
        writer.push_u8(symbol.info)
        writer.push_u8(0 as u8)
        writer.push_u16_le(symbol.section)
        writer.push_u64_le(symbol.value)
        writer.push_u64_le(symbol.size)
        index = index + 1
    }
    return writer.finish()
}

# ── 节布局计算 ──────────────────────────────────────────────────────────────

micro elf_align_up(value: u64, alignment: u64) -> u64 {
    if alignment == 0 {
        return value
    }
    let remainder: u64 = value % alignment
    if remainder == 0 {
        return value
    }
    return value + (alignment - remainder)
}

# 计算各节文件偏移与长度。布局顺序：ELF 头 → .text → .rdata → .data → .symtab → .strtab → .shstrtab。
# 空节长度记 0，偏移不被后续空节引用。
micro elf_compute_layout(
    text_len: u64,
    rdata_len: u64,
    data_len: u64,
    symtab_len: u64,
    strtab_len: u64,
    shstrtab_len: u64
) -> [Elf64SectionPlacement] {
    let mut placements: ArrayList<Elf64SectionPlacement> = ArrayList::new(elf_section_count() as usize)
    # 0: null
    placements.push(Elf64SectionPlacement { offset: 0 as u64, size: 0 as u64, name_offset: 0 as u32 })
    let mut cursor: u64 = elf_header_size()
    let text_offset: u64 = cursor
    placements.push(Elf64SectionPlacement { offset: text_offset, size: text_len, name_offset: 0 as u32 })
    cursor = text_offset + text_len
    let rdata_offset: u64 = cursor
    placements.push(Elf64SectionPlacement { offset: rdata_offset, size: rdata_len, name_offset: 0 as u32 })
    cursor = rdata_offset + rdata_len
    let data_offset: u64 = cursor
    placements.push(Elf64SectionPlacement { offset: data_offset, size: data_len, name_offset: 0 as u32 })
    cursor = data_offset + data_len
    cursor = elf_align_up(cursor, 8 as u64)
    let symtab_offset: u64 = cursor
    placements.push(Elf64SectionPlacement { offset: symtab_offset, size: symtab_len, name_offset: 0 as u32 })
    cursor = symtab_offset + symtab_len
    let strtab_offset: u64 = cursor
    placements.push(Elf64SectionPlacement { offset: strtab_offset, size: strtab_len, name_offset: 0 as u32 })
    cursor = strtab_offset + strtab_len
    let shstrtab_offset: u64 = cursor
    placements.push(Elf64SectionPlacement { offset: shstrtab_offset, size: shstrtab_len, name_offset: 0 as u32 })
    return placements.to_array()
}

# 计算 ET_EXEC 静态映像的节放置与 PT_LOAD 段表。
# 加载段按 4 KiB 页对齐；虚拟地址 = 固定基址 + 文件偏移，故 p_vaddr 与 p_offset 在页内同余。
# 空加载节不产生段；非加载的 .symtab/.strtab/.shstrtab 只占文件空间，不进入任何 PT_LOAD。
micro elf_compute_exec_layout(
    text_len: u64,
    rdata_len: u64,
    data_len: u64,
    symtab_len: u64,
    strtab_len: u64,
    shstrtab_len: u64
) -> Elf64ExecLayout {
    let mut segment_count: usize = 0
    if text_len > 0 { segment_count = segment_count + 1 }
    if rdata_len > 0 { segment_count = segment_count + 1 }
    if data_len > 0 { segment_count = segment_count + 1 }

    let mut placements: ArrayList<Elf64SectionPlacement> = ArrayList::new(elf_section_count() as usize)
    placements.push(Elf64SectionPlacement { offset: 0 as u64, size: 0 as u64, name_offset: 0 as u32 })

    let mut cursor: u64 = elf_header_size() + (segment_count as u64) * elf_program_header_size()
    cursor = elf_align_up(cursor, elf_segment_alignment())

    let text_offset: u64 = cursor
    placements.push(Elf64SectionPlacement { offset: text_offset, size: text_len, name_offset: 0 as u32 })
    cursor = elf_align_up(text_offset + text_len, elf_segment_alignment())

    let rdata_offset: u64 = cursor
    placements.push(Elf64SectionPlacement { offset: rdata_offset, size: rdata_len, name_offset: 0 as u32 })
    cursor = elf_align_up(rdata_offset + rdata_len, elf_segment_alignment())

    let data_offset: u64 = cursor
    placements.push(Elf64SectionPlacement { offset: data_offset, size: data_len, name_offset: 0 as u32 })
    cursor = elf_align_up(data_offset + data_len, 8 as u64)

    let symtab_offset: u64 = cursor
    placements.push(Elf64SectionPlacement { offset: symtab_offset, size: symtab_len, name_offset: 0 as u32 })
    cursor = symtab_offset + symtab_len
    let strtab_offset: u64 = cursor
    placements.push(Elf64SectionPlacement { offset: strtab_offset, size: strtab_len, name_offset: 0 as u32 })
    cursor = strtab_offset + strtab_len
    let shstrtab_offset: u64 = cursor
    placements.push(Elf64SectionPlacement { offset: shstrtab_offset, size: shstrtab_len, name_offset: 0 as u32 })

    let mut segments: ArrayList<Elf64SegmentRecord> = ArrayList::new(segment_count)
    if text_len > 0 {
        segments.push(Elf64SegmentRecord {
            section: elf_section_text(),
            flags: elf_pf_read() + elf_pf_exec(),
            offset: text_offset,
            vaddr: elf_load_base() + text_offset,
            filesz: text_len,
            memsz: text_len,
            align: elf_segment_alignment()
        })
    }
    if rdata_len > 0 {
        segments.push(Elf64SegmentRecord {
            section: elf_section_rdata(),
            flags: elf_pf_read(),
            offset: rdata_offset,
            vaddr: elf_load_base() + rdata_offset,
            filesz: rdata_len,
            memsz: rdata_len,
            align: elf_segment_alignment()
        })
    }
    if data_len > 0 {
        segments.push(Elf64SegmentRecord {
            section: elf_section_data(),
            flags: elf_pf_read() + elf_pf_write(),
            offset: data_offset,
            vaddr: elf_load_base() + data_offset,
            filesz: data_len,
            memsz: data_len,
            align: elf_segment_alignment()
        })
    }

    return Elf64ExecLayout { placements: placements.to_array(), segments: segments.to_array() }
}

# ── 节头写出 ────────────────────────────────────────────────────────────────

micro elf_write_section_header(
    mut writer: ElfByteWriter,
    name_offset: u32,
    sh_type: u32,
    flags: u64,
    offset: u64,
    size: u64,
    link: u32,
    info: u32,
    addralign: u64,
    entsize: u64
) -> unit {
    writer.push_u32_le(name_offset)
    writer.push_u32_le(sh_type)
    writer.push_u64_le(flags)
    writer.push_u64_le(0 as u64)
    writer.push_u64_le(offset)
    writer.push_u64_le(size)
    writer.push_u32_le(link)
    writer.push_u32_le(info)
    writer.push_u64_le(addralign)
    writer.push_u64_le(entsize)
}

# ET_EXEC 节头写出：加载节填入 sh_addr 虚拟地址；其余字段与 ET_REL 节头一致。
micro elf_write_exec_section_header(
    mut writer: ElfByteWriter,
    name_offset: u32,
    sh_type: u32,
    flags: u64,
    addr: u64,
    offset: u64,
    size: u64,
    link: u32,
    info: u32,
    addralign: u64,
    entsize: u64
) -> unit {
    writer.push_u32_le(name_offset)
    writer.push_u32_le(sh_type)
    writer.push_u64_le(flags)
    writer.push_u64_le(addr)
    writer.push_u64_le(offset)
    writer.push_u64_le(size)
    writer.push_u32_le(link)
    writer.push_u32_le(info)
    writer.push_u64_le(addralign)
    writer.push_u64_le(entsize)
}

# ── 镜像装配主入口 ──────────────────────────────────────────────────────────

# 装配 ELF64 可重定位目标文件。
# text/rdata/data 字节在进入本函数前应已由中性重定位层回填；本函数只做受检标签唯一性、
# 绝对指针拒绝与容器布局写出。labels 唯一性失败、绝对代码指针未登记重定位均结构化返回 Fail。
micro elf_build_relocatable_object(
    encoded: X64EncodedModule,
    rdata: [u8],
    data: [u8],
    rdata_labels: [DataLabel],
    data_labels: [DataLabel],
    text_ptr_fixups: [X64TextPointerFixup],
    symbols: [Elf64SymbolRecord]
) -> Result<[u8], utf8> {
    if !data_labels_unique(encoded.labels) {
        return Fail("ELF 目标文件：重复定义 .text 机器标签")
    }
    if !data_labels_unique(rdata_labels) {
        return Fail("ELF 目标文件：重复定义 .rdata 机器标签")
    }
    if !data_labels_unique(data_labels) {
        return Fail("ELF 目标文件：重复定义 .data 机器标签")
    }
    if text_ptr_fixups.length() > 0 {
        return Fail("ELF 目标文件：绝对代码指针尚未登记基址重定位（本批不回退 PE 基址模型）")
    }

    # 复用中性重定位层回填 .text 内的 PC 相对修复项；导入槽引用在此结构化失败。
    let text: [u8] = match native_link_apply_x64_relocations(
        encoded,
        [],
        0 as u32,
        rdata_labels,
        0 as u32,
        data_labels,
        0 as u32,
        []
    ) {
        case Fine(bytes):
            bytes
        case Fail(error):
            return Fail(error)
    }

    # 符号名表与两张字符串表先构造，决定符号表与节表长度。
    let mut symbol_names: ArrayList<utf8> = ArrayList::new(symbols.length())
    let mut symbol_index: usize = 0
    while symbol_index < symbols.length() {
        symbol_names.push(symbols⁅symbol_index⁆.name)
        symbol_index = symbol_index + 1
    }
    let strtab: ElfStringTable = elf_build_strtab(symbol_names.to_array())
    let symtab: [u8] = elf_symtab_bytes(symbols, strtab.offsets)

    let section_names: [utf8] = [".text", ".rdata", ".data", ".symtab", ".strtab", ".shstrtab"]
    let shstrtab: ElfStringTable = elf_build_shstrtab(section_names)

    let mut layout: [Elf64SectionPlacement] = elf_compute_layout(
        text.length() as u64,
        rdata.length() as u64,
        data.length() as u64,
        symtab.length() as u64,
        strtab.bytes.length() as u64,
        shstrtab.bytes.length() as u64
    )
    # 回填各节名在 .shstrtab 内的偏移：节顺序与 section_names 一一对应。
    let mut named: usize = 1
    while named < elf_section_count() as usize {
        let current: Elf64SectionPlacement = layout⁅named⁆
        layout⁅named⁆ = Elf64SectionPlacement {
            offset: current.offset,
            size: current.size,
            name_offset: shstrtab.offsets⁅named - 1⁆
        }
        named = named + 1
    }

    let shstrtab_offset: u64 = layout⁅elf_section_shstrtab() as usize⁆.offset
    let section_table_offset: u64 = elf_align_up(
        shstrtab_offset + shstrtab.bytes.length() as u64,
        8 as u64
    )

    let mut writer: ElfByteWriter = elf_byte_writer()

    # ELF 头 e_ident。
    writer.push_u8(0x7F as u8)
    writer.push_u8(69 as u8)
    writer.push_u8(76 as u8)
    writer.push_u8(70 as u8)
    writer.push_u8(elf_class_64())
    writer.push_u8(elf_data_little_endian())
    writer.push_u8(elf_version_current())
    writer.push_u8(0 as u8)
    let mut ident_pad: usize = 0
    while ident_pad < 7 {
        writer.push_u8(0 as u8)
        ident_pad = ident_pad + 1
    }

    writer.push_u16_le(elf_type_relocatable())
    writer.push_u16_le(elf_machine_x86_64())
    writer.push_u32_le(1 as u32)
    writer.push_u64_le(0 as u64)
    writer.push_u64_le(0 as u64)
    writer.push_u64_le(section_table_offset)
    writer.push_u32_le(0 as u32)
    writer.push_u16_le(elf_header_size() as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(elf_section_header_size() as u16)
    writer.push_u16_le(elf_section_count() as u16)
    writer.push_u16_le(elf_section_shstrtab() as u16)

    # 节内容。
    writer.align_to(8)
    writer.push_bytes(text)
    writer.push_bytes(rdata)
    writer.push_bytes(data)
    writer.align_to(8)
    writer.push_bytes(symtab)
    writer.push_bytes(strtab.bytes)
    writer.push_bytes(shstrtab.bytes)
    writer.align_to(8)

    # 节头表。
    let mut section_index: usize = 0
    while section_index < elf_section_count() as usize {
        let placement: Elf64SectionPlacement = layout⁅section_index⁆
        if section_index == elf_section_null() as usize {
            elf_write_section_header(writer, 0 as u32, elf_sht_null(), 0 as u64, 0 as u64, 0 as u64, 0 as u32, 0 as u32, 0 as u64, 0 as u64)
        }
        else if section_index == elf_section_text() as usize {
            elf_write_section_header(writer, placement.name_offset, elf_sht_progbits(), elf_flag_alloc() + elf_flag_exec(), placement.offset, placement.size, 0 as u32, 0 as u32, 16 as u64, 0 as u64)
        }
        else if section_index == elf_section_rdata() as usize {
            elf_write_section_header(writer, placement.name_offset, elf_sht_progbits(), elf_flag_alloc(), placement.offset, placement.size, 0 as u32, 0 as u32, 1 as u64, 0 as u64)
        }
        else if section_index == elf_section_data() as usize {
            elf_write_section_header(writer, placement.name_offset, elf_sht_progbits(), elf_flag_alloc() + elf_flag_write(), placement.offset, placement.size, 0 as u32, 0 as u32, 1 as u64, 0 as u64)
        }
        else if section_index == elf_section_symtab() as usize {
            elf_write_section_header(writer, placement.name_offset, elf_sht_symtab(), 0 as u64, placement.offset, placement.size, elf_section_strtab(), 1 as u32, 8 as u64, elf_symbol_size())
        }
        else if section_index == elf_section_strtab() as usize {
            elf_write_section_header(writer, placement.name_offset, elf_sht_strtab(), 0 as u64, placement.offset, placement.size, 0 as u32, 0 as u32, 1 as u64, 0 as u64)
        }
        else {
            elf_write_section_header(writer, placement.name_offset, elf_sht_strtab(), 0 as u64, placement.offset, placement.size, 0 as u32, 0 as u32, 1 as u64, 0 as u64)
        }
        section_index = section_index + 1
    }

    return Fine(writer.finish())
}

# 装配 ELF64 ET_EXEC 静态可执行映像。
# 固定非 PIE 基址布局：PT_LOAD 段按 4 KiB 对齐，PC 相对修复项按最终映像虚拟地址回填；
# 导入请求与绝对代码指针（文本外指针槽）在本批结构化失败，不静默生成伪可执行文件，也不回退 PE/Win64。
micro elf_build_executable_image(
    encoded: X64EncodedModule,
    rdata: [u8],
    data: [u8],
    rdata_labels: [DataLabel],
    data_labels: [DataLabel],
    text_ptr_fixups: [X64TextPointerFixup],
    symbols: [Elf64SymbolRecord],
    entry_offset: u64
) -> Result<[u8], utf8> {
    if !data_labels_unique(encoded.labels) {
        return Fail("ELF 映像：重复定义 .text 机器标签")
    }
    if !data_labels_unique(rdata_labels) {
        return Fail("ELF 映像：重复定义 .rdata 机器标签")
    }
    if !data_labels_unique(data_labels) {
        return Fail("ELF 映像：重复定义 .data 机器标签")
    }
    if text_ptr_fixups.length() > 0 {
        return Fail("ELF 静态映像：绝对代码指针未登记固定基址重定位（本批不回退 PE 基址模型）")
    }

    # 字符串表先构造，决定符号表与节表长度；回填按节内覆盖，不改变各段长度。
    let mut symbol_names: ArrayList<utf8> = ArrayList::new(symbols.length())
    let mut symbol_index: usize = 0
    while symbol_index < symbols.length() {
        symbol_names.push(symbols⁅symbol_index⁆.name)
        symbol_index = symbol_index + 1
    }
    let strtab: ElfStringTable = elf_build_strtab(symbol_names.to_array())
    let section_names: [utf8] = [".text", ".rdata", ".data", ".symtab", ".strtab", ".shstrtab"]
    let shstrtab: ElfStringTable = elf_build_shstrtab(section_names)

    let exec_layout: Elf64ExecLayout = elf_compute_exec_layout(
        encoded.text.length() as u64,
        rdata.length() as u64,
        data.length() as u64,
        elf_symbol_size() as u64 * (symbols.length() as u64 + 1),
        strtab.bytes.length() as u64,
        shstrtab.bytes.length() as u64
    )
    let mut placements: [Elf64SectionPlacement] = exec_layout.placements
    let segments: [Elf64SegmentRecord] = exec_layout.segments

    let text_placement: Elf64SectionPlacement = placements⁅elf_section_text() as usize⁆
    let rdata_placement: Elf64SectionPlacement = placements⁅elf_section_rdata() as usize⁆
    let data_placement: Elf64SectionPlacement = placements⁅elf_section_data() as usize⁆
    let text_vaddr: u64 = elf_load_base() + text_placement.offset
    let rdata_vaddr: u64 = elf_load_base() + rdata_placement.offset
    let data_vaddr: u64 = elf_load_base() + data_placement.offset

    # 中性重定位层按最终映像虚拟地址回填 PC 相对修复项；导入槽引用在此结构化失败。
    let text: [u8] = match native_link_apply_x64_relocations(
        encoded,
        [],
        text_vaddr as u32,
        rdata_labels,
        rdata_vaddr as u32,
        data_labels,
        data_vaddr as u32,
        []
    ) {
        case Fine(bytes): bytes
        case Fail(error): return Fail(error)
    }

    # 入口虚拟地址：固定基址 + .text 偏移 + 入口标签节内偏移。
    let entry_address: u64 = text_vaddr + entry_offset

    # 符号 st_value 在可执行映像中写绝对虚拟地址；.text 符号加上 .text 段基址。
    let mut exec_symbols: ArrayList<Elf64SymbolRecord> = ArrayList::new(symbols.length())
    let mut sym_index: usize = 0
    while sym_index < symbols.length() {
        let symbol: Elf64SymbolRecord = symbols⁅sym_index⁆
        let absolute_value: u64 = if symbol.section == elf_section_text() as u16 {
            text_vaddr + symbol.value
        } else {
            symbol.value
        }
        exec_symbols.push(Elf64SymbolRecord {
            name: symbol.name,
            info: symbol.info,
            section: symbol.section,
            value: absolute_value,
            size: symbol.size
        })
        sym_index = sym_index + 1
    }
    let symtab: [u8] = elf_symtab_bytes(exec_symbols.to_array(), strtab.offsets)

    # 回填节名在 .shstrtab 内的偏移：节顺序与 section_names 一一对应。
    let mut named: usize = 1
    while named < elf_section_count() as usize {
        let current: Elf64SectionPlacement = placements⁅named⁆
        placements⁅named⁆ = Elf64SectionPlacement {
            offset: current.offset,
            size: current.size,
            name_offset: shstrtab.offsets⁅named - 1⁆
        }
        named = named + 1
    }

    let shstrtab_offset: u64 = placements⁅elf_section_shstrtab() as usize⁆.offset
    let section_table_offset: u64 = elf_align_up(shstrtab_offset + shstrtab.bytes.length() as u64, 8 as u64)

    let mut writer: ElfByteWriter = elf_byte_writer()

    # ELF 头 e_ident。
    writer.push_u8(0x7F as u8)
    writer.push_u8(69 as u8)
    writer.push_u8(76 as u8)
    writer.push_u8(70 as u8)
    writer.push_u8(elf_class_64())
    writer.push_u8(elf_data_little_endian())
    writer.push_u8(elf_version_current())
    writer.push_u8(0 as u8)
    let mut ident_pad: usize = 0
    while ident_pad < 7 {
        writer.push_u8(0 as u8)
        ident_pad = ident_pad + 1
    }

    writer.push_u16_le(elf_type_executable())
    writer.push_u16_le(elf_machine_x86_64())
    writer.push_u32_le(1 as u32)
    writer.push_u64_le(entry_address)
    writer.push_u64_le(elf_header_size())
    writer.push_u64_le(section_table_offset)
    writer.push_u32_le(0 as u32)
    writer.push_u16_le(elf_header_size() as u16)
    writer.push_u16_le(elf_program_header_size() as u16)
    writer.push_u16_le(segments.length() as u16)
    writer.push_u16_le(elf_section_header_size() as u16)
    writer.push_u16_le(elf_section_count() as u16)
    writer.push_u16_le(elf_section_shstrtab() as u16)

    # 程序头表（紧随 ELF 头，位于加载段之前）。
    let mut segment_index: usize = 0
    while segment_index < segments.length() {
        let segment: Elf64SegmentRecord = segments⁅segment_index⁆
        writer.push_u32_le(elf_p_type_load())
        writer.push_u32_le(segment.flags)
        writer.push_u64_le(segment.offset)
        writer.push_u64_le(segment.vaddr)
        writer.push_u64_le(segment.vaddr)
        writer.push_u64_le(segment.filesz)
        writer.push_u64_le(segment.memsz)
        writer.push_u64_le(segment.align)
        segment_index = segment_index + 1
    }

    # 加载段内容：与布局页对齐一致。
    writer.align_to(elf_segment_alignment() as usize)
    writer.push_bytes(text)
    if rdata.length() > 0 {
        writer.align_to(elf_segment_alignment() as usize)
        writer.push_bytes(rdata)
    }
    if data.length() > 0 {
        writer.align_to(elf_segment_alignment() as usize)
        writer.push_bytes(data)
    }

    # 非加载节内容。
    writer.align_to(8)
    writer.push_bytes(symtab)
    writer.push_bytes(strtab.bytes)
    writer.push_bytes(shstrtab.bytes)
    writer.align_to(8)

    # 节头表。
    let mut section_index: usize = 0
    while section_index < elf_section_count() as usize {
        let placement: Elf64SectionPlacement = placements⁅section_index⁆
        let addr: u64 = if section_index == elf_section_null() as usize {
            0 as u64
        } else {
            elf_load_base() + placement.offset
        }
        if section_index == elf_section_null() as usize {
            elf_write_exec_section_header(writer, 0 as u32, elf_sht_null(), 0 as u64, 0 as u64, 0 as u64, 0 as u64, 0 as u32, 0 as u32, 0 as u64, 0 as u64)
        }
        else if section_index == elf_section_text() as usize {
            elf_write_exec_section_header(writer, placement.name_offset, elf_sht_progbits(), elf_flag_alloc() + elf_flag_exec(), addr, placement.offset, placement.size, 0 as u32, 0 as u32, 16 as u64, 0 as u64)
        }
        else if section_index == elf_section_rdata() as usize {
            elf_write_exec_section_header(writer, placement.name_offset, elf_sht_progbits(), elf_flag_alloc(), addr, placement.offset, placement.size, 0 as u32, 0 as u32, 1 as u64, 0 as u64)
        }
        else if section_index == elf_section_data() as usize {
            elf_write_exec_section_header(writer, placement.name_offset, elf_sht_progbits(), elf_flag_alloc() + elf_flag_write(), addr, placement.offset, placement.size, 0 as u32, 0 as u32, 1 as u64, 0 as u64)
        }
        else if section_index == elf_section_symtab() as usize {
            elf_write_exec_section_header(writer, placement.name_offset, elf_sht_symtab(), 0 as u64, 0 as u64, placement.offset, placement.size, elf_section_strtab(), 1 as u32, 8 as u64, elf_symbol_size())
        }
        else if section_index == elf_section_strtab() as usize {
            elf_write_exec_section_header(writer, placement.name_offset, elf_sht_strtab(), 0 as u64, 0 as u64, placement.offset, placement.size, 0 as u32, 0 as u32, 1 as u64, 0 as u64)
        }
        else {
            elf_write_exec_section_header(writer, placement.name_offset, elf_sht_strtab(), 0 as u64, 0 as u64, placement.offset, placement.size, 0 as u32, 0 as u32, 1 as u64, 0 as u64)
        }
        section_index = section_index + 1
    }

    return Fine(writer.finish())
}
