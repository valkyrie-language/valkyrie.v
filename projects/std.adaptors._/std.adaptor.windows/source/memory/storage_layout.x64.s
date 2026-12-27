# target x86_64-pc-windows-msvc
# library windows_storage_layout.lib
.intel_syntax noprefix
.text

# prototype uint64_t
# relocate layout_size 0
.globl storage_size
storage_size:
    mov rax, 0
    ret

# prototype uint64_t
# relocate layout_alignment 0
.globl storage_alignment
storage_alignment:
    mov rax, 0
    ret
