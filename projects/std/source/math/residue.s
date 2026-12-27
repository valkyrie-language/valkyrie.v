# target x86_64-pc-windows-msvc
# library residue.lib
.intel_syntax noprefix
.text

# prototype uint64_t uint64_t uint64_t
.globl residue_sum
residue_sum:
    mov rax, rcx
    add rax, rdx
    ret

# prototype _Bool uint64_t uint64_t
.globl residue_equal
residue_equal:
    cmp rcx, rdx
    sete al
    ret
