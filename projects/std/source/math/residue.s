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

# prototype uint64_t uint64_t uint64_t
.globl residue_difference
residue_difference:
    mov rax, rcx
    sub rax, rdx
    ret

# prototype uint64_t uint64_t uint64_t
.globl residue_product
residue_product:
    mov rax, rcx
    imul rax, rdx
    ret

# prototype uint64_t uint64_t uint64_t
.globl residue_intersection
residue_intersection:
    mov rax, rcx
    and rax, rdx
    ret

# prototype uint64_t uint64_t uint64_t
.globl residue_union
residue_union:
    mov rax, rcx
    or rax, rdx
    ret

# prototype uint64_t uint64_t uint64_t
.globl residue_symmetric_difference
residue_symmetric_difference:
    mov rax, rcx
    xor rax, rdx
    ret

# prototype int64_t int64_t int64_t
.globl signed_quotient_32
signed_quotient_32:
    mov rax, rdx
    cdq
    idiv ecx
    movsxd rax, eax
    ret

# prototype int64_t int64_t int64_t
.globl signed_remainder_32
signed_remainder_32:
    mov rax, rdx
    cdq
    idiv ecx
    movsxd rax, edx
    ret

# prototype int64_t int64_t int64_t
.globl signed_quotient
signed_quotient:
    mov rax, rdx
    cqo
    idiv rcx
    ret

# prototype int64_t int64_t int64_t
.globl signed_remainder
signed_remainder:
    mov rax, rdx
    cqo
    idiv rcx
    mov rax, rdx
    ret

# prototype uint64_t uint64_t uint64_t
.globl unsigned_quotient
unsigned_quotient:
    mov rax, rdx
    xor rdx, rdx
    div rcx
    ret

# prototype uint64_t uint64_t uint64_t
.globl unsigned_remainder
unsigned_remainder:
    mov rax, rdx
    xor rdx, rdx
    div rcx
    mov rax, rdx
    ret

# prototype uint64_t uint64_t uint64_t
.globl shift_left
shift_left:
    mov rax, rdx
    shl rax, cl
    ret

# prototype uint64_t uint64_t uint64_t
.globl shift_logical
shift_logical:
    mov rax, rdx
    shr rax, cl
    ret

# prototype int64_t int64_t int64_t
.globl shift_arithmetic
shift_arithmetic:
    mov rax, rdx
    sar rax, cl
    ret
