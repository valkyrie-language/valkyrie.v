namespace nyar.language.valkyrie.test;

using std.data.text.valkyrie;
using nyar.language.valkyrie;

# B 线正反例：泛型约束 Hash 解析、SwissSet<utf8> 元素哈希与自定义 Hash 实现。

micro specialization_unit(source: utf8) -> ValkyrieSourceUnit {
    return ValkyrieSourceUnit {
        package_name: "spec_probe",
        path: "spec_probe.v",
        source: source
    }
}

[test]
micro `swiss set utf8 element hash resolves generic constraint`() {
    let result: ValkyrieCompileResult = valkyrie_run_frontend([
        specialization_unit(
            "using std.collection::{SwissSet, Hash};\n" ++
            "micro probe() -> bool \{\n" ++
            "    let mut set: SwissSet<utf8> = SwissSet::new(4 as usize)\n" ++
            "    return set.insert(\"abc\")\n" ++
            "\}\n")
    ])
    if !result.success {
        panic("SwissSet<utf8>.insert must resolve Hash constraint: " ++ result.error.code)
    }
}

[test]
micro `swiss set rejects element without hash implementation`() {
    let result: ValkyrieCompileResult = valkyrie_run_frontend([
        specialization_unit(
            "using std.collection::{SwissSet, Hash};\n" ++
            "structure Plain \{ value: i64 \}\n" ++
            "micro probe() -> bool \{\n" ++
            "    let mut set: SwissSet<Plain> = SwissSet::new(4 as usize)\n" ++
            "    return set.insert(Plain \{ value: 1 \})\n" ++
            "\}\n")
    ])
    if result.success {
        panic("SwissSet element without Hash implementation must be rejected")
    }
}

[test]
micro `utf8 hash and user hash implementation both resolve`() {
    let result: ValkyrieCompileResult = valkyrie_run_frontend([
        specialization_unit(
            "using std.collection::{Hash};\n" ++
            "structure Plain \{ value: i64 \}\n" ++
            "imply Plain: Hash \{\n" ++
            "    micro hash(self) -> usize \{ return self.value as usize \}\n" ++
            "\}\n" ++
            "micro probe() -> usize \{\n" ++
            "    let text: utf8 = \"abc\"\n" ++
            "    let plain: Plain = Plain \{ value: 7 \}\n" ++
            "    return text.hash() + plain.hash()\n" ++
            "\}\n")
    ])
    if !result.success {
        panic("utf8.hash and user Hash impl must resolve: " ++ result.error.code)
    }
}
