# target x86_64-pc-windows-msvc
# library windows_buffer.lib
.intel_syntax noprefix
.text

# prototype ptr ptr uint64_t
.globl offset_const_u16
offset_const_u16:
    mov rax, rcx
    add rax, rdx
    ret

# prototype ptr ptr uint64_t
.globl offset_mut_u8
offset_mut_u8:
    mov rax, rcx
    add rax, rdx
    ret

# prototype ptr ptr uint64_t
.globl offset_const_u8
offset_const_u8:
    mov rax, rcx
    add rax, rdx
    ret
