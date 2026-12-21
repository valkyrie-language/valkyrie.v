# std.adaptor.windows: 原生文件系统 provider
#
# 归属：本文件是 std.io 文件合同的 Windows 原生实现，直接绑定 Win32 文件接口
# （`kernel32`）。UTF-8/UTF-16 转换、路径拆分、递归目录创建、glob 匹配、错误
# 映射、缓冲读写与句柄所有权全部在本标准库实现，不经独立运行时文件桥。
# 指针与访问权限使用 Valkyrie 原生符号：◇u8 只读字节，◆u8 可写字节，
# ◆u16/◇u16 为 UTF-16 码元缓冲，◆(◆NativeFileHandle) 为句柄；不在 provider
# 边界用 u64 模拟地址，也不手写八字节槽布局。
# 句柄所有权：open 成功返回新句柄；close 消费句柄；其余入口只借用。

namespace std.adaptor.windows.io;

using std.adaptor.windows.io;

using std.io::{
    FileHandle,
    FileOpenMode,
    IoError,
    WriteFailure,
    file_handle,
    io_failed,
    io_invalid_encoding,
    io_invalid_input,
    read_file,
};
using std.types::{Result, Option, Some, None, Fine, Fail};
using std.collection::{ArrayView, ArrayList, array_view};
using std.text::{
    utf8,
    Utf8Text,
    Utf8DecodeError,
    Utf16DecodeError,
    decode_char_at,
    encode_char,
    decode_utf16_at,
    encode_utf16,
};

# 外部不透明原生文件对象占位：仅作为指针被指类型，不构造、不解引用。
structure NativeFileHandle { }

# ── Win32 文件系统绑定（直接访问系统接口）──────────────────────────────

[c("kernel32", "CreateFileW")]
private micro __create_file_w(
    path: ◇u16,
    access: u32,
    share: u32,
    security: ◇u8,
    disposition: u32,
    flags: u32,
    template: ◆NativeFileHandle
): ◆NativeFileHandle

[c("kernel32", "ReadFile")]
private micro __read_file(
    handle: ◆NativeFileHandle,
    buffer: ◆u8,
    length: u32,
    written: ◆u32,
    overlapped: ◇u8
): i32

[c("kernel32", "WriteFile")]
private micro __write_file(
    handle: ◆NativeFileHandle,
    buffer: ◇u8,
    length: u32,
    written: ◆u32,
    overlapped: ◇u8
): i32

[c("kernel32", "FlushFileBuffers")]
private micro __flush_file_buffers(handle: ◆NativeFileHandle): i32

[c("kernel32", "CloseHandle")]
private micro __close_handle(handle: ◆NativeFileHandle): i32

[c("kernel32", "GetFileAttributesW")]
private micro __get_file_attributes_w(path: ◇u16): u32

[c("kernel32", "CreateDirectoryW")]
private micro __create_directory_w(path: ◇u16, security: ◇u8): i32

[c("kernel32", "MoveFileExW")]
private micro __move_file_ex_w(source: ◇u16, destination: ◇u16, flags: u32): i32

[c("kernel32", "DeleteFileW")]
private micro __delete_file_w(path: ◇u16): i32

[c("kernel32", "GetCurrentProcessId")]
private micro __get_current_process_id(): u32

[c("kernel32", "GetCurrentThreadId")]
private micro __get_current_thread_id(): u32

[c("kernel32", "GetCurrentDirectoryW")]
private micro __get_current_directory_w(length: u32, buffer: ◆u16): u32

[c("kernel32", "FindFirstFileW")]
private micro __find_first_file_w(path: ◇u16, data: ◆u8): ◆NativeFileHandle

[c("kernel32", "FindNextFileW")]
private micro __find_next_file_w(handle: ◆NativeFileHandle, data: ◆u8): i32

[c("kernel32", "FindClose")]
private micro __find_close(handle: ◆NativeFileHandle): i32

[c("kernel32", "GetLastError")]
private micro __get_last_error(): u32

# ── 目标适配器私有类型化桥（x86-64 机器 lane 的物理访存/分配/数组视图）──

[x86_64_operator("slot.address")]
private micro __usize_slot(): ◆usize { }

[x86_64_operator("slot.address")]
private micro __u32_slot(): ◆u32 { }

[x86_64_operator("memory.alloc")]
private micro __memory_alloc(size: usize): ◆u8 { }

[x86_64_operator("memory.release")]
private micro __memory_release(pointer: ◆u8): unit { }

[x86_64_operator("pointer.null")]
private micro __null_const_u8(): ◇u8 { }

[x86_64_operator("pointer.null")]
private micro __null_mut_u16(): ◆u16 { }

[x86_64_operator("pointer.null")]
private micro __null_handle(): ◆NativeFileHandle { }

[x86_64_operator("pointer.byte_offset")]
private micro __offset_const_u16(pointer: ◇u16, offset: usize): ◇u16 { }

[x86_64_operator("bytes.pack_range")]
private micro __bytes_pack_range(data: [u8], offset: usize, length: usize): ◆u8 { }

[x86_64_operator("bytes.unpack")]
private micro __bytes_unpack(pointer: ◇u8, length: usize): [u8] { }

[x86_64_operator("u16.pack")]
private micro __u16_pack(values: [u16]): ◆u16 { }

[x86_64_operator("u16.unpack")]
private micro __u16_unpack(pointer: ◇u16, length: usize): [u16] { }

# ── 错误映射 ───────────────────────────────────────────────────────────

# Win32 错误码到 std.io 错误种类：参数/路径形态错误映射为 InvalidInput，
# 其余系统失败统一映射为 Failed。调用点必须在任何其他 Win32 调用前读取
# GetLastError，避免释放路径缓冲时改写线程错误码。
private micro map_last_error(code: u32) -> IoError {
    if code == 123 as u32 || code == 111 as u32 || code == 161 as u32 {
        return io_invalid_input()
    }
    return io_failed()
}

private micro is_invalid_handle(handle: ◆NativeFileHandle) -> bool {
    return (handle as i64) == (-1 as i64)
}

private micro handle_of(handle: FileHandle) -> ◆NativeFileHandle {
    return handle._host as ◆NativeFileHandle
}

# ── UTF-8 / UTF-16 转换（全部在本标准库实现）──────────────────────────

private micro bytes_to_text(bytes: [u8]) -> utf8 {
    return Utf8Text::from_bytes_unchecked(bytes)
}

private micro contains_nul(text: utf8) -> bool {
    let bytes: [u8] = text.bytes()
    let size: usize = bytes.length()
    let mut index: usize = 0
    while index < size {
        if bytes⁅index⁆ == 0 as u8 {
            return true
        }
        index = index + 1
    }
    return false
}

private micro utf8_to_utf16_units(text: utf8) -> [u16] {
    let bytes: [u8] = text.bytes()
    let size: usize = bytes.length()
    let mut units: ArrayList<u16> = ArrayList::new(size)
    let mut position: usize = 0
    while position < size {
        let decoded: Result<(char, usize), Utf8DecodeError> = decode_char_at(bytes, position)
        let pair: (char, usize) = decoded.unwrap()
        let encoded: [u16] = encode_utf16(pair.0)
        let mut unit_index: usize = 0
        while unit_index < encoded.length() {
            units.push(encoded⁅unit_index⁆)
            unit_index = unit_index + 1
        }
        position = position + pair.1
    }
    return units.to_array()
}

private micro utf16_units_to_utf8(units: [u16]) -> Result<utf8, IoError> {
    let size: usize = units.length()
    let mut bytes: ArrayList<u8> = ArrayList::new(size)
    let mut position: usize = 0
    while position < size {
        let decoded: Result<(char, usize), Utf16DecodeError> = decode_utf16_at(units, position)
        match decoded {
            case Fine(pair):
                let encoded: [u8] = encode_char(pair.0)
                let mut byte_index: usize = 0
                while byte_index < encoded.length() {
                    bytes.push(encoded⁅byte_index⁆)
                    byte_index = byte_index + 1
                }
                position = position + pair.1
            case Fail(error):
                return Fail { error: io_invalid_encoding() }
        }
    }
    let packed: [u8] = bytes.to_array()
    match Utf8Text::from_bytes(packed) {
        case Fine(text):
            return Fine { value: text }
        case Fail(error):
            return Fail { error: io_invalid_encoding() }
    }
}

# 把 UTF-8 路径编码成 NUL 终止 UTF-16 缓冲；调用方负责释放。
private micro pack_path(text: utf8) -> ◆u16 {
    let units: [u16] = utf8_to_utf16_units(text)
    return __u16_pack(units)
}

# 从 NUL 终止 UTF-16 缓冲读取最多 capacity 个码元（不含 NUL）。
private micro unpack_utf16_until_nul(pointer: ◇u16, capacity: usize) -> [u16] {
    let mut length: usize = 0
    while length < capacity {
        let unit: u16 = __offset_const_u16(pointer, length + length).◇
        if unit == 0 as u16 {
            break
        }
        length = length + 1
    }
    return __u16_unpack(pointer, length)
}

# ── 路径与目录辅助 ─────────────────────────────────────────────────────

private micro is_separator(byte: u8) -> bool {
    return byte == 92 as u8 || byte == 47 as u8
}

private micro path_ends_with_separator(path: utf8) -> bool {
    let bytes: [u8] = path.bytes()
    let size: usize = bytes.length()
    if size == 0 {
        return false
    }
    return is_separator(bytes⁅size - (1)⁆)
}

private micro join_path(base: utf8, name: utf8) -> utf8 {
    if path_ends_with_separator(base) {
        return base ++ name
    }
    return base ++ "\\" ++ name
}

private micro slice_bytes_to_text(bytes: [u8], start: usize, end: usize) -> utf8 {
    let mut out: ArrayList<u8> = ArrayList::new(end - start)
    let mut index: usize = start
    while index < end {
        out.push(bytes⁅index⁆)
        index = index + 1
    }
    return bytes_to_text(out.to_array())
}

private micro is_drive_only_prefix(bytes: [u8], end: usize) -> bool {
    if end != 2 {
        return false
    }
    return bytes⁅1⁆ == 58 as u8
}

private micro file_attributes_of(path: utf8) -> u32 {
    let wide: ◆u16 = pack_path(path)
    let attributes: u32 = __get_file_attributes_w(wide as ◇u16)
    __memory_release(wide as ◆u8)
    return attributes
}

private micro create_single_directory(path: utf8) -> Option<IoError> {
    let wide: ◆u16 = pack_path(path)
    let created: i32 = __create_directory_w(wide as ◇u16, __null_const_u8())
    let error_code: u32 = __get_last_error()
    __memory_release(wide as ◆u8)
    if created != 0 as i32 {
        return None
    }
    if error_code == 183 as u32 {
        let attributes: u32 = file_attributes_of(path)
        if attributes != 4294967295 as u32 && (attributes & (16 as u32)) != 0 as u32 {
            return None
        }
        return Some(io_failed())
    }
    return Some(map_last_error(error_code))
}

# 逐级创建缺失祖先：目录已存在视为成功，同名文件占位是 OS 失败。
private micro create_directory_tree(path: utf8) -> Option<IoError> {
    let bytes: [u8] = path.bytes()
    let size: usize = bytes.length()
    if size == 0 {
        return Some(io_invalid_input())
    }
    let unc: bool = size >= 2 && bytes⁅0⁆ == 92 as u8 && bytes⁅1⁆ == 92 as u8
    let mut separators: usize = 0
    let mut index: usize = 0
    while index < size {
        let byte: u8 = bytes⁅index⁆
        if is_separator(byte) {
            separators = separators + 1
            if index > 0 {
                let skip: bool = is_drive_only_prefix(bytes, index) || (unc && separators <= 3)
                if !skip {
                    let prefix: utf8 = slice_bytes_to_text(bytes, 0, index)
                    let result: Option<IoError> = create_single_directory(prefix)
                    if result.is_some() {
                        return result
                    }
                }
            }
        }
        index = index + 1
    }
    return create_single_directory(path)
}

# ── glob 匹配与路径排序 ────────────────────────────────────────────────

private micro utf8_compare(left: utf8, right: utf8) -> i32 {
    let left_bytes: [u8] = left.bytes()
    let right_bytes: [u8] = right.bytes()
    let left_size: usize = left_bytes.length()
    let right_size: usize = right_bytes.length()
    let mut index: usize = 0
    while index < left_size && index < right_size {
        let left_byte: u32 = left_bytes⁅index⁆ as u32
        let right_byte: u32 = right_bytes⁅index⁆ as u32
        if left_byte < right_byte {
            return -1 as i32
        }
        if left_byte > right_byte {
            return 1 as i32
        }
        index = index + 1
    }
    if left_size < right_size {
        return -1 as i32
    }
    if left_size > right_size {
        return 1 as i32
    }
    return 0 as i32
}

private micro sort_paths(paths: [utf8]) -> [utf8] {
    let mut sorted: [utf8] = paths
    let count: usize = sorted.length()
    let mut index: usize = 1
    while index < count {
        let current: utf8 = sorted⁅index⁆
        let mut cursor: usize = index
        while cursor > 0 {
            let previous: utf8 = sorted⁅cursor - (1)⁆
            if utf8_compare(previous, current) <= 0 as i32 {
                break
            }
            sorted⁅cursor⁆ = previous
            cursor = cursor - 1
        }
        sorted⁅cursor⁆ = current
        index = index + 1
    }
    return sorted
}

private micro glob_pattern_matches(pattern: utf8, name: utf8) -> bool {
    let lowered_pattern: utf8 = pattern.to_lower()
    let lowered_name: utf8 = name.to_lower()
    let pattern_length: usize = lowered_pattern.length()
    let name_length: usize = lowered_name.length()
    let mut pattern_index: usize = 0
    let mut name_index: usize = 0
    let mut star: Option<usize> = None
    let mut retry_name: usize = 0
    while name_index < name_length {
        if pattern_index < pattern_length {
            let pattern_code: u32 = lowered_pattern.character_at(pattern_index) as u32
            let name_code: u32 = lowered_name.character_at(name_index) as u32
            if pattern_code == 63 as u32 || pattern_code == name_code {
                pattern_index = pattern_index + 1
                name_index = name_index + 1
                continue
            }
            if pattern_code == 42 as u32 {
                star = Some(pattern_index)
                retry_name = name_index
                pattern_index = pattern_index + 1
                continue
            }
        }
        match star {
            case Some(star_index):
                pattern_index = star_index + 1
                retry_name = retry_name + 1
                name_index = retry_name
            case None:
                return false
        }
    }
    while pattern_index < pattern_length {
        let pattern_code: u32 = lowered_pattern.character_at(pattern_index) as u32
        if pattern_code != 42 as u32 {
            break
        }
        pattern_index = pattern_index + 1
    }
    return pattern_index == pattern_length
}

# ── std.io 文件合同 provider ───────────────────────────────────────────

[host_provider(std::io::fs_open)]
micro fs_open(path: utf8, mode: FileOpenMode) -> Result<FileHandle, IoError> {
    if path.byte_length() == 0 || contains_nul(path) {
        return Fail { error: io_invalid_input() }
    }
    match mode {
        case Read:
            return open_with(path, 2147483648 as u32, 3 as u32)
        case Write:
            return open_with(path, 1073741824 as u32, 2 as u32)
        case Append:
            return open_with(path, 4 as u32, 4 as u32)
        case ReadWrite:
            return open_with(path, 3221225472 as u32, 4 as u32)
    }
}

private micro open_with(path: utf8, access: u32, disposition: u32) -> Result<FileHandle, IoError> {
    let wide: ◆u16 = pack_path(path)
    let native: ◆NativeFileHandle = __create_file_w(
        wide as ◇u16,
        access,
        7 as u32,
        __null_const_u8(),
        disposition,
        128 as u32,
        __null_handle()
    )
    let error_code: u32 = __get_last_error()
    __memory_release(wide as ◆u8)
    if is_invalid_handle(native) {
        return Fail { error: map_last_error(error_code) }
    }
    return Fine { value: file_handle(native as any) }
}

private micro delete_staging_file(path: utf8) -> unit {
    let wide: ◆u16 = pack_path(path)
    __delete_file_w(wide as ◇u16)
    __memory_release(wide as ◆u8)
}

private micro verify_staging_file(path: utf8, bytes: [u8]) -> bool {
    match read_file(path) {
        case Fine(written):
            if written.length() != bytes.length() {
                return false
            }
            let mut index: usize = 0
            while index < bytes.length() {
                if written⁅index⁆ != bytes⁅index⁆ {
                    return false
                }
                index = index + 1
            }
            return true
        case Fail(error):
            return false
    }
}

[host_provider(std::io::fs_commit_verified_file)]
micro fs_commit_verified_file(path: utf8, bytes: [u8]) -> Result<usize, IoError> {
    let process_id: u32 = __get_current_process_id()
    let thread_id: u32 = __get_current_thread_id()
    let staging: utf8 = path ++ ".stage-{process_id}-{thread_id}"
    let opened: Result<FileHandle, IoError> = open_with(staging, 1073741824 as u32, 1 as u32)
    match opened {
        case Fail(error):
            return Fail { error: error }
        case Fine(handle):
            let mut offset: usize = 0
            let mut failed: bool = false
            while offset < bytes.length() && !failed {
                match fs_write(handle, array_view(bytes, offset, bytes.length() - offset)) {
                    case Fine(count):
                        if count == 0 || count > bytes.length() - offset {
                            failed = true
                        }
                        else {
                            offset = offset + count
                        }
                    case Fail(error):
                        failed = true
                }
            }
            let flush_error: Option<IoError> = fs_flush(handle)
            let close_error: Option<IoError> = fs_close(handle)
            if failed || flush_error.is_some() || close_error.is_some() || !verify_staging_file(staging, bytes) {
                delete_staging_file(staging)
                return Fail { error: io_failed() }
            }
            let old_path: ◆u16 = pack_path(staging)
            let new_path: ◆u16 = pack_path(path)
            # MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH; no cross-volume copy.
            let moved: i32 = __move_file_ex_w(old_path as ◇u16, new_path as ◇u16, 9 as u32)
            let error_code: u32 = __get_last_error()
            __memory_release(old_path as ◆u8)
            __memory_release(new_path as ◆u8)
            if moved == 0 {
                delete_staging_file(staging)
                return Fail { error: map_last_error(error_code) }
            }
            return Fine { value: offset }
    }
}

private micro write_verified_staging(staging: utf8, bytes: [u8]) -> bool {
    match open_with(staging, 1073741824 as u32, 1 as u32) {
        case Fail(error):
            return false
        case Fine(handle):
            let mut offset: usize = 0
            let mut failed: bool = false
            while offset < bytes.length() && !failed {
                match fs_write(handle, array_view(bytes, offset, bytes.length() - offset)) {
                    case Fine(count):
                        if count == 0 || count > bytes.length() - offset {
                            failed = true
                        }
                        else {
                            offset = offset + count
                        }
                    case Fail(error):
                        failed = true
                }
            }
            let flush_error: Option<IoError> = fs_flush(handle)
            let close_error: Option<IoError> = fs_close(handle)
            if failed || flush_error.is_some() || close_error.is_some() || !verify_staging_file(staging, bytes) {
                return false
            }
            return true
    }
}

private micro move_file_overwrite(from: utf8, to: utf8) -> bool {
    let old_path: ◆u16 = pack_path(from)
    let new_path: ◆u16 = pack_path(to)
    # MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH; no cross-volume copy.
    let moved: i32 = __move_file_ex_w(old_path as ◇u16, new_path as ◇u16, 9 as u32)
    __memory_release(old_path as ◆u8)
    __memory_release(new_path as ◆u8)
    return moved != 0
}

[host_provider(std::io::fs_commit_verified_generation)]
micro fs_commit_verified_generation(
    primary_path: utf8,
    primary_bytes: [u8],
    resource_path: utf8,
    resource_bytes: [u8]
) -> Result<usize, IoError> {
    if primary_path.byte_length() == 0 || contains_nul(primary_path) {
        return Fail { error: io_invalid_input() }
    }
    let tracks_resource: bool = resource_path.byte_length() > 0
    if tracks_resource && contains_nul(resource_path) {
        return Fail { error: io_invalid_input() }
    }
    let has_resource: bool = tracks_resource && resource_bytes.length() > 0
    let process_id: u32 = __get_current_process_id()
    let thread_id: u32 = __get_current_thread_id()
    let primary_stage: utf8 = primary_path ++ ".stage-{process_id}-{thread_id}"
    let primary_backup: utf8 = primary_path ++ ".bak-{process_id}-{thread_id}"
    let resource_stage: utf8 = resource_path ++ ".stage-{process_id}-{thread_id}"
    let resource_backup: utf8 = resource_path ++ ".bak-{process_id}-{thread_id}"
    if !write_verified_staging(primary_stage, primary_bytes) {
        delete_staging_file(primary_stage)
        return Fail { error: io_failed() }
    }
    if has_resource && !write_verified_staging(resource_stage, resource_bytes) {
        delete_staging_file(primary_stage)
        delete_staging_file(resource_stage)
        return Fail { error: io_failed() }
    }
    let primary_existed: bool = fs_file_exists(primary_path)
    let resource_existed: bool = tracks_resource && fs_file_exists(resource_path)
    if primary_existed {
        delete_staging_file(primary_backup)
        if !move_file_overwrite(primary_path, primary_backup) {
            delete_staging_file(primary_stage)
            if has_resource {
                delete_staging_file(resource_stage)
            }
            return Fail { error: io_failed() }
        }
    }
    if resource_existed {
        delete_staging_file(resource_backup)
        if !move_file_overwrite(resource_path, resource_backup) {
            if primary_existed {
                move_file_overwrite(primary_backup, primary_path)
            }
            delete_staging_file(primary_stage)
            delete_staging_file(resource_stage)
            return Fail { error: io_failed() }
        }
    }
    if !move_file_overwrite(primary_stage, primary_path) {
        if primary_existed {
            move_file_overwrite(primary_backup, primary_path)
        }
        if resource_existed {
            move_file_overwrite(resource_backup, resource_path)
        }
        delete_staging_file(primary_stage)
        if has_resource {
            delete_staging_file(resource_stage)
        }
        return Fail { error: io_failed() }
    }
    if has_resource && !move_file_overwrite(resource_stage, resource_path) {
        delete_staging_file(primary_path)
        if primary_existed {
            move_file_overwrite(primary_backup, primary_path)
        }
        if resource_existed {
            move_file_overwrite(resource_backup, resource_path)
        }
        delete_staging_file(resource_stage)
        return Fail { error: io_failed() }
    }
    if primary_existed {
        delete_staging_file(primary_backup)
    }
    if resource_existed {
        delete_staging_file(resource_backup)
    }
    return Fine { value: primary_bytes.length() + resource_bytes.length() }
}

[host_provider(std::io::fs_read)]
micro fs_read(handle: FileHandle, max: usize) -> Result<[u8], IoError> {
    if max == 0 {
        let empty: [u8] = []
        return Fine { value: empty }
    }
    let buffer: ◆u8 = __memory_alloc(max)
    let written: ◆u32 = __u32_slot()
    let request: u32 = if max > 4294967295 { 4294967295 as u32 } else { max as u32 }
    let read_ok: i32 = __read_file(handle_of(handle), buffer, request, written, __null_const_u8())
    let error_code: u32 = __get_last_error()
    if read_ok == 0 as i32 {
        __memory_release(buffer)
        if error_code == 38 as u32 {
            let empty: [u8] = []
            return Fine { value: empty }
        }
        return Fail { error: map_last_error(error_code) }
    }
    let count: usize = written.◇ as usize
    if count == 0 {
        __memory_release(buffer)
        let empty: [u8] = []
        return Fine { value: empty }
    }
    let data: [u8] = __bytes_unpack(buffer as ◇u8, count)
    __memory_release(buffer)
    return Fine { value: data }
}

[host_provider(std::io::fs_write)]
micro fs_write(handle: FileHandle, bytes: ArrayView<u8>) -> Result<usize, WriteFailure> {
    let count: usize = bytes._length
    let offset: usize = bytes._offset
    let source: [u8] = bytes._source
    if count == 0 {
        return Fine { value: 0 }
    }
    let packed: ◆u8 = __bytes_pack_range(source, offset, count)
    let written: ◆u32 = __u32_slot()
    let request: u32 = if count > 4294967295 { 4294967295 as u32 } else { count as u32 }
    let write_ok: i32 = __write_file(handle_of(handle), packed as ◇u8, request, written, __null_const_u8())
    let error_code: u32 = __get_last_error()
    let absorbed: usize = written.◇ as usize
    __memory_release(packed)
    if write_ok == 0 as i32 {
        # Win32 WriteFile 失败不吸收任何前缀字节。
        return Fail { error: WriteFailure { absorbed: 0, error: map_last_error(error_code) } }
    }
    return Fine { value: absorbed }
}

[host_provider(std::io::fs_flush)]
micro fs_flush(handle: FileHandle) -> Option<IoError> {
    let flushed: i32 = __flush_file_buffers(handle_of(handle))
    let error_code: u32 = __get_last_error()
    if flushed != 0 as i32 {
        return None
    }
    return Some(map_last_error(error_code))
}

[host_provider(std::io::fs_close)]
micro fs_close(handle: FileHandle) -> Option<IoError> {
    let closed: i32 = __close_handle(handle_of(handle))
    let error_code: u32 = __get_last_error()
    if closed != 0 as i32 {
        return None
    }
    return Some(map_last_error(error_code))
}

[host_provider(std::io::fs_file_exists)]
micro fs_file_exists(path: utf8) -> bool {
    if path.byte_length() == 0 || contains_nul(path) {
        return false
    }
    let attributes: u32 = file_attributes_of(path)
    if attributes == 4294967295 as u32 {
        return false
    }
    return (attributes & (16 as u32)) == 0 as u32
}

[host_provider(std::io::fs_directory_exists)]
micro fs_directory_exists(path: utf8) -> bool {
    if path.byte_length() == 0 || contains_nul(path) {
        return false
    }
    let attributes: u32 = file_attributes_of(path)
    if attributes == 4294967295 as u32 {
        return false
    }
    return (attributes & (16 as u32)) != 0 as u32
}

[host_provider(std::io::fs_create_directory)]
micro fs_create_directory(path: utf8) -> Option<IoError> {
    if path.byte_length() == 0 || contains_nul(path) {
        return Some(io_invalid_input())
    }
    return create_directory_tree(path)
}

[host_provider(std::io::fs_current_directory)]
micro fs_current_directory() -> Result<utf8, IoError> {
    let probe: u32 = __get_current_directory_w(0 as u32, __null_mut_u16())
    let probe_error: u32 = __get_last_error()
    if probe == 0 as u32 {
        return Fail { error: map_last_error(probe_error) }
    }
    let mut capacity: u32 = probe
    let mut raw: ◆u8 = __memory_alloc((capacity as usize) + (capacity as usize))
    let mut written: u32 = __get_current_directory_w(capacity, raw as ◆u16)
    let mut last_error: u32 = __get_last_error()
    while written > capacity {
        __memory_release(raw)
        capacity = written
        raw = __memory_alloc((capacity as usize) + (capacity as usize))
        written = __get_current_directory_w(capacity, raw as ◆u16)
        last_error = __get_last_error()
    }
    if written == 0 as u32 {
        __memory_release(raw)
        return Fail { error: map_last_error(last_error) }
    }
    let units: [u16] = __u16_unpack(raw as ◇u16, written as usize)
    __memory_release(raw)
    return utf16_units_to_utf8(units)
}

private micro collect_files(directory: utf8, pattern: utf8, recursive: bool) -> Result<[utf8], IoError> {
    let find_data: ◆u8 = __memory_alloc(592)
    let search: utf8 = join_path(directory, "*")
    let wide: ◆u16 = pack_path(search)
    let handle: ◆NativeFileHandle = __find_first_file_w(wide as ◇u16, find_data)
    let first_error: u32 = __get_last_error()
    __memory_release(wide as ◆u8)
    if is_invalid_handle(handle) {
        __memory_release(find_data)
        return Fail { error: map_last_error(first_error) }
    }
    let mut paths: ArrayList<utf8> = ArrayList::new(0)
    let mut keep_going: bool = true
    while keep_going {
        let attributes: u32 = (find_data as ◇u32).◇
        let name_pointer: ◇u16 = __offset_const_u16(find_data as ◇u16, 44)
        let name_units: [u16] = unpack_utf16_until_nul(name_pointer, 260)
        let name_result: Result<utf8, IoError> = utf16_units_to_utf8(name_units)
        match name_result {
            case Fail(error):
                __find_close(handle)
                __memory_release(find_data)
                return Fail { error: error }
            case Fine(name):
                if name != "." && name != ".." {
                    let full_path: utf8 = join_path(directory, name)
                    if (attributes & (16 as u32)) != 0 as u32 {
                        if recursive {
                            let nested: Result<[utf8], IoError> = collect_files(full_path, pattern, recursive)
                            match nested {
                                case Fine(items):
                                    let mut item_index: usize = 0
                                    while item_index < items.length() {
                                        paths.push(items⁅item_index⁆)
                                        item_index = item_index + 1
                                    }
                                case Fail(error):
                                    __find_close(handle)
                                    __memory_release(find_data)
                                    return Fail { error: error }
                            }
                        }
                    }
                    else {
                        if glob_pattern_matches(pattern, name) {
                            paths.push(full_path)
                        }
                    }
                }
        }
        let more: i32 = __find_next_file_w(handle, find_data)
        if more == 0 as i32 {
            let next_error: u32 = __get_last_error()
            if next_error != 18 as u32 && next_error != 0 as u32 {
                __find_close(handle)
                __memory_release(find_data)
                return Fail { error: map_last_error(next_error) }
            }
            keep_going = false
        }
    }
    __find_close(handle)
    __memory_release(find_data)
    let collected: [utf8] = paths.to_array()
    return Fine { value: sort_paths(collected) }
}

[host_provider(std::io::fs_list_directory)]
micro fs_list_directory(path: utf8, pattern: utf8, recursive: bool) -> Result<[utf8], IoError> {
    if path.byte_length() == 0 || contains_nul(path) || contains_nul(pattern) {
        return Fail { error: io_invalid_input() }
    }
    let mut effective_pattern: utf8 = pattern
    if effective_pattern.byte_length() == 0 {
        effective_pattern = "*"
    }
    return collect_files(path, effective_pattern, recursive)
}
