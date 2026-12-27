namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.{SessionInput, SessionOption};
using nyar.language.valkyrie.mir;
using std.collection.{ArrayList, HashMap};
using std.types.{Fine, Fail, Result};

# Input is the checked snapshot. Keep its bodies as the sole execution source
# throughout this pass, independent of the order of callers and callees.
imply ValkyrieVerifiedModules {
    # A build policy, not a dependency of the language check. The session has
    # already checked uniqueness of option keys when installing this snapshot.
    micro prepare_source_calls(self, snapshot: SessionInput) -> Result<ValkyrieVerifiedModules, utf8> {
        let mut i: usize = 0
        while i < snapshot.options.length() {
            let setting: SessionOption = snapshot.options⁅i⁆
            if setting.name == "valkyrie.evaluation_budget" {
                let mut j: usize = 0
                while j < setting.value.byte_length() {
                    let digit: u8 = setting.value.byte_at(j)
                    if digit < b'0' || digit > b'9' { return Fail("valkyrie.optimize.invalid_evaluation_budget") }
                    j = j + 1
                }
                let budget: i64 = match valkyrie_parse_i64_literal(setting.value) {
                    case Fine(value): value
                    case Fail(_): return Fail("valkyrie.optimize.invalid_evaluation_budget")
                }
                if (budget as usize) as i64 != budget { return Fail("valkyrie.optimize.invalid_evaluation_budget") }
                match self.reduce_source_calls(budget as usize) {
                    case Fine(result): return Fine(result)
                    case Fail(error): return Fail(error.code)
                }
            }
            i = i + 1
        }
        return Fine(self)
    }

    micro reduce_source_calls(self, budget: usize) -> Result<ValkyrieVerifiedModules, MirVerifyFailure> {
        if budget == 0 || self.mir_modules.length() == 0 { return Fine(self) }
        let signatures: MirCallableIndex = match mir_index_callables(self.mir_modules) {
            case Fine(index): index
            case Fail(error): return Fail(error)
        }
        let mut functions: HashMap<usize, MirFunction> = HashMap::new(0)
        let mut m: usize = 0
        while m < self.mir_modules.length() {
            let entries: [MirFunction] = self.mir_modules⁅m⁆.functions
            let mut i: usize = 0
            while i < entries.length() {
                functions.insert(entries⁅i⁆.declaration.index, entries⁅i⁆)
                i = i + 1
            }
            m = m + 1
        }
        let mut pass: SourceEvaluation = SourceEvaluation {
            table: self.mir_modules⁅0⁆.type_table, functions: functions, remaining: budget
        }
        let mut modules: ArrayList<MirModule> = ArrayList::new(self.mir_modules.length())
        let mut part_index: usize = 0
        while part_index < self.mir_modules.length() {
            let mut part: MirModule = self.mir_modules⁅part_index⁆
            let mut bodies: ArrayList<MirFunction> = ArrayList::new(part.functions.length())
            let mut i: usize = 0
            while i < part.functions.length() {
                let mut body: MirFunction = part.functions⁅i⁆
                if pass.remaining > 0 && body.implementation.has_body() {
                    let mut blocks: ArrayList<MirBlock> = ArrayList::new(body.blocks.length())
                    let mut b: usize = 0
                    while b < body.blocks.length() {
                        blocks.push(pass.reduce_block(body.blocks⁅b⁆))
                        b = b + 1
                    }
                    body.blocks = blocks.to_array()
                    # Only call kinds change. Block edges, aggregate references,
                    # signatures, source ranges and value slots are immutable.
                    let failure: MirVerifyFailure = mir_verify_function(body, part.type_table, signatures)
                    if failure.code.length() > 0 { return Fail(failure) }
                }
                bodies.push(body)
                i = i + 1
            }
            part.functions = bodies.to_array()
            modules.push(part)
            part_index = part_index + 1
        }
        let mut reduced: ValkyrieVerifiedModules = self
        reduced.mir_modules = modules.to_array()
        return Fine(reduced)
    }
}
