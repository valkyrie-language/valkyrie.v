# std.adaptor.windows: Win32 API
# [c] 绑定 Windows 平台 C 约定原生 API（本质上是 cdecl/stdcall 调用约定）
# [com] 绑定 Windows COM 接口方法（vtable 调用）
# [syscall] 绑定 Windows NT 系统调用（Nt* 系列函数）
# Win32 API 使用 UTF-16 (wchar_t)，字符串参数使用 ◇u16/◆u16 原始指针；
# 句柄使用 ◆Win32Handle，不在 ABI 边界用 i32 模拟地址。
# 占坑：待实现

# 外部不透明 Win32 句柄占位：仅作为指针被指类型，不构造、不解引用。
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
micro win_get_std_handle(nstd: i32): ◆Win32Handle

[c("kernel32", "WriteConsoleW")]
micro win_write_console(handle: ◆Win32Handle, buf: ◇u16, length: u32, written: ◆u32): i32

[c("kernel32", "ReadConsoleW")]
micro win_read_console(handle: ◆Win32Handle, buf: ◆u16, length: u32, read: ◆u32): i32

[c("kernel32", "AllocConsole")]
micro win_alloc_console(): i32

[c("kernel32", "FreeConsole")]
micro win_free_console(): i32

#endregion

#region 内存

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

#region COM 接口

[com("IUnknown", "QueryInterface")]
micro com_query_interface(this: ◆Win32Handle, riid: ◇u8, out: ◆u8): i32

[com("IUnknown", "AddRef")]
micro com_add_ref(this: ◆Win32Handle): u32

[com("IUnknown", "Release")]
micro com_release(this: ◆Win32Handle): u32

[com("IDispatch", "GetTypeInfoCount")]
micro com_get_type_info_count(this: ◆Win32Handle, count: ◆u32): i32

[com("IDispatch", "GetTypeInfo")]
micro com_get_type_info(this: ◆Win32Handle, index: u32, lcid: u32, out: ◆u8): i32

[com("IDispatch", "GetIDsOfNames")]
micro com_get_ids_of_names(this: ◆Win32Handle, riid: ◇u8, names: ◇u8, count: u32, lcid: u32, ids: ◆u8): i32

[com("IDispatch", "Invoke")]
micro com_invoke(this: ◆Win32Handle, id: u32, riid: ◇u8, lcid: u32, flags: u16, params: ◇u8, result: ◆u8, excep: ◆u8, arg_err: ◆u32): i32

#endregion

#region COM 初始化

[c("ole32", "CoInitializeEx")]
micro co_initialize(reserved: ◇u8, apartment: u32): i32

[c("ole32", "CoUninitialize")]
micro co_uninitialize(): unit

[c("ole32", "CoCreateInstance")]
micro co_create_instance(clsid: ◇u8, outer: ◆Win32Handle, cls_ctx: u32, iid: ◇u8, out: ◆u8): i32

#endregion

#region NT 系统调用

[syscall("NtCreateFile")]
micro nt_create_file(handle: ◆Win32Handle, access: u32, obj_attr: ◆u8, io_status: ◆u8, alloc_size: ◆i64, file_attr: u32, share_access: u32, disposition: u32, options: u32, ea: ◇u8, ea_length: u32): i32

[syscall("NtClose")]
micro nt_close(handle: ◆Win32Handle): i32

[syscall("NtReadFile")]
micro nt_read_file(handle: ◆Win32Handle, event: ◆Win32Handle, apc: ◇u8, apc_ctx: ◆u8, io_status: ◆u8, buf: ◆u8, length: u32, offset: ◇i64, key: ◇u32): i32

[syscall("NtWriteFile")]
micro nt_write_file(handle: ◆Win32Handle, event: ◆Win32Handle, apc: ◇u8, apc_ctx: ◆u8, io_status: ◆u8, buf: ◇u8, length: u32, offset: ◇i64, key: ◇u32): i32

#endregion
