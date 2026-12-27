# `std.adaptor.windows`

Valkyrie Windows 平台 SDK — 提供 Windows 原生 API 绑定。

## 📋 目标三元组

| 目标三元组                | 架构    | 供应商 | OS      | ABI  | 说明                                        |
|:--------------------------|:--------|:-------|:--------|:-----|:--------------------------------------------|
| `x86_64-pc-windows-msvc`  | x86_64  | pc     | windows | msvc | 64 位 Windows（主流桌面/游戏）              |
| `aarch64-pc-windows-msvc` | aarch64 | pc     | windows | msvc | ARM64 Windows（Surface Pro X、Copilot+ PC） |
| `i686-pc-windows-msvc`    | x86     | pc     | windows | msvc | 32 位 Windows（旧硬件/兼容）                |

> **三元组格式**：`<arch>-<implementation>-<specification>-<abi>`（遵循 LLVM/Rust 标准）
> - **vendor**: `pc`（通用 PC 平台）
> - **os**: `windows`
> - **abi**: `msvc`（Microsoft Visual C++ ABI，涵盖所有 Windows 调用约定）

### 映射到 Nyar CompilationTarget

| 三元组                    | Arch    | ABI            | API     | OS      | Environment |
|:--------------------------|:--------|:---------------|:--------|:--------|:------------|
| `x86_64-pc-windows-msvc`  | X86_64  | MicrosoftX64   | Windows | Windows | Native      |
| `aarch64-pc-windows-msvc` | AArch64 | MicrosoftArm64 | Windows | Windows | Native      |
| `i686-pc-windows-msvc`    | X86     | MicrosoftX86   | Windows | Windows | Native      |

> **Windows ABI 说明**：
> - x86_64: Microsoft x64 调用约定（与 SystemV AMD64 不同）
> - aarch64: Microsoft ARM64 调用约定（基于 AAPCS64 但有重大修改）
> - x86: MSVC 32 位调用约定（包含 cdecl、stdcall、thiscall）

## 📦 包内容

```
std.adaptor.windows/
├── legion.von          # 包清单
└── source/
    └── win32.v         # Win32 API 绑定
```

## 🔧 绑定概览

| 文件      | 绑定类型                      | 覆盖 API                                                               |
|:----------|:------------------------------|:-----------------------------------------------------------------------|
| `win32.v` | `[c]` | 窗口、控制台、内存、进程与线程、COM 初始化及实例创建 |

### Win32 API

通过 `[c]` 属性绑定 Windows 系统 DLL 导出函数（C 调用约定）：

```v
[c("user32", "MessageBoxW")]
micro win_message_box(owner: ◆Win32Handle, text: ◇u16, title: ◇u16, flags: u32): i32

[c("kernel32", "GetStdHandle")]
micro win_get_std_handle(nstd: u32): ◆Win32Handle

[c("kernel32", "WriteConsoleW")]
micro win_write_console(handle: ◆Win32Handle, buf: ◇u16, length: u32, written: ◆u32, reserved: ◇u8): i32
```

`CoInitializeEx`、`CoUninitialize` 和 `CoCreateInstance` 是 `ole32` 的 DLL 导出。此包不提供 COM 虚表调用或 NT 直接系统调用。

## 🎯 使用场景

- 🎮 Windows 桌面游戏（Steam/微软商店）
- 🖥️ Win32 原生窗口管理
- 📟 控制台工具开发

## ⚙️ 编译命令

```bash
# 编译为 OVM（默认）
vcc build --target ovm

# 编译为 CLR（.NET 运行时）
vcc build --target clr

# 指定 Windows 目标
vcc build --arch x86_64 --os windows
```

## 📌 状态

🚧 占坑阶段，待实现完整 Win32 API 覆盖（GDI、DirectX、文件系统、注册表、COM 等）。
