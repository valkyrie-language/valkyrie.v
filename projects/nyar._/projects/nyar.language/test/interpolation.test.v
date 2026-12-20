namespace nyar.language.valkyrie.test;

using std.data.text.valkyrie::{
    parse_valkyrie_source,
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
micro `interpolation desugars to display and concat`() {
    let source: utf8 = "micro f(state: i64) -> utf8 \{ return \"str:\{state\}\"; \}\n"
    match parse_valkyrie_source(source) {
        case Fine(module):
            let mut saw_concat: bool = false
            let mut saw_display: bool = false
            let mut saw_call: bool = false
            let mut index: usize = 0
            while index < module.expressions.length() {
                let expression: ValkyrieExpression = module.expressions⁅index⁆
                match expression.kind {
                    case Binary { op, left, right }:
                        match op {
                            case Concat:
                                saw_concat = true
                            else:
                                ()
                        }
                    case Field { object, field }:
                        if field == "display" {
                            saw_display = true
                        }
                    case Call { callee, arguments }:
                        saw_call = true
                    else:
                        ()
                }
                index = index + 1
            }
            if !saw_concat || !saw_display || !saw_call {
                panic("interpolation must desugar to display call concatenated with text")
            }
        case Fail(diagnostic):
            panic("interpolation source must parse")
    }
}

[test]
micro `plain text literal stays plain`() {
    let source: utf8 = "micro f() -> utf8 \{ return \"plain\"; \}\n"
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
    let source: utf8 = "structure State \{ string_count: i64 \}\ntrait Display \{ micro display(self): utf8 \}\nimply i64: Display \{ micro display(self): utf8 \{ return \"n\" \} \}\nmicro next(state: State) -> i64 \{ return state.string_count + 1 \}\nmicro one() -> utf8 \{ let state: State = State \{ string_count: 0 \}; return \"s:\{next(state)\}\" \}\n"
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
                        case Call { symbol, arguments, return_type }:
                            if symbol.contains("next") {
                                next_calls = next_calls + 1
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
    let source: utf8 = "structure State \{ string_count: i64 \}\ntrait Display \{ micro display(self): utf8 \}\nimply i64: Display \{ micro display(self): utf8 \{ return \"n\" \} \}\nmicro labels() -> utf8 \{ let mut state: State = State \{ string_count: 0 \}; let first: utf8 = \"str:\{state.string_count\}\"; state.string_count = state.string_count + 1; let second: utf8 = \"str:\{state.string_count\}\"; return first ++ second \}\n"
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
                        case Binary { op, left, right }:
                            match op {
                                case Concat:
                                    concat_count = concat_count + 1
                                else:
                                    ()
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
        panic("two interpolations plus final concatenation must lower to concat instructions")
    }
}

[test]
micro `attribute arguments accept qualified paths and strings`() {
    let source: utf8 = "[host_provider(std::collection::array::length)]\nprivate micro provider<T>(array: [T]): usize \{ return 0 \}\n[x86_64_operator(\"array.length\")]\nprivate micro intrinsic<T>(array: [T]): usize \{ \}\n"
    match parse_valkyrie_source(source) {
        case Fine(module):
            if module.functions.length() != 2 {
                panic("two attributed functions expected")
            }
            let provider_attrs = module.functions⁅0⁆.attributes
            if provider_attrs.length() != 1 || provider_attrs⁅0⁆.arguments.length() != 1 {
                panic("host_provider attribute argument missing")
            }
            if provider_attrs⁅0⁆.arguments⁅0⁆ != "std.collection.array.length" {
                panic("qualified attribute path must normalize with dots")
            }
            let operator_attrs = module.functions⁅1⁆.attributes
            if operator_attrs.length() != 1 || operator_attrs⁅0⁆.arguments.length() != 1 {
                panic("x86_64_operator attribute argument missing")
            }
            if operator_attrs⁅0⁆.arguments⁅0⁆ != "array.length" {
                panic("string attribute argument must be preserved")
            }
        case Fail(diagnostic):
            panic("attributed declarations must parse")
    }
}

[test]
micro `pointer width alias resolves display and empty array arguments bind`() {
    let source: utf8 = "trait Display \{ micro display(self): utf8 \}\nimply u64: Display \{ micro display(self): utf8 \{ return \"n\" \} \}\nstructure S \{ value: i64 \}\nimply S \{ micro take(self, items: [i64]) -> i64 \{ return items.length as i64 \} \}\nmicro label(x: usize) -> utf8 \{ return \"n=\{x\}\" \}\nmicro use_empty() -> i64 \{ let s: S = S \{ value: 1 \}; return s.take([]) \}\n"
    let result: ValkyrieCompileResult = valkyrie_run_frontend([interpolation_test_unit(source)])
    if !result.success {
        let detail: utf8 = result.error.code ++ " " ++ result.error.message
        panic(detail)
    }
}

[test]
micro `empty braces remain literal template text`() {
    let source: utf8 = "micro f(x: i64) -> utf8 \{ return \"x=\{\} y=\{\}\" \}\n"
    let unit: ValkyrieSourceUnit = interpolation_test_unit(source)
    let result: ValkyrieCompileResult = valkyrie_run_frontend([unit])
    if !result.success {
        let detail: utf8 = result.error.code ++ " " ++ result.error.message
        panic(detail)
    }
    match parse_valkyrie_source(source) {
        case Fine(module):
            let mut literal_found: bool = false
            let mut index: usize = 0
            while index < module.expressions.length() {
                match module.expressions⁅index⁆.kind {
                    case StringLiteral { value }:
                        if value == "x=\{\} y=\{\}" {
                            literal_found = true
                        }
                    else:
                        ()
                }
                index = index + 1
            }
            if !literal_found {
                panic("empty braces must stay in a single string literal")
            }
        case Fail(diagnostic):
            panic(diagnostic.code)
    }
}

[test]
micro `attribute named arguments keep the value`() {
    let source: utf8 = "[export(case: \"camelCase\")]\nmicro two_sum(a: i64, b: i64) -> i64 \{ return a \}\n"
    match parse_valkyrie_source(source) {
        case Fine(module):
            if module.functions.length() != 1 {
                panic("one attributed function expected")
            }
            let attrs = module.functions⁅0⁆.attributes
            if attrs.length() != 1 || attrs⁅0⁆.name != "export" || attrs⁅0⁆.arguments.length() != 1 {
                panic("named attribute argument must be preserved as value")
            }
            if attrs⁅0⁆.arguments⁅0⁆ != "camelCase" {
                panic("named attribute argument value mismatch")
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
