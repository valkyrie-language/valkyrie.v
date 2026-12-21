namespace nyar.language.valkyrie.test;

using std.data.text.valkyrie;
using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;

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
micro `cross file type requires explicit import`() {
    let declared: ValkyrieSourceUnit = binding_unit(
        "sample",
        "sample/widget.v",
        "namespace sample;\nstructure Widget \{ value: i64 \}\n")
    let missing: ValkyrieCompileResult = valkyrie_run_frontend([
        declared,
        binding_unit(
            "sample",
            "sample/caller.v",
            "namespace sample;\nmicro run() -> i64 \{\n" ++
            "    let item: Widget = Widget \{ value: 1 \}\n" ++
            "    return item.value\n\}\n")
    ])
    if missing.success {
        panic("cross file type without import must be rejected")
    }
    let imported: ValkyrieCompileResult = valkyrie_run_frontend([
        declared,
        binding_unit(
            "sample",
            "sample/caller.v",
            "namespace sample;\nusing sample::\{Widget\};\nmicro run() -> i64 \{\n" ++
            "    let item: Widget = Widget \{ value: 1 \}\n" ++
            "    return item.value\n\}\n")
    ])
    if !imported.success {
        panic("explicit type import must resolve cross file type: " ++ imported.error.code)
    }
}

[test]
micro `diagnostic keeps original file and line`() {
    let result: ValkyrieCompileResult = valkyrie_run_frontend([
        binding_unit(
            "sample",
            "sample/good.v",
            "namespace sample;\nmicro ok() -> i64 \{ return 1 \}\n"),
        binding_unit(
            "sample",
            "sample/bad.v",
            "namespace sample;\nmicro broken() -> i64 \{\n    return missing_value\n\}\n")
    ])
    if result.success {
        panic("undefined name must fail")
    }
    if result.error.path != "sample/bad.v" || result.error.line != 3 {
        panic("diagnostic must keep original file and line")
    }
}

[test]
micro `zero arg property and call lower to the same method form`() {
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
        panic("zero arg property form must lower: " ++ result.error.code)
    }
    if result.mir_modules.length() != 1 {
        panic("expected one MIR module")
    }
    let module: MirModule = result.mir_modules⁅0⁆
    let mut size_field_reads: usize = 0
    let mut size_calls: usize = 0
    let mut block_index: usize = 0
    while block_index < module.functions.length() {
        let function: MirFunction = module.functions⁅block_index⁆
        let mut function_block: usize = 0
        while function_block < function.blocks.length() {
            let block: MirBlock = function.blocks⁅function_block⁆
            let mut instruction_index: usize = 0
            while instruction_index < block.instructions.length() {
                let instruction: MirInstruction = block.instructions⁅instruction_index⁆
                match instruction.kind {
                    case FieldGet { object, field }:
                        if field == "size" {
                            size_field_reads = size_field_reads + 1
                        }
                    case Call { symbol, arguments, return_type }:
                        if symbol.contains("size") {
                            size_calls = size_calls + 1
                        }
                    else:
                        ()
                }
                instruction_index = instruction_index + 1
            }
            function_block = function_block + 1
        }
        block_index = block_index + 1
    }
    if size_field_reads != 0 {
        panic("property style zero arg must not lower to field read")
    }
    if size_calls != 2 {
        panic("both zero arg forms must lower to method calls")
    }
}

[test]
micro `unknown token diagnostic spans the offending character`() {
    let result: ValkyrieCompileResult = valkyrie_run_frontend([
        binding_unit(
            "binding_probe",
            "binding_probe.v",
            "micro run() -> i64 \{ return 1 \\ \}\n")
    ])
    if result.success {
        panic("stray backslash must be rejected")
    }
    if result.error.span.start >= result.error.span.stop {
        panic("unknown token diagnostic must cover the offending character")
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
