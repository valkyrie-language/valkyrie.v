# target x86_64-pc-windows-msvc
# library windows_callback.lib
.intel_syntax noprefix
.text

# prototype ptr node_env
.globl callback_environment
callback_environment:
    mov rax, rcx
    ret

# prototype _Bool borrowed_ref borrowed_ref
.globl same_live_reference
same_live_reference:
    cmp rcx, rdx
    sete al
    ret

# prototype ptr ptr uint64_t
.globl offset_bytes
offset_bytes:
    mov rax, rcx
    add rax, rdx
    ret
