namespace std.data.text.assembly;

using std.data.text.assembly;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail};

# A standalone Intel-syntax assembly unit. The ABI annotations are comments
# for ordinary assemblers. Instruction and ABI validation belong to the target.
structure AssemblyDefinition {
    symbol: utf8
    prototype: [utf8]
    relocation: [utf8]
    lines: [utf8]
}

structure AssemblyUnit {
    target: utf8
    library: utf8
    definitions: [AssemblyDefinition]
}

micro read_assembly_unit(text: utf8) -> Result<AssemblyUnit, utf8> {
    let mut lines: ArrayList<utf8> = ArrayList::new(0)
    let raw: [utf8] = text.split("\n")
    let mut i: usize = 0
    while i < raw.length() {
        let line: utf8 = raw⁅i⁆.trim()
        if line.length() > 0 { lines.push(line) }
        i = i + 1
    }
    if lines.length() < 4 || lines⁅2⁆ != ".intel_syntax noprefix" || lines⁅3⁆ != ".text" { return Fail("invalid assembly header") }
    let target: [utf8] = lines⁅0⁆.split_whitespace()
    let library: [utf8] = lines⁅1⁆.split_whitespace()
    if target.length() != 3 || target⁅0⁆ != "#" || target⁅1⁆ != "target"
        || library.length() != 3 || library⁅0⁆ != "#" || library⁅1⁆ != "library" { return Fail("missing assembly identity") }
    let mut definitions: ArrayList<AssemblyDefinition> = ArrayList::new(0)
    i = 4
    while i < lines.length() {
        if lines.length() - i < 4 { return Fail("incomplete assembly definition") }
        let signature: [utf8] = lines⁅i⁆.split_whitespace()
        if signature.length() < 3 || signature⁅0⁆ != "#" || signature⁅1⁆ != "prototype" { return Fail("invalid assembly prototype") }
        i = i + 1
        let mut relocation: [utf8] = []
        let annotation: [utf8] = lines⁅i⁆.split_whitespace()
        if annotation.length() >= 2 && annotation⁅0⁆ == "#" && annotation⁅1⁆ == "relocate" {
            if annotation.length() != 4 { return Fail("invalid assembly relocation") }
            relocation = [annotation⁅2⁆, annotation⁅3⁆]
            i = i + 1
        }
        if lines.length() - i < 3 { return Fail("incomplete assembly definition") }
        let label: [utf8] = lines⁅i⁆.split_whitespace()
        if label.length() != 2 || label⁅0⁆ != ".globl" || lines⁅i + 1⁆ != label⁅1⁆ ++ ":" { return Fail("invalid assembly definition") }
        let mut prototype: ArrayList<utf8> = ArrayList::new(0)
        let mut p: usize = 2
        while p < signature.length() {
            prototype.push(signature⁅p⁆)
            p = p + 1
        }
        i = i + 2
        let mut body: ArrayList<utf8> = ArrayList::new(0)
        while i < lines.length() && !lines⁅i⁆.starts_with("#") {
            body.push(lines⁅i⁆)
            i = i + 1
        }
        if body.length() == 0 { return Fail("missing assembly body") }
        definitions.push(AssemblyDefinition { symbol: label⁅1⁆, prototype: prototype.to_array(), relocation: relocation, lines: body.to_array() })
    }
    if definitions.length() == 0 { return Fail("empty assembly unit") }
    return Fine(AssemblyUnit { target: target⁅2⁆, library: library⁅2⁆, definitions: definitions.to_array() })
}
