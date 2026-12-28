# target x86_64-pc-windows-msvc
# library windows_callback.lib
.intel_syntax noprefix
.text

# prototype ptr node_env
.globl callback_environment
callback_environment:
    mov rax, rcx
    ret

# prototype ptr ptr uint64_t
.globl offset_bytes
offset_bytes:
    mov rax, rcx
    add rax, rdx
    ret
