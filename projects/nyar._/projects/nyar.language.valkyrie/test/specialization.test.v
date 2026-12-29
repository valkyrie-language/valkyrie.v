namespace nyar.language.valkyrie.test;

using std.data.text.valkyrie;
using std.text::{Utf8Builder};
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
        specialization_unit(r'''using std.collection::{SwissSet, Hash};
micro probe() -> bool {
    let mut set: SwissSet<utf8> = SwissSet::new(4 as usize)
    return set.insert("abc")
}
''')
    ])
    if !result.success {
        panic("SwissSet<utf8>.insert must resolve Hash constraint: " ++ result.error.code)
    }
}

[test]
micro `swiss set rejects element without hash implementation`() {
    let result: ValkyrieCompileResult = valkyrie_run_frontend([
        specialization_unit(r'''using std.collection::{SwissSet, Hash};
structure Plain { value: i64 }
micro probe() -> bool {
    let mut set: SwissSet<Plain> = SwissSet::new(4 as usize)
    return set.insert(Plain { value: 1 })
}
''')
    ])
    if result.success {
        panic("SwissSet element without Hash implementation must be rejected")
    }
}

# 特化工作量只由被特化函数实际触及的节点决定，不随同模块无关函数体放大。
[test]
micro `specialization workload ignores unrelated module size`() {
    let mut builder: Utf8Builder = Utf8Builder::new(4096)
    builder.append(r'''trait Mark { micro mark(self) -> i64 }
structure Item { value: i64 }
imply Item: Mark { micro mark(self) -> i64 { return self.value } }
micro identity<T>(x: T) -> T where T: Mark { return x }
[export]
micro probe(x: i64) -> i64 {
    let mut y: Item = Item { value: x }
    y = identity(y)
    y = identity(y)
    return y.value
}
micro padding(x: i64) -> i64 {
    let mut y: i64 = x
''')
    let mut padding: usize = 0
    while padding < 500 {
        builder.append("    y = y + 1\n")
        padding = padding + 1
    }
    builder.append("    return y\n}\n")
    let source: utf8 = builder.build()
    let unit: ValkyrieSourceUnit = specialization_unit(source)
    let mut parsed: [ValkyrieModule] = []
    match test_parse_valkyrie(unit.path, unit.source) {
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
    let source: utf8 = r'''trait Mark { micro mark(self) -> i64 }
structure Left { value: i64 }
structure Right { value: i64 }
imply Left: Mark { micro mark(self) -> i64 { return self.value } }
imply Right: Mark { micro mark(self) -> i64 { return self.value } }
micro identity<T>(x: T) -> T where T: Mark { return x }
[export]
micro probe(x: i64) -> i64 {
    let mut a: Left = Left { value: x }
    let mut b: Right = Right { value: x }
    a = identity(a)
    b = identity(b)
    return a.value + b.value
}
'''
    let unit: ValkyrieSourceUnit = specialization_unit(source)
    let mut parsed: [ValkyrieModule] = []
    match test_parse_valkyrie(unit.path, unit.source) {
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
        specialization_unit(r'''using std.collection::{Hash};
structure Plain { value: i64 }
imply Plain: Hash {
    micro hash(self) -> usize { return self.value as usize }
}
micro probe() -> usize {
    let text: utf8 = "abc"
    let plain: Plain = Plain { value: 7 }
    return text.hash() + plain.hash()
}
''')
    ])
    if !result.success {
        panic("utf8.hash and user Hash impl must resolve: " ++ result.error.code)
    }
}

[test]
micro `explicit generic arguments must resolve before inference`() -> unit {
    let valid: ValkyrieCompileResult = valkyrie_run_frontend([
        specialization_unit(r'''structure Record<T> { value: T }
micro identity<T>(value: T) -> T { return value }
micro check(value: i64) -> i64 {
    let item: Record<i64> = Record { value: value }
    let result: Record<i64> = identity<Record<i64>>(item)
    return result.value
}
''')
    ])
    if !valid.success {
        panic("declared explicit argument must bind: " ++ valid.error.code)
    }
    let invalid: ValkyrieCompileResult = valkyrie_run_frontend([
        specialization_unit(r'''structure Record<T> { value: T }
micro identity<T>(value: T) -> T { return value }
micro check(value: i64) -> i64 {
    let item: Record<i64> = Record { value: value }
    let result: Record<i64> = identity<Missing<i64>>(item)
    return result.value
}
''')
    ])
    if invalid.success || invalid.error.code != "valkyrie.typecheck.unknown_type" {
        panic("inference must not replace an unresolved explicit argument")
    }
}
