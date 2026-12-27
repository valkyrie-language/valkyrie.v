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

# prototype _Bool int64_t int64_t
.globl residue_precedes_signed
residue_precedes_signed:
    cmp rcx, rdx
    setl al
    ret

# prototype _Bool uint64_t uint64_t
.globl residue_precedes_unsigned
residue_precedes_unsigned:
    cmp rcx, rdx
    setb al
    ret
