namespace nyar.emitter.native.link;

using nyar.emitter.native.link;
using nyar.emitter.native.x64.{native_x64_module_emitter, NativeX64Artifact, NativeX64ModuleEmitter};
using nyar.emitter.native.x64.program.{x64_import_request};
using std.data.binary.x64.{Ret};
using std.data.binary.{LabelId, data_label_id};
using std.types.{Result, Fine, Fail};

# ELF64 链接层收口：NativeX64Artifact → ET_REL 目标文件，以及明确失败路径。

micro elf_link_test_u16(bytes: [u8], offset: usize) -> u16 {
    return (bytes⁅offset⁆ as u16) | ((bytes⁅offset + 1⁆ as u16) << 8)
}

micro elf_link_test_u64(bytes: [u8], offset: usize) -> u64 {
    let b0: u64 = bytes⁅offset⁆ as u64
    let b1: u64 = bytes⁅offset + 1⁆ as u64
    let b2: u64 = bytes⁅offset + 2⁆ as u64
    let b3: u64 = bytes⁅offset + 3⁆ as u64
    let b4: u64 = bytes⁅offset + 4⁆ as u64
    let b5: u64 = bytes⁅offset + 5⁆ as u64
    let b6: u64 = bytes⁅offset + 6⁆ as u64
    let b7: u64 = bytes⁅offset + 7⁆ as u64
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24) | (b4 << 32) | (b5 << 40) | (b6 << 48) | (b7 << 56)
}

micro elf_link_test_minimal_artifact() -> NativeX64Artifact {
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
micro test_native_elf_link_object_writes_relocatable_image() -> unit {
    let artifact: NativeX64Artifact = elf_link_test_minimal_artifact()
    let image: [u8] = match native_elf_link_object(artifact) {
        case Fine(bytes): bytes
        case Fail(error): panic("ELF 链接不应失败：" ++ error)
    }
    if image⁅0⁆ != 0x7F as u8 || image⁅1⁆ != 69 as u8 || image⁅2⁆ != 76 as u8 || image⁅3⁆ != 70 as u8 {
        panic("ELF 魔数不符")
    }
    if elf_link_test_u16(image, 16) != 1 as u16 { panic("应为 ET_REL") }
    if elf_link_test_u16(image, 18) != 62 as u16 { panic("应为 EM_X86_64") }
}

[test]
micro test_native_elf_link_rejects_imports_without_external_symbols() -> unit {
    let mut builder: NativeX64ModuleEmitter = native_x64_module_emitter()
    let entry: LabelId = data_label_id(1 as u32)
    builder.label(entry)
    builder.push(Ret)
    builder.import_request(x64_import_request(0 as u32, "libc.so", "write"))
    let artifact: NativeX64Artifact = match builder.finish(entry, []) {
        case Fine(value): value
        case Fail(error): panic("x64 发射不应失败：" ++ error)
    }
    match native_elf_link_object(artifact) {
        case Fine(_): panic("含导入请求的产物本批不应链接为 ELF 目标文件")
        case Fail(error):
            if !error.contains("外部符号") {
                panic("拒绝原因应指明外部符号重定位缺口：" ++ error)
            }
    }
}

[test]
micro test_native_elf_link_executable_writes_executable_image() -> unit {
    let artifact: NativeX64Artifact = elf_link_test_minimal_artifact()
    let image: [u8] = match native_elf_link_executable(artifact) {
        case Fine(bytes): bytes
        case Fail(error): panic("ELF 静态映像链接不应失败：" ++ error)
    }
    if image⁅0⁆ != 0x7F as u8 || image⁅1⁆ != 69 as u8 || image⁅2⁆ != 76 as u8 || image⁅3⁆ != 70 as u8 {
        panic("ELF 魔数不符")
    }
    if elf_link_test_u16(image, 16) != 2 as u16 { panic("ET_EXEC 映像 e_type 应为 2") }
    if elf_link_test_u16(image, 18) != 62 as u16 { panic("应为 EM_X86_64") }
    let entry: u64 = elf_link_test_u64(image, 24)
    if entry == 0 as u64 { panic("ET_EXEC e_entry 不应为零") }
    if elf_link_test_u16(image, 54) < 1 as u16 { panic("ET_EXEC 应至少有一个 PT_LOAD 程序头") }
}

[test]
micro test_native_elf_link_executable_rejects_imports_without_external_symbols() -> unit {
    let mut builder: NativeX64ModuleEmitter = native_x64_module_emitter()
    let entry: LabelId = data_label_id(1 as u32)
    builder.label(entry)
    builder.push(Ret)
    builder.import_request(x64_import_request(0 as u32, "libc.so", "write"))
    let artifact: NativeX64Artifact = match builder.finish(entry, []) {
        case Fine(value): value
        case Fail(error): panic("x64 发射不应失败：" ++ error)
    }
    match native_elf_link_executable(artifact) {
        case Fine(_): panic("含导入请求的产物本批不应链接为 ELF 静态映像")
        case Fail(error):
            if !error.contains("外部符号") {
                panic("拒绝原因应指明外部符号重定位缺口：" ++ error)
            }
    }
}

[test]
micro test_elf_link_capability_lists_covered_and_omitted() -> unit {
    let capability: ElfLinkCapability = elf_link_capability()
    if capability.covered.length() == 0 {
        panic("能力账本应列出已覆盖项")
    }
    if capability.omitted.length() == 0 {
        panic("能力账本应列出未实施项")
    }

    let mut covered_has_exec: bool = false
    let mut covered_index: usize = 0
    while covered_index < capability.covered.length() {
        if capability.covered⁅covered_index⁆.contains("ET_EXEC") {
            covered_has_exec = true
        }
        covered_index = covered_index + 1
    }
    if !covered_has_exec {
        panic("能力账本 covered 应登记 ET_EXEC 静态映像")
    }

    let mut omitted_has_dynamic: bool = false
    let mut omitted_has_runtime: bool = false
    let mut omitted_index: usize = 0
    while omitted_index < capability.omitted.length() {
        if capability.omitted⁅omitted_index⁆.contains("动态链接") {
            omitted_has_dynamic = true
        }
        if capability.omitted⁅omitted_index⁆.contains("真实 Linux") {
            omitted_has_runtime = true
        }
        omitted_index = omitted_index + 1
    }
    if !omitted_has_dynamic {
        panic("能力账本 omitted 应保留动态链接缺口")
    }
    if !omitted_has_runtime {
        panic("能力账本 omitted 应标注未在真机 Linux 加载执行")
    }
}
