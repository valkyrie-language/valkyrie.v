namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie;
using std.data.text.valkyrie;

[test]
micro `specialization uses declared element identity and preserves pointer permissions`() -> unit {
    let source: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "application",
        path: "application/main.v",
        source: r'''namespace application;
using payload::{Record};
micro remember<T>(value: i64) -> i64 { return value }
micro observe(value: i64) -> i64 {
    return remember<[Record]>(value) + remember<[payload::Record]>(2)
        + remember<[payload::other::Record]>(3) + remember<◇Record>(4) + remember<◆payload::Record>(5)
}
'''
    }
    let first: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "payload",
        path: "payload/record.v",
        source: "namespace payload; class Record { value: i64 }"
    }
    let second: ValkyrieSourceUnit = ValkyrieSourceUnit {
        package_name: "payload",
        path: "payload/other.v",
        source: "namespace payload.other; class Record { value: i64 }"
    }
    let result: ValkyrieCompileResult = valkyrie_run_frontend([first, second, source])
    if !result.success {
        panic("structural arguments must bind: " ++ result.error.code)
    }
    if result.specialization_instances != 4 || result.specialization_reused != 1 {
        panic("only the two spellings of the same array type should share an instance")
    }
}
