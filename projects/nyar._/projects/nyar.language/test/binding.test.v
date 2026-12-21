namespace nyar.language.valkyrie.test;

using std.data.text.valkyrie;
using nyar.language.valkyrie;

# A 线正反例：同 namespace 跨文件显式导入、零参属性式方法调用与转换比较解析。

micro binding_unit(package_name: utf8, path: utf8, source: utf8) -> ValkyrieSourceUnit {
    return ValkyrieSourceUnit {
        package_name: package_name,
        path: path,
        source: source
    }
}

micro sample_callee() -> ValkyrieSourceUnit {
    return binding_unit(
        "sample",
        "sample/adjust.v",
        "namespace sample;\n" ++
        "micro adjust(value: i64) -> i64 \{ return value + 1 \}\n")
}

[test]
micro `same namespace cross file requires explicit import`() {
    let imported: ValkyrieCompileResult = valkyrie_run_frontend([
        sample_callee(),
        binding_unit(
            "sample",
            "sample/caller.v",
            "namespace sample;\n" ++
            "using sample::\{adjust\};\n" ++
            "micro run() -> i64 \{ return adjust(41) \}\n")
    ])
    if !imported.success {
        panic("explicit import must resolve cross file symbol: " ++ imported.error.code)
    }
    let missing: ValkyrieCompileResult = valkyrie_run_frontend([
        sample_callee(),
        binding_unit(
            "sample",
            "sample/caller.v",
            "namespace sample;\n" ++
            "micro run() -> i64 \{ return adjust(41) \}\n")
    ])
    if missing.success {
        panic("missing import must not resolve cross file symbol")
    }
    let wrong: ValkyrieCompileResult = valkyrie_run_frontend([
        binding_unit(
            "sample",
            "sample/other.v",
            "namespace sample;\n" ++
            "micro other(value: i64) -> i64 \{ return value \}\n"),
        sample_callee(),
        binding_unit(
            "sample",
            "sample/caller.v",
            "namespace sample;\n" ++
            "using sample::\{other\};\n" ++
            "micro run() -> i64 \{ return adjust(41) \}\n")
    ])
    if wrong.success {
        panic("unrelated import must not expose another file symbol")
    }
}

[test]
micro `zero arg property style merges with call style`() {
    let source: utf8 =
        "structure Box \{ value: i64 \}\n" ++
        "imply Box \{\n" ++
        "    micro size(self) -> i64 \{ return self.value \}\n" ++
        "\}\n" ++
        "micro run() -> i64 \{\n" ++
        "    let item: Box = Box \{ value: 40 \}\n" ++
        "    return item.size() + item.size\n" ++
        "\}\n"
    let result: ValkyrieCompileResult = valkyrie_run_frontend([
        binding_unit("binding_probe", "binding_probe.v", source)
    ])
    if !result.success {
        panic("property style zero arg method must compile like call style: " ++ result.error.code)
    }
}

[test]
micro `cast followed by comparison parses`() {
    let source: utf8 =
        "micro run(x: i64) -> bool \{\n" ++
        "    return x as usize < 3\n" ++
        "\}\n"
    let result: ValkyrieCompileResult = valkyrie_run_frontend([
        binding_unit("binding_probe", "binding_probe.v", source)
    ])
    if !result.success {
        panic("cast followed by comparison must compile: " ++ result.error.code)
    }
}
