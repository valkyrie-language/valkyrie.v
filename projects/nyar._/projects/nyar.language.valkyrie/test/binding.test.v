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
        r"""namespace sample;
micro adjust(value: i64) -> i64 { return value + 1 }
""")
}

[test]
micro `same namespace cross file requires explicit import`() {
    let imported: ValkyrieCompileResult = valkyrie_run_frontend([
        sample_callee(),
        binding_unit(
            "sample",
            "sample/caller.v",
            r"""namespace sample;
using sample::{adjust};
micro run() -> i64 { return adjust(41) }
""")
    ])
    if !imported.success {
        panic("explicit import must resolve cross file symbol: " ++ imported.error.code)
    }
    let missing: ValkyrieCompileResult = valkyrie_run_frontend([
        sample_callee(),
        binding_unit(
            "sample",
            "sample/caller.v",
            r"""namespace sample;
micro run() -> i64 { return adjust(41) }
""")
    ])
    if missing.success {
        panic("missing import must not resolve cross file symbol")
    }
    let wrong: ValkyrieCompileResult = valkyrie_run_frontend([
        binding_unit(
            "sample",
            "sample/other.v",
            r"""namespace sample;
micro other(value: i64) -> i64 { return value }
"""),
        sample_callee(),
        binding_unit(
            "sample",
            "sample/caller.v",
            r"""namespace sample;
using sample::{other};
micro run() -> i64 { return adjust(41) }
""")
    ])
    if wrong.success {
        panic("unrelated import must not expose another file symbol")
    }
}

[test]
micro `zero arg property style merges with call style`() {
    let source: utf8 = r"""structure Box { value: i64 }
imply Box {
    micro size(self) -> i64 { return self.value }
}
micro run() -> i64 {
    let item: Box = Box { value: 40 }
    return item.size() + item.size
}
"""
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
        r"""namespace sample;
structure Widget { value: i64 }
""")
    let missing: ValkyrieCompileResult = valkyrie_run_frontend([
        declared,
        binding_unit(
            "sample",
            "sample/caller.v",
            r"""namespace sample;
micro run() -> i64 {
    let item: Widget = Widget { value: 1 }
    return item.value
}
""")
    ])
    if missing.success {
        panic("cross file type without import must be rejected")
    }
    let imported: ValkyrieCompileResult = valkyrie_run_frontend([
        declared,
        binding_unit(
            "sample",
            "sample/caller.v",
            r"""namespace sample;
using sample::{Widget};
micro run() -> i64 {
    let item: Widget = Widget { value: 1 }
    return item.value
}
""")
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
            r"""namespace sample;
micro ok() -> i64 { return 1 }
"""),
        binding_unit(
            "sample",
            "sample/bad.v",
            r"""namespace sample;
micro broken() -> i64 {
    return missing_value
}
""")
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
    let source: utf8 = r"""structure Box { value: i64 }
imply Box {
    micro size(self) -> i64 { return self.value }
}
micro run() -> i64 {
    let item: Box = Box { value: 40 }
    return item.size() + item.size
}
"""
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
                        let mut field_decl_index: usize = 0
                        while field_decl_index < module.types.length() {
                            let field_decl: MirTypeDecl = module.types⁅field_decl_index⁆
                            if field_decl.declaration == field.declaration {
                                if (field.index as usize) < field_decl.fields.length() && field_decl.fields⁅field.index as usize⁆.name == "size" {
                                    size_field_reads = size_field_reads + 1
                                }
                            }
                            field_decl_index = field_decl_index + 1
                        }
                    case InvokeDirect { declaration, arguments }:
                        # 目标身份经已绑定声明解析回函数符号，不再读取调用节点的符号文本。
                        let mut callee_index: i32 = -1
                        let mut probe: usize = 0
                        while probe < module.functions.length() {
                            if module.functions⁅probe⁆.declaration.index == declaration.index {
                                callee_index = probe as i32
                            }
                            probe = probe + 1
                        }
                        if callee_index >= 0 {
                            if module.functions⁅callee_index as usize⁆.symbol.contains("size") {
                                size_calls = size_calls + 1
                            }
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
    let source: utf8 = r"""micro run(x: i64) -> bool {
    return x as usize < 3
}
"""
    let result: ValkyrieCompileResult = valkyrie_run_frontend([
        binding_unit("binding_probe", "binding_probe.v", source)
    ])
    if !result.success {
        panic("cast followed by comparison must compile: " ++ result.error.code)
    }
}
