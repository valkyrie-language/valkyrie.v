# std.adaptor.windows: 原生文件系统 provider
#
# 归属：本文件是 std.io 文件合同的 Windows 原生 ABI 绑定，经共享原生运行时
# `interpreter_runtime_native` 的版本化 `nyar_fs_v0_*` 入口访问系统文件 API。
# 指针与访问权限使用 Valkyrie 原生符号：◇u8 只读字节，◆u8 可写字节，
# ◆(◆NativeFileHandle) 为句柄出参，◆usize 为计数出参；不在 provider 边界
# 用 u64 模拟地址，也不手写八字节槽布局。
# 句柄所有权：open 成功把新句柄写入出参槽；close 消费句柄；其余入口只借用。

namespace std.adaptor.windows.io;

using std.io::{
    FileHandle,
    FileOpenMode,
    IoError,
    WriteFailure,
    file_handle,
    io_end_of_stream,
    io_failed,
    io_invalid_encoding,
    io_invalid_input,
    io_unsupported,
};
using std.types::{Result, Option, Some, None, Fine, Fail};
using std.collection::{ArrayView, ArrayList};
using std.text::{utf8, Utf8Text};

# 外部不透明原生文件对象占位：仅作为指针被指类型，不构造、不解引用。
structure NativeFileHandle { }

# ── 原生运行时 ABI v0（共享原生运行时导出）────────────────────────────

[c("interpreter_runtime_native", "nyar_fs_v0_open")]
private micro __fs_v0_open(path: ◇u8, length: usize, mode: u32, out: ◆(◆NativeFileHandle)): u32

[c("interpreter_runtime_native", "nyar_fs_v0_read")]
private micro __fs_v0_read(handle: ◆NativeFileHandle, buffer: ◆u8, capacity: usize, written: ◆usize): u32

[c("interpreter_runtime_native", "nyar_fs_v0_write")]
private micro __fs_v0_write(handle: ◆NativeFileHandle, buffer: ◇u8, length: usize, written: ◆usize): u32

[c("interpreter_runtime_native", "nyar_fs_v0_flush")]
private micro __fs_v0_flush(handle: ◆NativeFileHandle): u32

[c("interpreter_runtime_native", "nyar_fs_v0_close")]
private micro __fs_v0_close(handle: ◆NativeFileHandle): u32

[c("interpreter_runtime_native", "nyar_fs_v0_is_file")]
private micro __fs_v0_is_file(path: ◇u8, length: usize): u8

[c("interpreter_runtime_native", "nyar_fs_v0_is_directory")]
private micro __fs_v0_is_directory(path: ◇u8, length: usize): u8

[c("interpreter_runtime_native", "nyar_fs_v0_create_directory")]
private micro __fs_v0_create_directory(path: ◇u8, length: usize): u32

[c("interpreter_runtime_native", "nyar_fs_v0_current_directory")]
private micro __fs_v0_current_directory(buffer: ◆u8, capacity: usize, length: ◆usize): u32

[c("interpreter_runtime_native", "nyar_fs_v0_list_directory")]
private micro __fs_v0_list_directory(
    path: ◇u8,
    path_length: usize,
    pattern: ◇u8,
    pattern_length: usize,
    recursive: u8,
    buffer: ◆u8,
    capacity: usize,
    length: ◆usize
): u32

# ── 目标适配器私有类型化桥（x86-64 机器 lane 的物理访存/分配/数组视图）──
# 签名全部使用语言原始指针与数组类型；不暴露 u64 地址伪装。

[x86_64_operator("slot.address")]
private micro __usize_slot(): ◆usize

[x86_64_operator("slot.address")]
private micro __handle_slot(): ◆(◆NativeFileHandle)

[x86_64_operator("memory.alloc")]
private micro __memory_alloc(size: usize): ◆u8

[x86_64_operator("memory.release")]
private micro __memory_release(pointer: ◆u8): unit

[x86_64_operator("utf8.pack")]
private micro __utf8_pack(text: utf8): ◆u8

[x86_64_operator("bytes.pack_range")]
private micro __bytes_pack_range(data: [u8], offset: usize, length: usize): ◆u8

[x86_64_operator("bytes.unpack")]
private micro __bytes_unpack(pointer: ◇u8, length: usize): [u8]

# ── 状态码映射（与 nyar_fs_v0_* 的 FileStatus 数值一致）───────────────
# 0 Ok / 1 EndOfStream / 2 InvalidArgument / 3 OsError / 4 BufferTooSmall / 5 InvalidEncoding

enums NativeFileStatus {
    Ok
    EndOfStream
    InvalidArgument
    OsError
    BufferTooSmall
    InvalidEncoding
    Unknown
}

private micro decode_file_status(status: u32) -> NativeFileStatus {
    if status == 0 as u32 {
        return Ok
    }
    if status == 1 as u32 {
        return EndOfStream
    }
    if status == 2 as u32 {
        return InvalidArgument
    }
    if status == 3 as u32 {
        return OsError
    }
    if status == 4 as u32 {
        return BufferTooSmall
    }
    if status == 5 as u32 {
        return InvalidEncoding
    }
    return Unknown
}

private micro status_is_ok(status: NativeFileStatus) -> bool {
    match status {
        case Ok:
            return true
        else:
            return false
    }
}

private micro status_is_end_of_stream(status: NativeFileStatus) -> bool {
    match status {
        case EndOfStream:
            return true
        else:
            return false
    }
}

private micro status_needs_retry(status: NativeFileStatus) -> bool {
    match status {
        case BufferTooSmall:
            return true
        else:
            return false
    }
}

private micro status_error(status: NativeFileStatus) -> IoError {
    match status {
        case EndOfStream:
            return io_end_of_stream()
        case InvalidArgument:
            return io_invalid_input()
        case BufferTooSmall:
            return io_unsupported()
        case InvalidEncoding:
            return io_invalid_encoding()
        case Ok:
            return io_failed()
        case OsError:
            return io_failed()
        case Unknown:
            return io_failed()
    }
}

private micro mode_code(mode: FileOpenMode) -> u32 {
    match mode {
        case Read:
            return 0 as u32
        case Write:
            return 1 as u32
        case Append:
            return 2 as u32
        case ReadWrite:
            return 3 as u32
    }
}

private micro handle_of(handle: FileHandle) -> ◆NativeFileHandle {
    return handle._host as ◆NativeFileHandle
}

# 把运行时输出的 NUL 终止 UTF-8 路径串切成 [utf8]；运行时保证每条都是合法 UTF-8。
private micro split_listed_paths(data: [u8], total: usize) -> [utf8] {
    let mut paths: ArrayList<utf8> = ArrayList::new(0)
    let mut start: usize = 0
    let mut index: usize = 0
    while index < total {
        if data⁅index⁆ == 0 as u8 {
            if index > start {
                let length: usize = index - start
                let packed: ◆u8 = __bytes_pack_range(data, start, length)
                let bytes: [u8] = __bytes_unpack(packed as ◇u8, length)
                __memory_release(packed)
                match Utf8Text::from_bytes(bytes) {
                    case Fine(text):
                        paths.push(text)
                    case Fail(decoding):
                        break
                }
            }
            start = index + 1 as usize
        }
        index = index + 1 as usize
    }
    return paths.to_array()
}

# ── std.io 文件合同 provider ───────────────────────────────────────────

[host_provider(std::io::fs_open)]
micro fs_open(path: utf8, mode: FileOpenMode) -> Result<FileHandle, IoError> {
    let length: usize = path.byte_length()
    let packed: ◆u8 = __utf8_pack(path)
    let out: ◆(◆NativeFileHandle) = __handle_slot()
    let status: NativeFileStatus = decode_file_status(__fs_v0_open(packed as ◇u8, length, mode_code(mode), out))
    __memory_release(packed)
    if !status_is_ok(status) {
        return Fail { error: status_error(status) }
    }
    let native: ◆NativeFileHandle = out.◇
    return Fine { value: file_handle(native as any) }
}

[host_provider(std::io::fs_read)]
micro fs_read(handle: FileHandle, max: usize) -> Result<[u8], IoError> {
    if max == 0 as usize {
        let empty: [u8] = []
        return Fine { value: empty }
    }
    let buffer: ◆u8 = __memory_alloc(max)
    let written: ◆usize = __usize_slot()
    let status: NativeFileStatus = decode_file_status(__fs_v0_read(handle_of(handle), buffer, max, written))
    if status_is_ok(status) {
        let count: usize = written.◇
        let data: [u8] = __bytes_unpack(buffer as ◇u8, count)
        __memory_release(buffer)
        return Fine { value: data }
    }
    if status_is_end_of_stream(status) {
        __memory_release(buffer)
        let empty: [u8] = []
        return Fine { value: empty }
    }
    __memory_release(buffer)
    return Fail { error: status_error(status) }
}

[host_provider(std::io::fs_write)]
micro fs_write(handle: FileHandle, bytes: ArrayView<u8>) -> Result<usize, WriteFailure> {
    let count: usize = bytes._length
    let offset: usize = bytes._offset
    let source: [u8] = bytes._source
    if count == 0 as usize {
        return Fine { value: 0 as usize }
    }
    let packed: ◆u8 = __bytes_pack_range(source, offset, count)
    let written: ◆usize = __usize_slot()
    let status: NativeFileStatus = decode_file_status(__fs_v0_write(handle_of(handle), packed as ◇u8, count, written))
    let absorbed: usize = written.◇
    __memory_release(packed)
    if status_is_ok(status) {
        return Fine { value: absorbed }
    }
    # 运行时保证 OsError 不接收任何前缀字节；其余失败同样不产生吸收。
    return Fail { error: WriteFailure { absorbed: 0 as usize, error: status_error(status) } }
}

[host_provider(std::io::fs_flush)]
micro fs_flush(handle: FileHandle) -> Option<IoError> {
    let status: NativeFileStatus = decode_file_status(__fs_v0_flush(handle_of(handle)))
    if status_is_ok(status) {
        return None
    }
    return Some(status_error(status))
}

[host_provider(std::io::fs_close)]
micro fs_close(handle: FileHandle) -> Option<IoError> {
    let status: NativeFileStatus = decode_file_status(__fs_v0_close(handle_of(handle)))
    if status_is_ok(status) {
        return None
    }
    return Some(status_error(status))
}

[host_provider(std::io::fs_file_exists)]
micro fs_file_exists(path: utf8) -> bool {
    let length: usize = path.byte_length()
    let packed: ◆u8 = __utf8_pack(path)
    let present: u8 = __fs_v0_is_file(packed as ◇u8, length)
    __memory_release(packed)
    return present != 0 as u8
}

[host_provider(std::io::fs_directory_exists)]
micro fs_directory_exists(path: utf8) -> bool {
    let length: usize = path.byte_length()
    let packed: ◆u8 = __utf8_pack(path)
    let present: u8 = __fs_v0_is_directory(packed as ◇u8, length)
    __memory_release(packed)
    return present != 0 as u8
}

[host_provider(std::io::fs_create_directory)]
micro fs_create_directory(path: utf8) -> Option<IoError> {
    let length: usize = path.byte_length()
    let packed: ◆u8 = __utf8_pack(path)
    let status: NativeFileStatus = decode_file_status(__fs_v0_create_directory(packed as ◇u8, length))
    __memory_release(packed)
    if status_is_ok(status) {
        return None
    }
    return Some(status_error(status))
}

[host_provider(std::io::fs_current_directory)]
micro fs_current_directory() -> Result<utf8, IoError> {
    let length: ◆usize = __usize_slot()
    # 零容量查询所需字节数：运行时写入所需长度并返回 BufferTooSmall(4)。
    let probe_buffer: ◆u8 = __memory_alloc(0 as usize)
    let probe_status: NativeFileStatus = decode_file_status(__fs_v0_current_directory(probe_buffer, 0 as usize, length))
    __memory_release(probe_buffer)
    if !status_is_ok(probe_status) && !status_needs_retry(probe_status) {
        return Fail { error: status_error(probe_status) }
    }
    let mut capacity: usize = length.◇
    let mut buffer: ◆u8 = __memory_alloc(capacity)
    let mut status: NativeFileStatus = decode_file_status(__fs_v0_current_directory(buffer, capacity, length))
    let mut retried: bool = false
    while status_needs_retry(status) {
        if retried {
            break
        }
        retried = true
        __memory_release(buffer)
        capacity = length.◇
        buffer = __memory_alloc(capacity)
        status = decode_file_status(__fs_v0_current_directory(buffer, capacity, length))
    }
    if !status_is_ok(status) {
        __memory_release(buffer)
        return Fail { error: status_error(status) }
    }
    let count: usize = length.◇
    let data: [u8] = __bytes_unpack(buffer as ◇u8, count)
    __memory_release(buffer)
    match Utf8Text::from_bytes(data) {
        case Fine(text):
            return Fine { value: text }
        case Fail(decoding):
            return Fail { error: io_invalid_encoding() }
    }
}

[host_provider(std::io::fs_list_directory)]
micro fs_list_directory(path: utf8, pattern: utf8, recursive: bool) -> Result<[utf8], IoError> {
    let path_length: usize = path.byte_length()
    let packed_path: ◆u8 = __utf8_pack(path)
    let pattern_length: usize = pattern.byte_length()
    let packed_pattern: ◆u8 = __utf8_pack(pattern)
    let recursive_flag: u8 = if recursive { 1 as u8 } else { 0 as u8 }
    let length: ◆usize = __usize_slot()
    # 零容量 sizing 查询：运行时写入所需字节数并返回 BufferTooSmall(4)。
    let probe_buffer: ◆u8 = __memory_alloc(0 as usize)
    let probe_status: NativeFileStatus = decode_file_status(__fs_v0_list_directory(
        packed_path as ◇u8,
        path_length,
        packed_pattern as ◇u8,
        pattern_length,
        recursive_flag,
        probe_buffer,
        0 as usize,
        length
    ))
    __memory_release(probe_buffer)
    if !status_is_ok(probe_status) && !status_needs_retry(probe_status) {
        __memory_release(packed_path)
        __memory_release(packed_pattern)
        return Fail { error: status_error(probe_status) }
    }
    let mut capacity: usize = length.◇
    let mut buffer: ◆u8 = __memory_alloc(capacity)
    let mut status: NativeFileStatus = decode_file_status(__fs_v0_list_directory(
        packed_path as ◇u8,
        path_length,
        packed_pattern as ◇u8,
        pattern_length,
        recursive_flag,
        buffer,
        capacity,
        length
    ))
    let mut retried: bool = false
    while status_needs_retry(status) {
        if retried {
            break
        }
        retried = true
        __memory_release(buffer)
        capacity = length.◇
        buffer = __memory_alloc(capacity)
        status = decode_file_status(__fs_v0_list_directory(
            packed_path as ◇u8,
            path_length,
            packed_pattern as ◇u8,
            pattern_length,
            recursive_flag,
            buffer,
            capacity,
            length
        ))
    }
    __memory_release(packed_path)
    __memory_release(packed_pattern)
    if !status_is_ok(status) {
        __memory_release(buffer)
        return Fail { error: status_error(status) }
    }
    let total: usize = length.◇
    let data: [u8] = __bytes_unpack(buffer as ◇u8, total)
    __memory_release(buffer)
    return Fine { value: split_listed_paths(data, total) }
}
