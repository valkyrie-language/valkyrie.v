namespace std.data.text.assembly;

# Intel-syntax assembly format package.
#
# Owns the assembly language grammar only: `.intel_syntax`/`.text` directives,
# `.globl` declarations, `<symbol>:` labels and instruction body lines. The
# toolchain delivery annotations (`# target`, `# library`, `# prototype`,
# `# relocate`) are product facts owned by the consuming toolchain, not this
# package; see `valkyrie.toolchain` delivery layer.
