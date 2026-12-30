namespace valkyrie.toolchain;

using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail};
using std.data.text.assembly.{assembly_symbol_from_globl, assembly_label_matches, assembly_collect_body};

# Toolchain delivery view of an assembly definition. The prototype and
# relocation facts are parsed from the product delivery annotations (`#
# prototype`, `# relocate`) owned by this toolchain; the symbol and body come
# from the assembly grammar package.
structure DeliveryDefinition {
    symbol: utf8
    prototype: [utf8]
    relocation: [utf8]
    lines: [utf8]
}

# Delivery unit bound to its target and static library.
structure DeliveryUnit {
    target: utf8
    library: utf8
    definitions: [DeliveryDefinition]
}

private micro delivery_parts(line: utf8) -> [utf8] {
    return line.split_whitespace()
}

# Parse the toolchain delivery headers (`# target`, `# library`, `# prototype`,
# `# relocate`) and bind them to the assembly grammar definitions. This layer
# owns the product annotation syntax; the grammar package owns directives,
# labels and instruction bodies.
micro read_delivery_unit(text: utf8) -> Result<DeliveryUnit, utf8> {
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
    if lines.length() < 4 {
        return Fail("invalid assembly header")
    }

    let target_parts: [utf8] = delivery_parts(lines⁅0⁆)
    let library_parts: [utf8] = delivery_parts(lines⁅1⁆)
    if target_parts.length() != 3 || target_parts⁅0⁆ != "#" || target_parts⁅1⁆ != "target" {
        return Fail("missing assembly identity")
    }
    if library_parts.length() != 3 || library_parts⁅0⁆ != "#" || library_parts⁅1⁆ != "library" {
        return Fail("missing assembly identity")
    }
    let target: utf8 = target_parts⁅2⁆
    let library: utf8 = library_parts⁅2⁆

    let mut definitions: ArrayList<DeliveryDefinition> = ArrayList::new(0)
    i = 2
    while i < lines.length() && lines⁅i⁆.starts_with(".") {
        i = i + 1
    }
    while i < lines.length() {
        let header: [utf8] = delivery_parts(lines⁅i⁆)
        if header.length() < 3 || header⁅0⁆ != "#" || header⁅1⁆ != "prototype" {
            return Fail("invalid assembly prototype")
        }
        let mut prototype: ArrayList<utf8> = ArrayList::new(0)
        let mut p: usize = 2
        while p < header.length() {
            prototype.push(header⁅p⁆)
            p = p + 1
        }
        i = i + 1

        let mut relocation: [utf8] = []
        let annotation: [utf8] = delivery_parts(lines⁅i⁆)
        if annotation.length() >= 2 && annotation⁅0⁆ == "#" && annotation⁅1⁆ == "relocate" {
            if annotation.length() != 4 {
                return Fail("invalid assembly relocation")
            }
            relocation = [annotation⁅2⁆, annotation⁅3⁆]
            i = i + 1
        }
        if i + 1 >= lines.length() {
            return Fail("incomplete assembly definition")
        }
        match assembly_symbol_from_globl(lines⁅i⁆) {
            case Fine(symbol):
                if !assembly_label_matches(lines⁅i + 1⁆, symbol) {
                    return Fail("invalid assembly definition")
                }
                let body: [utf8] = assembly_collect_body(lines.to_array(), i + 2)
                if body.length() == 0 {
                    return Fail("missing assembly body")
                }
                definitions.push(DeliveryDefinition {
                    symbol: symbol,
                    prototype: prototype.to_array(),
                    relocation: relocation,
                    lines: body
                })
                i = i + 2 + body.length()
            case Fail(error):
                return Fail(error)
        }
    }
    if definitions.length() == 0 {
        return Fail("empty assembly unit")
    }
    return Fine(DeliveryUnit { target: target, library: library, definitions: definitions.to_array() })
}
