namespace nyar.language.valkyrie.test;

using std.data.text.valkyrie;
using std.collection::{ArrayList};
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

# 特化工作量只由被特化函数实际触及的节点决定，不随同模块无关函数体放大。
[test]
micro `specialization workload ignores unrelated module size`() {
    let mut source: utf8 = "trait Mark { micro mark(self) -> i64 }\n"
        ++ "structure Item { value: i64 }\n"
        ++ "imply Item: Mark { micro mark(self) -> i64 { return self.value } }\n"
        ++ "micro identity<T>(x: T) -> T where T: Mark { return x }\n"
        ++ "[export]\nmicro probe(x: i64) -> i64 {\n"
        ++ "    let mut y: Item = Item { value: x }\n"
        ++ "    y = identity(y)\n"
        ++ "    y = identity(y)\n"
        ++ "    return y.value\n"
        ++ "}\n"
        ++ "micro padding(x: i64) -> i64 {\n"
        ++ "    let mut y: i64 = x\n"
    let mut padding: usize = 0
    while padding < 500 {
        source = source ++ "    y = y + 1\n"
        padding = padding + 1
    }
    source = source ++ "    return y\n}\n"
    let unit: ValkyrieSourceUnit = specialization_unit(source)
    let mut parsed: [ValkyrieModule] = []
    match parse_valkyrie(unit.path, unit.source) {
        case Fine(module):
            parsed = [module]
        case Fail(_):
            panic("specialization probe must parse")
    }
    let mut analyzer: ValkyrieAnalyzer = ValkyrieAnalyzer::new([unit], parsed)
    if !analyzer.analyze() {
        panic("specialization probe must analyze: " ++ analyzer.error().code)
    }
    if analyzer.specialization_count() != 1 {
        panic("same instance must reuse instead of creating duplicates")
    }
    if analyzer.specialization_reused() < 1 {
        panic("repeated call must record reuse")
    }
    if analyzer.specialization_touched_nodes() > 64 {
        panic("touched nodes must not scale with module size: " ++ "{analyzer.specialization_touched_nodes()}")
    }
    if analyzer.specialization_map_slots() > 256 {
        panic("map slots must not scale with module size: " ++ "{analyzer.specialization_map_slots()}")
    }
}

# 不同具体类型实参必须得到不同实例，即使符号名清洗后可能同名。
[test]
micro `distinct type arguments create distinct specializations`() {
    let source: utf8 = "trait Mark { micro mark(self) -> i64 }\n"
        ++ "structure Left { value: i64 }\n"
        ++ "structure Right { value: i64 }\n"
        ++ "imply Left: Mark { micro mark(self) -> i64 { return self.value } }\n"
        ++ "imply Right: Mark { micro mark(self) -> i64 { return self.value } }\n"
        ++ "micro identity<T>(x: T) -> T where T: Mark { return x }\n"
        ++ "[export]\nmicro probe(x: i64) -> i64 {\n"
        ++ "    let mut a: Left = Left { value: x }\n"
        ++ "    let mut b: Right = Right { value: x }\n"
        ++ "    a = identity(a)\n"
        ++ "    b = identity(b)\n"
        ++ "    return a.value + b.value\n"
        ++ "}\n"
    let unit: ValkyrieSourceUnit = specialization_unit(source)
    let mut parsed: [ValkyrieModule] = []
    match parse_valkyrie(unit.path, unit.source) {
        case Fine(module):
            parsed = [module]
        case Fail(_):
            panic("distinct argument probe must parse")
    }
    let mut analyzer: ValkyrieAnalyzer = ValkyrieAnalyzer::new([unit], parsed)
    if !analyzer.analyze() {
        panic("distinct argument probe must analyze: " ++ analyzer.error().code)
    }
    if analyzer.specialization_count() != 2 {
        panic("distinct type arguments must produce two instances")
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
