namespace nyar.language.valkyrie.test;

using std.data.text.valkyrie::{
    parse_valkyrie_source,
    val_decode_cooked_text,
    val_decode_byte_text,
    ValkyrieParseResult,
    ValkyrieModule,
    ValkyrieExpression,
    ValkyrieExprKind
};
using nyar.language.valkyrie::{valkyrie_run_frontend, ValkyrieCompileResult, ValkyrieSourceUnit};
using nyar.language.valkyrie.mir::{MirModule, MirFunction, MirBlock, MirInstruction};

micro interpolation_test_unit(source: utf8) -> ValkyrieSourceUnit {
    return ValkyrieSourceUnit {
        package_name: "interp_probe",
        path: "interp_probe.v",
        source: source
    }
}

[test]
micro `using accepts dotted and colon selection imports`() {
    let dotted: utf8 = "using util.\{adjust\};\nmicro f() -> i64 \{ return adjust(1) \}\n"
    match parse_valkyrie_source(dotted) {
        case Fine(module):
            if module.imports.length() != 1 {
                panic("dotted using must produce one import")
            }
            let item = module.imports⁅0⁆
            if item.path != "util" || item.bindings.length() != 1 || item.bindings⁅0⁆ != "adjust" {
                panic("dotted using must bind adjust from util")
            }
        case Fail(diagnostic):
            panic("dotted selection import must parse")
    }
    let scoped: utf8 = "using util::\{adjust\};\nmicro f() -> i64 \{ return adjust(1) \}\n"
    match parse_valkyrie_source(scoped) {
        case Fine(module):
            if module.imports.length() != 1 || module.imports⁅0⁆.bindings⁅0⁆ != "adjust" {
                panic("scoped selection import must keep parsing")
            }
        case Fail(diagnostic):
            panic("scoped selection import must parse")
    }
}

[test]
micro `interpolation keeps data-layer syntax and binds through language layer`() {
    let source: utf8 = """imply utf8 \{ infix `++`(self, other: utf8): utf8 \{ return self \} \}\ntrait Display \{ micro display(self): utf8 \}\nimply i64: Display \{ micro display(self): utf8 \{ return \"n\" \} \}\nmicro f(state: i64) -> utf8 \{ return \"str:\{state\}\"; \}\n"""
    match parse_valkyrie_source(source) {
        case Fine(module):
            let mut saw_interpolation: bool = false
            let mut saw_data_desugar: bool = false
            let mut index: usize = 0
            while index < module.expressions.length() {
                let expression: ValkyrieExpression = module.expressions⁅index⁆
                match expression.kind {
                    case Interpolation { segments }:
                        saw_interpolation = true
                    case InfixCall { spelling, operator_span, left, right }:
                        if spelling == "++" {
                            saw_data_desugar = true
                        }
                    case Field { object, field }:
                        if field == "display" {
                            saw_data_desugar = true
                        }
                    else:
                        ()
                }
                index = index + 1
            }
            if !saw_interpolation || saw_data_desugar {
                panic("data layer must emit faithful interpolation structure without deciding display or ++ semantics")
            }
        case Fail(diagnostic):
            panic("interpolation source must parse")
    }
    let result: ValkyrieCompileResult = valkyrie_run_frontend([interpolation_test_unit(source)])
    if !result.success {
        let detail: utf8 = result.error.code ++ " " ++ result.error.message
        panic(detail)
    }
    let mut saw_display: bool = false
    let mut saw_concat: bool = false
    let mut module_index: usize = 0
    while module_index < result.mir_modules.length() {
        let module: MirModule = result.mir_modules⁅module_index⁆
        let mut function_index: usize = 0
        while function_index < module.functions.length() {
            let function: MirFunction = module.functions⁅function_index⁆
            let mut block_index: usize = 0
            while block_index < function.blocks.length() {
                let block: MirBlock = function.blocks⁅block_index⁆
                let mut instruction_index: usize = 0
                while instruction_index < block.instructions.length() {
                    let instruction: MirInstruction = block.instructions⁅instruction_index⁆
                    match instruction.kind {
                        case InvokeDirect { declaration, arguments }:
                            let mut target_index: i32 = -1
                            let mut probe: usize = 0
                            while probe < module.functions.length() {
                                if module.functions⁅probe⁆.declaration.index == declaration.index {
                                    target_index = probe as i32
                                }
                                probe = probe + 1
                            }
                            if target_index >= 0 {
                                let symbol: utf8 = module.functions⁅target_index as usize⁆.symbol
                                if symbol.contains("display") {
                                    saw_display = true
                                }
                                if symbol.contains("++") {
                                    saw_concat = true
                                }
                            }
                        else:
                            ()
                    }
                    instruction_index = instruction_index + 1
                }
                block_index = block_index + 1
            }
            function_index = function_index + 1
        }
        module_index = module_index + 1
    }
    if !saw_display || !saw_concat {
        panic("language layer must bind display and infix ++ as ordinary invocations")
    }
}

[test]
micro `interpolation requires visible display declaration`() {
    let source: utf8 = """imply utf8 \{ infix `++`(self, other: utf8): utf8 \{ return self \} \}\nmicro f(state: i64) -> utf8 \{ return \"str:\{state\}\"; \}\n"""
    let result: ValkyrieCompileResult = valkyrie_run_frontend([interpolation_test_unit(source)])
    if result.success {
        panic("interpolation must require a bound display declaration")
    }
}

[test]
micro `plain text literal stays plain`() {
    let source: utf8 = """micro f() -> utf8 \{ return \"plain\"; \}\n"""
    match parse_valkyrie_source(source) {
        case Fine(module):
            if module.expressions.length() == 0 {
                panic("plain literal must produce an expression")
            }
        case Fail(diagnostic):
            panic("plain literal must parse")
    }
}

[test]
micro `interpolation evaluates side effect expression once`() {
    let source: utf8 = """imply utf8 \{ infix `++`(self, other: utf8): utf8 \{ return self \} \}\nstructure State \{ string_count: i64 \}\ntrait Display \{ micro display(self): utf8 \}\nimply i64: Display \{ micro display(self): utf8 \{ return \"n\" \} \}\nmicro next(state: State) -> i64 \{ return state.string_count + 1 \}\nmicro one() -> utf8 \{ let state: State = State \{ string_count: 0 \}; return \"s:\{next(state)\}\" \}\n"""
    let result: ValkyrieCompileResult = valkyrie_run_frontend([interpolation_test_unit(source)])
    if !result.success {
        let detail: utf8 = result.error.code ++ " " ++ result.error.message
        panic(detail)
    }
    let mut next_calls: usize = 0
    let mut module_index: usize = 0
    while module_index < result.mir_modules.length() {
        let module: MirModule = result.mir_modules⁅module_index⁆
        let mut function_index: usize = 0
        while function_index < module.functions.length() {
            let function: MirFunction = module.functions⁅function_index⁆
            let mut block_index: usize = 0
            while block_index < function.blocks.length() {
                let block: MirBlock = function.blocks⁅block_index⁆
                let mut instruction_index: usize = 0
                while instruction_index < block.instructions.length() {
                    let instruction: MirInstruction = block.instructions⁅instruction_index⁆
                    match instruction.kind {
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
                                if module.functions⁅callee_index as usize⁆.symbol.contains("next") {
                                    next_calls = next_calls + 1
                                }
                            }
                        else:
                            ()
                    }
                    instruction_index = instruction_index + 1
                }
                block_index = block_index + 1
            }
            function_index = function_index + 1
        }
        module_index = module_index + 1
    }
    if next_calls != 1 as usize {
        panic("interpolation side-effect expression must be lowered exactly once")
    }
}

[test]
micro `bootstrap interpolation regression reaches mir with display`() {
    let source: utf8 = """imply utf8 \{ infix `++`(self, other: utf8): utf8 \{ return self \} \}\nstructure State \{ string_count: i64 \}\ntrait Display \{ micro display(self): utf8 \}\nimply i64: Display \{ micro display(self): utf8 \{ return \"n\" \} \}\nmicro labels() -> utf8 \{ let mut state: State = State \{ string_count: 0 \}; let first: utf8 = \"str:\{state.string_count\}\"; state.string_count = state.string_count + 1; let second: utf8 = \"str:\{state.string_count\}\"; return first ++ second \}\n"""
    let result: ValkyrieCompileResult = valkyrie_run_frontend([interpolation_test_unit(source)])
    if !result.success {
        let detail: utf8 = result.error.code ++ " " ++ result.error.message
        panic(detail)
    }
    let mut concat_count: usize = 0
    let mut module_index: usize = 0
    while module_index < result.mir_modules.length() {
        let module: MirModule = result.mir_modules⁅module_index⁆
        let mut function_index: usize = 0
        while function_index < module.functions.length() {
            let function: MirFunction = module.functions⁅function_index⁆
            let mut block_index: usize = 0
            while block_index < function.blocks.length() {
                let block: MirBlock = function.blocks⁅block_index⁆
                let mut instruction_index: usize = 0
                while instruction_index < block.instructions.length() {
                    let instruction: MirInstruction = block.instructions⁅instruction_index⁆
                    match instruction.kind {
                        case InvokeDirect { declaration, arguments }:
                            let mut callee_index: i32 = -1
                            let mut probe: usize = 0
                            while probe < module.functions.length() {
                                if module.functions⁅probe⁆.declaration.index == declaration.index {
                                    callee_index = probe as i32
                                }
                                probe = probe + 1
                            }
                            if callee_index >= 0 {
                                if module.functions⁅callee_index as usize⁆.symbol.contains("++") {
                                    concat_count = concat_count + 1
                                }
                            }
                        else:
                            ()
                    }
                    instruction_index = instruction_index + 1
                }
                block_index = block_index + 1
            }
            function_index = function_index + 1
        }
        module_index = module_index + 1
    }
    if concat_count < 3 as usize {
        panic("two interpolations plus final concatenation must lower to bound ++ invocations")
    }
}

[test]
micro `interpolation requires visible infix ++ declaration`() {
    let source: utf8 = """trait Display \{ micro display(self): utf8 \}\nimply i64: Display \{ micro display(self): utf8 \{ return \"n\" \} \}\nmicro one() -> utf8 \{ return \"s:\{1\}\" \}\n"""
    let result: ValkyrieCompileResult = valkyrie_run_frontend([interpolation_test_unit(source)])
    if result.success {
        panic("interpolation must require a visible infix ++ declaration")
    }
}

[test]
micro `attribute arguments accept qualified paths and strings`() {
    let source: utf8 = """[host_provider(sample::clock::now)]\nprivate micro provider(): i64 \{ return ticks() \}\n[c(\"clock\", \"read_ticks\")]\nprivate micro ticks(): i64\n"""
    match parse_valkyrie_source(source) {
        case Fine(module):
            if module.functions.length() != 2 {
                panic("two attributed functions expected")
            }
            let provider_attrs = module.functions⁅0⁆.attributes
            if provider_attrs.length() != 1 || provider_attrs⁅0⁆.arguments.length() != 1 {
                panic("host_provider attribute argument missing")
            }
            let target = provider_attrs⁅0⁆.arguments⁅0⁆
            if target.label != "" || target.expression < 0 || (target.expression as usize) >= module.expressions.length() {
                panic("qualified attribute argument must reference its expression")
            }
            match module.expressions⁅target.expression as usize⁆.kind {
                case Name { path, applied_types }:
                    if path != "sample::clock::now" || applied_types.length() != 0 {
                        panic("qualified attribute paths must preserve the source separator")
                    }
                else: panic("expected a name expression")
            }
            let imports = module.functions⁅1⁆.attributes
            if imports.length() != 1 || imports⁅0⁆.name != "c" || imports⁅0⁆.arguments.length() != 2 {
                panic("external binding arguments missing")
            }
            let symbol = imports⁅0⁆.arguments⁅1⁆
            if symbol.label != "" || symbol.expression < 0 || (symbol.expression as usize) >= module.expressions.length() {
                panic("external symbol must reference its expression")
            }
            match module.expressions⁅symbol.expression as usize⁆.kind {
                case StringLiteral { value, quote, quote_prefix, template }:
                    if value != "read_ticks" || template { panic("string attribute argument must be preserved") }
                else: panic("expected a string expression")
            }
        case Fail(diagnostic):
            panic("attributed declarations must parse")
    }
}

[test]
micro `pointer width alias resolves display and empty array arguments bind`() {
    let source: utf8 = """imply utf8 \{ infix `++`(self, other: utf8): utf8 \{ return self \} \}\ntrait Display \{ micro display(self): utf8 \}\nimply u64: Display \{ micro display(self): utf8 \{ return \"n\" \} \}\nstructure S \{ value: i64 \}\nimply S \{ micro take(self, items: [i64]) -> i64 \{ return items.length as i64 \} \}\nmicro label(x: usize) -> utf8 \{ return \"n=\{x\}\" \}\nmicro use_empty() -> i64 \{ let s: S = S \{ value: 1 \}; return s.take([]) \}\n"""
    let result: ValkyrieCompileResult = valkyrie_run_frontend([interpolation_test_unit(source)])
    if !result.success {
        let detail: utf8 = result.error.code ++ " " ++ result.error.message
        panic(detail)
    }
}

[test]
micro `empty and malformed interpolation templates are rejected`() {
    let bad_sources: [utf8] = [
        r'micro f() -> utf8 { return "x={}" }',
        r'micro f() -> utf8 { return "x={ }" }',
        r'micro f() -> utf8 { return "x={<# note #>}" }',
        r'micro f() -> utf8 { return "x={" }',
        r'micro f() -> utf8 { return "x=}" }',
        r'micro f() -> utf8 { return "x={1}}" }',
        r'micro f() -> utf8 { return "x={1 2}" }'
    ]
    let mut index: usize = 0
    while index < bad_sources.length() {
        match parse_valkyrie_source(bad_sources⁅index⁆) {
            case Fine(module):
                panic("malformed interpolation template must be rejected")
            case Fail(diagnostic):
                ()
        }
        index = index + 1
    }
}

[test]
micro `escaped and raw braces stay literal text`() {
    let sources: [utf8] = [
        r'micro f() -> utf8 { return "x=\{\}" }',
        r'micro f() -> utf8 { return r"x={}" }'
    ]
    let mut source_index: usize = 0
    while source_index < sources.length() {
        match parse_valkyrie_source(sources⁅source_index⁆) {
            case Fine(module):
                let mut literal_found: bool = false
                let mut index: usize = 0
                while index < module.expressions.length() {
                    match module.expressions⁅index⁆.kind {
                        case StringLiteral { value, quote, quote_prefix, template }:
                            if value == "x=\{\}" {
                                literal_found = true
                            }
                        else:
                            ()
                    }
                    index = index + 1
                }
                if !literal_found {
                    panic("escaped and raw braces must decode to literal braces")
                }
            case Fail(diagnostic):
                panic(diagnostic.code)
        }
        source_index = source_index + 1
    }
}

[test]
micro `cooked and byte escape branches emit the intended bytes`() {
    let cooked: utf8 = "\\n\\r\\t\\b\\f\\/\\\\\\'\\\u0022\\\u007B\\\u007D\\uD83C\\uDF31\\u007B\\u007D"
    let expected: [u8] = [10, 13, 9, 8, 12, 47, 92, 39, 34, 123, 125, 240, 159, 140, 177, 123, 125]
    match val_decode_cooked_text(cooked, 0) {
        case Fine(decoded):
            if decoded.byte_length() != expected.length() {
                panic("cooked escape output must have the expected UTF-8 length")
            }
            let mut index: usize = 0
            while index < expected.length() {
                if decoded.byte_at(index) != expected⁅index⁆ {
                    panic("cooked escape output must preserve every expected byte")
                }
                index = index + 1
            }
        case Fail(diagnostic):
            panic(diagnostic.code)
    }
    let byte_sources: [utf8] = ["A", "\\n", "\\t", "\\r", "\\0", "\\\\", "\\'", "\\\u0022", "\\x7F"]
    let expected_bytes: [u8] = [65, 10, 9, 13, 0, 92, 39, 34, 127]
    let mut index: usize = 0
    while index < byte_sources.length() {
        match val_decode_byte_text(byte_sources⁅index⁆, 0) {
            case Fine(decoded):
                if decoded.byte_length() != 1 || decoded.byte_at(0) != expected_bytes⁅index⁆ {
                    panic("byte escape output must preserve the expected byte")
                }
            case Fail(diagnostic):
                panic(diagnostic.code)
        }
        index = index + 1
    }
}

[test]
micro `unicode escapes decode scalars and surrogate pairs`() {
    let pair_source: utf8 = r'micro f() -> utf8 { return "\uD83C\uDF31" }'
    match parse_valkyrie_source(pair_source) {
        case Fine(module):
            let mut found: bool = false
            let mut index: usize = 0
            while index < module.expressions.length() {
                match module.expressions⁅index⁆.kind {
                    case StringLiteral { value, quote, quote_prefix, template }:
                        if value == "🌱" {
                            found = true
                        }
                    else:
                        ()
                }
                index = index + 1
            }
            if !found {
                panic("surrogate pair must decode to one scalar value")
            }
        case Fail(diagnostic):
            panic(diagnostic.code)
    }
    let brace_source: utf8 = r'micro f() -> utf8 { return "\u007B\u007D" }'
    match parse_valkyrie_source(brace_source) {
        case Fine(module):
            let mut found: bool = false
            let mut index: usize = 0
            while index < module.expressions.length() {
                match module.expressions⁅index⁆.kind {
                    case StringLiteral { value, quote, quote_prefix, template }:
                        if value == "\{\}" {
                            found = true
                        }
                    else:
                        ()
                }
                index = index + 1
            }
            if !found {
                panic("unicode braces must decode as text values without re-triggering templates")
            }
        case Fail(diagnostic):
            panic(diagnostic.code)
    }
    let bad_sources: [utf8] = [
        r'micro f() -> utf8 { return "\uD83C" }',
        r'micro f() -> utf8 { return "\uDF31" }',
        r'micro f() -> utf8 { return "\uDF31\uD83C" }',
        r'micro f() -> utf8 { return "\uD83Cx\uDF31" }',
        r'micro f() -> utf8 { return "\uD83C{1}\uDF31" }',
        r'micro f() -> utf8 { return "\q" }',
        r'micro f() -> utf8 { return "\u12G4" }',
        r'micro f() -> utf8 { return "\u41" }',
        r'micro f() -> utf8 { return "abc\" }'
    ]
    let mut index: usize = 0
    while index < bad_sources.length() {
        match parse_valkyrie_source(bad_sources⁅index⁆) {
            case Fine(module):
                panic("invalid escape or surrogate must be rejected")
            case Fail(diagnostic):
                ()
        }
        index = index + 1
    }
}

[test]
micro `interpolation boundaries follow ordinary lexical comments and quotes`() {
    let good_sources: [utf8] = [
        r'micro f() -> utf8 { return "{1 <# } #> + 2}" }',
        r'micro f() -> utf8 { return "{1 <# <# } #> #> + 2}" }',
        r'micro f() -> utf8 { return "{1 # } ignored
 + 2}" }'
    ]
    let mut index: usize = 0
    while index < good_sources.length() {
        match parse_valkyrie_source(good_sources⁅index⁆) {
            case Fine(module):
                ()
            case Fail(diagnostic):
                panic(diagnostic.code)
        }
        index = index + 1
    }
}

[test]
micro `single and double quotes settle from context and reject bad char defaults`() {
    let good_sources: [utf8] = [
        r"micro f() -> utf8 { return 'x' }",
        r"micro f() -> utf8 { return 'abc' }",
        r"micro f() -> utf8 { return '' }",
        'micro f() -> char \{ return "x" \}',
        'micro f() -> char \{ return "\\uD83C\\uDF31" \}',
        r"micro f() -> char { let c = 'x'; return c }",
        r"micro f() -> utf8 { return r'abc{}' }"
    ]
    let mut index: usize = 0
    while index < good_sources.length() {
        let result: ValkyrieCompileResult = valkyrie_run_frontend([interpolation_test_unit(good_sources⁅index⁆)])
        if !result.success {
            let detail: utf8 = result.error.code ++ " " ++ result.error.message
            panic(detail)
        }
        index = index + 1
    }
    let bad_sources: [utf8] = [
        r"micro f() { let c = 'ab' }",
        r"micro f() { let c = '' }",
        'micro f() -> utf8 \{ return "a\\"b" \}'
    ]
    let mut bad_index: usize = 0
    while bad_index < bad_sources.length() {
        let result: ValkyrieCompileResult = valkyrie_run_frontend([interpolation_test_unit(bad_sources⁅bad_index⁆)])
        if result.success {
            panic("invalid character default or quote delimiter escape must fail")
        }
        bad_index = bad_index + 1
    }
}

[test]
micro `single element tuple and unit grouping preserve type identity`() {
    let good_sources: [utf8] = [
        "micro f() -> (i64,) \{ let t: (i64,) = (7,); return t \}\n",
        "micro f() -> i64 \{ let x: (i64) = 7; return x \}\n",
        r"unite Option<T> { [tag(0)] [constructor] Some { value: T }, [tag(1, default)] None } micro f() -> Option<(i64,)> { let a: Option<i64> = Some(7); let b: Option<(i64,)> = None; let c: Option<(i64,)> = Some((7,)); return c }",
        "micro f() -> unit \{ return () \}\n"
    ]
    let mut index: usize = 0
    while index < good_sources.length() {
        let result: ValkyrieCompileResult = valkyrie_run_frontend([interpolation_test_unit(good_sources⁅index⁆)])
        if !result.success {
            let detail: utf8 = result.error.code ++ " " ++ result.error.message
            panic(detail)
        }
        index = index + 1
    }
    let bad_source: utf8 = "micro f() -> utf8 \{ let t: (i64,) = (7); return 'a' \}\n"
    let bad_result: ValkyrieCompileResult = valkyrie_run_frontend([interpolation_test_unit(bad_source)])
    if bad_result.success {
        panic("single element tuple must not accept a two element tuple or a bare value")
    }
}

[test]
micro `recursive generic display impls specialize and typecheck`() {
    let source: utf8 = r'
imply utf8 { infix `++`(self, other: utf8): utf8 { return self } }
trait Display { micro display(self): utf8 }
imply utf8: Display { micro display(self): utf8 { return self } }
imply i64: Display { micro display(self): utf8 { return "n" } }
imply char: Display { micro display(self): utf8 { return "c" } }
imply unit: Display { micro display(self): utf8 { return "()" } }
imply (T,): Display {
    micro display(self): utf8 where T: Display {
        return "(" ++ self.0.display() ++ ",)"
    }
}
unite Option<T> {
    [tag(0)]
    [constructor]
    Some { value: T },
    [tag(1, default)]
    None,
}
imply Option<T>: Display {
    micro display(self): utf8 where T: Display {
        match self {
            case Some(value):
                "Some(" ++ value.display() ++ ")"
            case None:
                "None"
        }
    }
}
micro a() -> utf8 { let v: Option<(i64,)> = Some((7,)); return v.display() }
micro b() -> utf8 { return unit.display() }
micro c() -> utf8 { let v: (i64,) = (7,); return v.display() }
micro d() -> utf8 { let v: Option<unit> = Some(()); return v.display() }
'
    let result: ValkyrieCompileResult = valkyrie_run_frontend([interpolation_test_unit(source)])
    if !result.success {
        let detail: utf8 = result.error.code ++ " " ++ result.error.message
        panic(detail)
    }
}

[test]
micro `literal settle uses context and rejects empty char at typecheck`() {
    let good_sources: [utf8] = [
        "micro f() -> utf8 \{ let s: utf8 = ''; return s.display() \}\n",
        r'micro f() -> utf8 { return "".display() }'
    ]
    let mut index: usize = 0
    while index < good_sources.length() {
        let result: ValkyrieCompileResult = valkyrie_run_frontend([interpolation_test_unit(good_sources⁅index⁆)])
        if !result.success {
            let detail: utf8 = result.error.code ++ " " ++ result.error.message
            panic(detail)
        }
        index = index + 1
    }
    let bad_sources: [utf8] = [
        "trait Display \{ micro display(self): utf8 \}\nimply utf8: Display \{ micro display(self): utf8 \{ return self \} \}\nmicro f() -> utf8 \{ return ''.display() \}\n",
        "micro f() -> char \{ return '' \}\n"
    ]
    let mut bad_index: usize = 0
    while bad_index < bad_sources.length() {
        let result: ValkyrieCompileResult = valkyrie_run_frontend([interpolation_test_unit(bad_sources⁅bad_index⁆)])
        if result.success {
            panic("empty character literal must fail at typecheck")
        }
        if result.error.code != "valkyrie.typecheck.char_literal" {
            let detail: utf8 = result.error.code ++ " " ++ result.error.message
            panic(detail)
        }
        bad_index = bad_index + 1
    }
}

[test]
micro `attribute named arguments keep the value`() {
    let source: utf8 = """[export(case: \"camelCase\")]\nmicro two_sum(a: i64, b: i64) -> i64 \{ return a \}\n"""
    match parse_valkyrie_source(source) {
        case Fine(module):
            if module.functions.length() != 1 {
                panic("one attributed function expected")
            }
            let attrs = module.functions⁅0⁆.attributes
            if attrs.length() != 1 || attrs⁅0⁆.name != "export" || attrs⁅0⁆.arguments.length() != 1 {
                panic("named attribute argument must be preserved as value")
            }
            let argument = attrs⁅0⁆.arguments⁅0⁆
            if argument.label != "case" || argument.expression < 0 || (argument.expression as usize) >= module.expressions.length() {
                panic("named attribute argument must keep its label and expression")
            }
            match module.expressions⁅argument.expression as usize⁆.kind {
                case StringLiteral { value, quote, quote_prefix, template }:
                    if value != "camelCase" || template { panic("named attribute argument value mismatch") }
                else: panic("expected a named string argument")
            }
        case Fail(diagnostic):
            panic("named attribute argument must parse")
    }
}

[test]
micro `generic variant construction propagates tuple and self hints`() {
    let source: utf8 = "unite Result<T, E> \{ [constructor] Fine \{ value: T \}, [constructor] Fail \{ error: E \} \}\nstructure Wrap \{ value: i64 \}\nimply Wrap \{ micro build() -> Result<Self, i64> \{ return Fine \{ value: (3 as char, 1) \} \} \}\nmicro helper() -> Result<(char, usize), i64> \{ return Fine \{ value: (65 as char, 1) \} \}\n"
    let result: ValkyrieCompileResult = valkyrie_run_frontend([interpolation_test_unit(source)])
    if !result.success {
        let detail: utf8 = result.error.code ++ " " ++ result.error.message
        panic(detail)
    }
}
