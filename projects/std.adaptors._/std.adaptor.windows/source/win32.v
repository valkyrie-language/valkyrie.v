# std.adaptor.windows: Win32 API
# [c] 绑定 Windows 平台 C 约定原生 API（本质上是 cdecl/stdcall 调用约定）
# Win32 API 使用 UTF-16 (wchar_t)，字符串参数使用 ◇u16/◆u16 原始指针；
# 句柄使用 ◆Win32Handle，不在 ABI 边界用 i32 模拟地址。

namespace std.adaptor.windows;

using std.adaptor.windows;

# An external handle is only used behind a pointer.
[opaque]
structure Win32Handle { }

#region 窗口

[c("user32", "MessageBoxW")]
micro win_message_box(owner: ◆Win32Handle, text: ◇u16, title: ◇u16, flags: u32): i32

[c("user32", "CreateWindowExW")]
micro win_create_window(ex_style: u32, class_name: ◇u16, window_name: ◇u16, style: u32, x: i32, y: i32, w: i32, h: i32, parent: ◆Win32Handle, menu: ◆Win32Handle, instance: ◆Win32Handle, param: ◆u8): ◆Win32Handle

[c("user32", "ShowWindow")]
micro win_show_window(handle: ◆Win32Handle, cmd: i32): i32

[c("user32", "UpdateWindow")]
micro win_update_window(handle: ◆Win32Handle): i32

[c("user32", "GetMessageW")]
micro win_get_message(msg: ◆u8, handle: ◆Win32Handle, filter_min: u32, filter_max: u32): i32

[c("user32", "TranslateMessage")]
micro win_translate_message(msg: ◇u8): i32

[c("user32", "DispatchMessageW")]
micro win_dispatch_message(msg: ◇u8): i64

[c("user32", "PostQuitMessage")]
micro win_post_quit_message(exit_code: i32): unit

#endregion

#region 控制台

[c("kernel32", "GetStdHandle")]
micro win_get_std_handle(nstd: u32): ◆Win32Handle

[c("kernel32", "GetConsoleMode")]
micro win_get_console_mode(handle: ◆Win32Handle, mode: ◆u32): i32

[c("kernel32", "WriteConsoleW")]
micro win_write_console(handle: ◆Win32Handle, buf: ◇u16, length: u32, written: ◆u32, reserved: ◇u8): i32

[c("kernel32", "ReadConsoleW")]
micro win_read_console(handle: ◆Win32Handle, buf: ◆u16, length: u32, read: ◆u32, control: ◆u8): i32

[c("kernel32", "AllocConsole")]
micro win_alloc_console(): i32

[c("kernel32", "FreeConsole")]
micro win_free_console(): i32

#endregion

#region 内存

# LPTR (LMEM_FIXED | LMEM_ZEROINIT, 0x40) returns a stable pointer or NULL.
# Only LocalFree may release the base returned by LocalAlloc.
[c("kernel32", "LocalAlloc")]
micro win_local_alloc(flags: u32, bytes: usize): ◆u8

[c("kernel32", "LocalFree")]
private micro win_local_free(block: ◆u8): ◆u8

[host_provider(std::native::memory::allocate_zeroed)]
micro win_allocate_zeroed(bytes: usize) -> ◆u8 {
    if bytes == 0 { return 0_usize as ◆u8 }
    return win_local_alloc(0x40_u32, bytes)
}

[host_provider(std::native::memory::release_block)]
micro win_release_block(block: ◆u8) -> bool {
    if (block as usize) == 0 { return false }
    let retained: ◆u8 = win_local_free(block)
    return (retained as usize) == 0
}

micro win_release_local(block: ◆u8) -> unit {
    let retained: ◆u8 = win_local_free(block)
    if (retained as usize) != 0 { std::types::panic("LocalFree failed") }
}

[c("kernel32", "VirtualAlloc")]
micro win_virtual_alloc(addr: ◇u8, size: usize, alloc_type: u32, protect: u32): ◆u8

[c("kernel32", "VirtualFree")]
micro win_virtual_free(addr: ◆u8, size: usize, free_type: u32): i32

[c("kernel32", "VirtualProtect")]
micro win_virtual_protect(addr: ◆u8, size: usize, new_protect: u32, old_protect: ◆u32): i32

#endregion

#region 进程与线程

[c("kernel32", "GetCurrentProcessId")]
micro win_get_pid(): u32

[c("kernel32", "GetCurrentThreadId")]
micro win_get_tid(): u32

[c("kernel32", "Sleep")]
micro win_sleep(ms: u32): unit

[c("kernel32", "GetTickCount")]
micro win_get_tick_count(): u32

[c("kernel32", "QueryPerformanceFrequency")]
micro win_query_performance_frequency(frequency: ◆i64): i32

[c("kernel32", "QueryPerformanceCounter")]
micro win_query_performance_counter(counter: ◆i64): i32

[c("kernel32", "GetSystemTimeAsFileTime")]
micro win_get_system_time_as_file_time(file_time: ◆i64): unit

#endregion

#region COM 初始化

[c("ole32", "CoInitializeEx")]
micro co_initialize(reserved: ◇u8, apartment: u32): i32

[c("ole32", "CoUninitialize")]
micro co_uninitialize(): unit

[c("ole32", "CoCreateInstance")]
micro co_create_instance(clsid: ◇u8, outer: ◆Win32Handle, cls_ctx: u32, iid: ◇u8, out: ◆u8): i32

#endregion
