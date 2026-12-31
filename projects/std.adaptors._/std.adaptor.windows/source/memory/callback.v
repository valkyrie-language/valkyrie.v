[when(system = "windows")]
namespace std.adaptor.windows.memory;

using std.adaptor.windows.memory;
using std.adaptor.windows.{win_local_alloc, win_release_local};

[opaque]
private structure CallbackEnvironment {}

[opaque]
private structure CallbackValue {}

[c("windows_callback.lib", "callback_environment")]
private micro callback_environment() -> ◇CallbackEnvironment

[when(architecture = "x86_64")]
[gate(native_heap = "unselected")]
[host_provider(std::operator::reference_equal)]
[c("windows_callback.lib", "same_live_reference")]
private micro same_live_reference<T>(left: T, right: T) -> bool

[when(architecture = "x86_64")]
[gate(native_heap = "tracing")]
[host_provider(std::operator::reference_equal)]
[runtime("object/v0", "same_object")]
private micro same_traced_reference<T>(left: T, right: T) -> bool

[c("node.exe", "napi_create_arraybuffer")]
private micro create_buffer(env: ◇CallbackEnvironment, bytes: usize, data: ◆◆u8, result: ◆◆CallbackValue) -> i32

[when(architecture = "x86_64")]
[host_provider(std::memory::offset_bytes)]
[c("windows_callback.lib", "offset_bytes")]
private micro offset_bytes(base: ◆u8, offset: usize) -> ◆u8

# Node roots the unexposed, zero-filled buffer in the current handle scope.
# The two output pointers are temporary native slots, not the owner.
[when(architecture = "x86_64")]
[gate(host_abi = "node-api")]
[host_provider(std::memory::borrow_storage)]
private micro borrow_storage(bytes: usize, alignment: usize, zeroed: bool) -> ◆u8 {
    if bytes == 0 { return 0_usize as ◆u8 }
    if alignment == 0 || alignment > 8 { return 0_usize as ◆u8 }
    if (alignment & (alignment - 1)) != 0 { return 0_usize as ◆u8 }
    let outputs: ◆u8 = win_local_alloc(64_u32, 16_usize)
    if (outputs as usize) == 0 { return 0_usize as ◆u8 }
    let data: ◆◆u8 = outputs as ◆◆u8
    let handle: ◆◆CallbackValue = offset_bytes(outputs, 8) as ◆◆CallbackValue
    let status: i32 = create_buffer(callback_environment(), bytes, data, handle)
    if status != 0_i32 {
        win_release_local(outputs)
        return 0_usize as ◆u8
    }
    let base: ◆u8 = data.◇
    win_release_local(outputs)
    if ((base as usize) & (alignment - 1)) != 0 { return 0_usize as ◆u8 }
    return base
}
