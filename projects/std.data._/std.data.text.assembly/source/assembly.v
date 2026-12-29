namespace std.data.text.assembly;

using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail};

# A single assembly definition: the exported symbol and its instruction body
# lines. Prototype and relocation facts are attached by the consuming toolchain
# delivery layer, not derived here.
structure AssemblyDefinition {
    symbol: utf8
    lines: [utf8]
}

# An assembly unit holding the parsed definitions. Product header identity
# (`target`, `library`) belongs to the toolchain delivery model.
structure AssemblyUnit {
    definitions: [AssemblyDefinition]
}

# `.globl <symbol>` declaration line.
micro assembly_symbol_from_globl(line: utf8) -> Result<utf8, utf8> {
    let parts: [utf8] = line.split_whitespace()
    if parts.length() != 2 || parts⁅0⁆ != ".globl" {
        return Fail("invalid assembly definition")
    }
    return Fine(parts⁅1⁆)
}

micro assembly_is_globl(line: utf8) -> bool {
    let parts: [utf8] = line.split_whitespace()
    return parts.length() == 2 && parts⁅0⁆ == ".globl"
}

# Label definition line: `<symbol>:`.
micro assembly_label_matches(line: utf8, symbol: utf8) -> bool {
    return line == symbol ++ ":"
}

# Instruction body runs until the next directive, declaration or delivery
# annotation. Delivery annotation lines (`# ...`) are recognized only as
# boundaries here; their meaning is owned by the consuming toolchain.
micro assembly_collect_body(lines: [utf8], start: usize) -> [utf8] {
    let mut body: ArrayList<utf8> = ArrayList::new(0)
    let mut i: usize = start
    while i < lines.length() {
        let line: utf8 = lines⁅i⁆
        if line.starts_with("#") || line == ".text" || line == ".intel_syntax noprefix" {
            break
        }
        if assembly_is_globl(line) {
            break
        }
        body.push(line)
        i = i + 1
    }
    return body.to_array()
}

# Parse an Intel-syntax assembly text into grammar definitions. The `.intel_syntax`
# and `.text` directives are assembly grammar facts; `# target`, `# library`,
# `# prototype`, `# relocate` delivery headers are skipped here and bound by the
# toolchain delivery layer.
micro parse_assembly_unit(text: utf8) -> Result<AssemblyUnit, utf8> {
    let raw: [utf8] = text.split("\n")
    let mut lines: ArrayList<utf8> = ArrayList::new(0)
    let mut i: usize = 0
    while i < raw.length() {
        let trimmed: utf8 = raw⁅i⁆.trim()
        if trimmed.length() > 0 {
            lines.push(trimmed)
        }
        i = i + 1
    }

    let mut definitions: ArrayList<AssemblyDefinition> = ArrayList::new(0)
    i = 0
    while i < lines.length() {
        let line: utf8 = lines⁅i⁆
        if line == ".intel_syntax noprefix" || line == ".text" || line.starts_with("#") {
            i = i + 1
            continue
        }
        match assembly_symbol_from_globl(line) {
            case Fine(symbol):
                if i + 1 >= lines.length() {
                    return Fail("incomplete assembly definition")
                }
                if !assembly_label_matches(lines⁅i + 1⁆, symbol) {
                    return Fail("invalid assembly definition")
                }
                let body: [utf8] = assembly_collect_body(lines.to_array(), i + 2)
                if body.length() == 0 {
                    return Fail("missing assembly body")
                }
                definitions.push(AssemblyDefinition { symbol: symbol, lines: body })
                i = i + 2 + body.length()
            case Fail(error):
                return Fail(error)
        }
    }
    if definitions.length() == 0 {
        return Fail("empty assembly unit")
    }
    return Fine(AssemblyUnit { definitions: definitions.to_array() })
}
