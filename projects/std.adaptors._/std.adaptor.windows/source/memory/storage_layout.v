[when(system = "windows")]
namespace std.adaptor.windows.memory;

[when(architecture = "x86_64")]
[host_provider(std::memory::storage_size)]
[c("windows_storage_layout.lib", "storage_size")]
private micro storage_size<T>() -> usize

[when(architecture = "x86_64")]
[host_provider(std::memory::storage_alignment)]
[c("windows_storage_layout.lib", "storage_alignment")]
private micro storage_alignment<T>() -> usize
