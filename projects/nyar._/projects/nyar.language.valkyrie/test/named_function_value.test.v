namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie;
using std.data.text.valkyrie;

micro callable_unit(package_name: utf8, path: utf8, source: utf8) -> ValkyrieSourceUnit {
    return ValkyrieSourceUnit { package_name: package_name, path: path, source: source }
}

[test]
micro `named function values resolve through the declaration scope`() {
    let foundation: ValkyrieSourceUnit = callable_unit("std", "source/primitive.v", r"namespace std.primitive; [primitive(integer.signed(64))] structure i64 {}")
    let library: ValkyrieSourceUnit = callable_unit("math", "math/adjust.v", r"""namespace math;
micro adjust(value: i64) -> i64 { return value }
""")
    let imported: ValkyrieCompileResult = valkyrie_run_frontend([
        library, foundation,
        callable_unit("application", "application/main.v", r"""namespace application;
using math.{adjust};
micro apply(callback: micro(i64) -> i64, value: i64) -> i64 { return callback(value) }
micro local(value: i64) -> i64 { return value }
micro run(value: i64) -> i64 {
    let callback: micro(i64) -> i64 = adjust;
    return apply(local, apply(callback, value))
}
""")
    ])
    if !imported.success {
        panic("named functions must bind as callable values: " ++ imported.error.code)
    }
    let hidden: ValkyrieCompileResult = valkyrie_run_frontend([
        library, foundation,
        callable_unit("application", "application/main.v", r"""namespace application;
micro apply(callback: micro(i64) -> i64, value: i64) -> i64 { return callback(value) }
micro run(value: i64) -> i64 { return apply(adjust, value) }
""")
    ])
    if hidden.success || hidden.error.code != "valkyrie.typecheck.undefined" {
        panic("a named callable must preserve import visibility")
    }
}
