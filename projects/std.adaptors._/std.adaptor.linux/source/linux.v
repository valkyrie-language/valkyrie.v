# std.adaptor.linux: Linux 内核系统调用
# 标准库只通过 [syscall] 绑定内核入口（不依赖 libc）。
# 用户代码若需 libc，可用 [c("libc", ...)] FFI。
# 指针参数使用 Valkyrie 原始指针类型：◇u8/◆u8 为只读/可写字节缓冲，
# ◇(◇u8) 为指针数组，◆u32/◆i32/◆i64 为出参槽；不在 ABI 边界用 i32/u64
# 模拟地址。

#region 文件描述符

[syscall(1)]
micro sys_write(fd: i32, buf: ◇u8, length: usize): i64

[syscall(0)]
micro sys_read(fd: i32, buf: ◆u8, length: usize): i64

[syscall(3)]
micro sys_close(fd: i32): i64

[syscall(2)]
micro sys_open(path: ◇u8, flags: u32, mode: u32): i64

[syscall(8)]
micro sys_lseek(fd: i32, offset: i64, whence: u32): i64

[syscall(72)]
micro sys_fcntl(fd: i32, cmd: u32, arg: ◆u8): i64

[syscall(16)]
micro sys_ioctl(fd: i32, request: u64, arg: ◆u8): i64

#endregion

#region 文件系统

[syscall(4)]
micro sys_stat(path: ◇u8, buf: ◆u8): i64

[syscall(5)]
micro sys_fstat(fd: i32, buf: ◆u8): i64

[syscall(83)]
micro sys_mkdir(path: ◇u8, mode: u32): i64

[syscall(84)]
micro sys_rmdir(path: ◇u8): i64

[syscall(87)]
micro sys_unlink(path: ◇u8): i64

[syscall(82)]
micro sys_rename(old: ◇u8, new_: ◇u8): i64

[syscall(90)]
micro sys_chmod(path: ◇u8, mode: u32): i64

[syscall(92)]
micro sys_chown(path: ◇u8, uid: u32, gid: u32): i64

#endregion

#region 内存

[syscall(9)]
micro sys_mmap(addr: ◇u8, length: usize, prot: u32, flags: u32, fd: i32, offset: i64): i64

[syscall(11)]
micro sys_munmap(addr: ◆u8, length: usize): i64

[syscall(10)]
micro sys_mprotect(addr: ◆u8, length: usize, prot: u32): i64

#endregion

#region 进程

[syscall(39)]
micro sys_getpid(): i64

[syscall(110)]
micro sys_getppid(): i64

[syscall(102)]
micro sys_getuid(): i64

[syscall(104)]
micro sys_getgid(): i64

[syscall(57)]
micro sys_fork(): i64

[syscall(59)]
micro sys_execve(path: ◇u8, argv: ◇(◇u8), envp: ◇(◇u8)): i64

[syscall(61)]
micro sys_wait4(pid: i32, status: ◆i32, options: u32, rusage: ◆u8): i64

[syscall(60)]
micro sys_exit(code: i32): void

#endregion

#region 信号

[syscall(62)]
micro sys_kill(pid: i32, sig: u32): i64

#endregion

#region 时间

[syscall(228)]
micro sys_clock_gettime(clock_id: i32, tp: ◆u8): i64

[syscall(35)]
micro sys_nanosleep(req: ◇u8, rem: ◆u8): i64

[syscall(96)]
micro sys_gettimeofday(tv: ◆u8, tz: ◆u8): i64

#endregion

#region 网络

[syscall(41)]
micro sys_socket(domain: u32, type_: u32, protocol: u32): i64

[syscall(49)]
micro sys_bind(fd: i32, addr: ◇u8, length: u32): i64

[syscall(50)]
micro sys_listen(fd: i32, backlog: u32): i64

[syscall(43)]
micro sys_accept(fd: i32, addr: ◆u8, length: ◆u32): i64

[syscall(42)]
micro sys_connect(fd: i32, addr: ◇u8, length: u32): i64

[syscall(44)]
micro sys_sendto(fd: i32, buf: ◇u8, length: usize, flags: u32, addr: ◇u8, address_length: u32): i64

[syscall(45)]
micro sys_recvfrom(fd: i32, buf: ◆u8, length: usize, flags: u32, addr: ◆u8, address_length: ◆u32): i64

#endregion
