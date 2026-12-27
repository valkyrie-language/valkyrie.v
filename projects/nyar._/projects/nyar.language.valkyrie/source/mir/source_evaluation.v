namespace nyar.language.valkyrie.mir;

using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.hir.{HirPatternValue};
using nyar.language.valkyrie.type_table;
using std.collection.{ArrayList, HashMap};
using std.types.{Option, Some, None};

# A known value keeps its original, already checked constant. No new value
# encoding and no rule for an operator or a particular nominal declaration.
private micro copyable_constant(table: TypeTable, item: MirInstruction) -> bool {
    if !type_table_fieldless_value(table, item.ty) { return false }
    match item.kind {
        case ConstInt { value }: return true
        case ConstFloat { value }: return true
        case ConstBool { value }: return type_table_is_bool(table, item.ty)
        else: return false
    }
}

class SourceEvaluation {
    table: TypeTable
    functions: HashMap<usize, MirFunction>
    remaining: usize
}

class SourceFrame {
    body: MirFunction
    current_block: MirBlock
    next: usize
    locals: HashMap<usize, MirInstruction>
    values: HashMap<u32, MirInstruction>
}

imply SourceEvaluation {
    # The budget is shared across the whole pass, including unsuccessful calls.
    micro spend(mut self) -> bool {
        if self.remaining == 0 { return false }
        self.remaining = self.remaining - 1
        return true
    }

    micro block(mut self, body: MirFunction, target: MirBlockId) -> Option<MirBlock> {
        let mut i: usize = 0
        while i < body.blocks.length() && self.spend() {
            if body.blocks⁅i⁆.id.index == target.index { return Some(body.blocks⁅i⁆) }
            i = i + 1
        }
        return None
    }

    micro enter(mut self, site: MirInstruction, inputs: HashMap<u32, MirInstruction>) -> Option<SourceFrame> {
        match site.kind {
            case InvokeDirect { declaration, arguments }:
                let body: MirFunction = match self.functions.get(declaration.index) {
                    case Some(item): item
                    case None: return None
                }
                if !body.implementation.has_body() || body.captures.length() != 0 || body.entry_block.is_none()
                    || body.params.length() != arguments.length() || body.return_type.value != site.ty.value { return None }
                let mut locals: HashMap<usize, MirInstruction> = HashMap::new(0)
                let mut i: usize = 0
                while i < arguments.length() {
                    if !self.spend() || body.params⁅i⁆.is_mutable { return None }
                    let value: MirInstruction = match inputs.get(arguments⁅i⁆) {
                        case Some(item): item
                        case None: return None
                    }
                    if value.ty.value != body.params⁅i⁆.ty.value { return None }
                    locals.insert(body.params⁅i⁆.local.index, value)
                    i = i + 1
                }
                let entry: MirBlock = match self.block(body, body.entry_block.unwrap()) {
                    case Some(found): found
                    case None: return None
                }
                return Some(SourceFrame { body: body, current_block: entry, next: 0, locals: locals, values: HashMap::new(0) })
            else: return None
        }
    }

    micro step(mut self, mut frame: SourceFrame, mut stack: ArrayList<SourceFrame>) -> bool {
        let op: MirInstruction = frame.current_block.instructions⁅frame.next⁆
        frame.next = frame.next + 1
        if copyable_constant(self.table, op) {
            frame.values.insert(op.result, op)
            return true
        }
        match op.kind {
            case LoadLocal { local, ty }:
                let loaded: MirInstruction = match frame.locals.get(local.index) {
                    case Some(found): found
                    case None: return false
                }
                if loaded.ty.value != ty.value { return false }
                frame.values.insert(op.result, loaded)
            case StoreLocal { local, value, ty }:
                let stored: MirInstruction = match frame.values.get(value) {
                    case Some(found): found
                    case None: return false
                }
                if stored.ty.value != ty.value { return false }
                frame.locals.insert(local.index, stored)
                frame.values.insert(op.result, stored)
            case InvokeDirect { declaration, arguments }:
                match self.enter(op, frame.values) {
                    case Some(child): stack.push(child)
                    case None: return false
                }
            else: return false
        }
        return true
    }

    # A checked literal branch observes the subject's value, not a user method.
    # The MIR verifier has established a common domain and canonical magnitudes.
    # Charge each inspected limb, so an arbitrary precision value cannot evade
    # the shared work limit simply by appearing in one terminator.
    private micro matches_literal(mut self, subject: MirInstruction, literal: HirPatternValue) -> Option<bool> {
        match literal {
            case PatternBool { value: pattern_flag }:
                match subject.kind {
                    case ConstBool { value: actual_flag }: return Some(actual_flag == pattern_flag)
                    else: return None
                }
            case PatternInteger { value: pattern_integer }:
                match subject.kind {
                    case ConstInt { value: actual_integer }:
                        if actual_integer.negative != pattern_integer.negative { return Some(false) }
                        let left: [u32] = actual_integer.magnitude.limbs
                        let right: [u32] = pattern_integer.magnitude.limbs
                        if left.length() != right.length() { return Some(false) }
                        let mut limb: usize = 0
                        while limb < left.length() {
                            if !self.spend() { return None }
                            if left⁅limb⁆ != right⁅limb⁆ { return Some(false) }
                            limb = limb + 1
                        }
                        return Some(true)
                    else: return None
                }
            else: return None
        }
    }

    micro transfer(mut self, mut frame: SourceFrame, target: MirBlockId) -> bool {
        let destination: Option<MirBlock> = self.block(frame.body, target)
        if destination.is_none() { return false }
        frame.current_block = destination.unwrap()
        frame.next = 0
        return true
    }

    # Walk only the taken path. Every instruction on it must be accounted for,
    # including calls whose result is unused. Use a work stack, not host recursion.
    micro evaluate(mut self, site: MirInstruction, inputs: HashMap<u32, MirInstruction>) -> Option<MirInstruction> {
        let mut stack: ArrayList<SourceFrame> = ArrayList::new(0)
        match self.enter(site, inputs) {
            case Some(entry): stack.push(entry)
            case None: return None
        }
        while stack.length() > 0 && self.spend() {
            let mut frame: SourceFrame = stack⁅stack.length() - 1⁆
            if frame.next < frame.current_block.instructions.length() {
                if !self.step(frame, stack) { return None }
                continue
            }
            match frame.current_block.terminator {
                case Return { value }:
                    let result: MirInstruction = match frame.values.get(value) {
                        case Some(found): found
                        case None: return None
                    }
                    if result.ty.value != frame.body.return_type.value { return None }
                    stack.truncate(stack.length() - 1)
                    if stack.length() == 0 { return Some(result) }
                    let mut parent: SourceFrame = stack⁅stack.length() - 1⁆
                    let call: MirInstruction = parent.current_block.instructions⁅parent.next - 1⁆
                    parent.values.insert(call.result, result)
                    continue
                case Jump { target }:
                    if !self.transfer(frame, target) { return None }
                case LiteralBranch { value: subject_id, literal, then_target, else_target }:
                    let subject: MirInstruction = match frame.values.get(subject_id) {
                        case Some(known): known
                        case None: return None
                    }
                    let matched: bool = match self.matches_literal(subject, literal) {
                        case Some(answer): answer
                        case None: return None
                    }
                    let destination: MirBlockId = if matched { then_target } else { else_target }
                    if !self.transfer(frame, destination) { return None }
                case CondBranch { condition, then_target, else_target }:
                    let test: MirInstruction = match frame.values.get(condition) {
                        case Some(known): known
                        case None: return None
                    }
                    match test.kind {
                        case ConstBool { value }:
                            let chosen: MirBlockId = if value { then_target } else { else_target }
                            if !self.transfer(frame, chosen) { return None }
                        else: return None
                    }
                else: return None
            }
        }
        return None
    }

    # Only same-block definitions supply arguments at the rewrite site. Never
    # infer that a value in a sibling block dominates this call.
    micro reduce_block(mut self, original: MirBlock) -> MirBlock {
        let mut known: HashMap<u32, MirInstruction> = HashMap::new(0)
        let mut output: ArrayList<MirInstruction> = ArrayList::new(original.instructions.length())
        let mut i: usize = 0
        while i < original.instructions.length() {
            let mut op: MirInstruction = original.instructions⁅i⁆
            if self.remaining > 0 {
                match op.kind {
                    case InvokeDirect { declaration, arguments }:
                        let answer: Option<MirInstruction> = self.evaluate(op, known)
                        if answer.is_some() { op.kind = answer.unwrap().kind }
                    else: ()
                }
                if copyable_constant(self.table, op) { known.insert(op.result, op) }
            }
            output.push(op)
            i = i + 1
        }
        let mut block: MirBlock = original
        block.instructions = output.to_array()
        return block
    }
}
