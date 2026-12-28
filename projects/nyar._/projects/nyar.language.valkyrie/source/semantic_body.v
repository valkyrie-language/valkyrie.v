namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.hir.{DeclarationId, HirPatternValue};
using nyar.analysis.integer.{ExactInteger};
using std.collection.{HashMap, ArrayList};
using std.types.{Some, None, Result, Fine, Fail};

# Only definitions reached from the entry are numbered. Successor order is
# semantic, unlike block storage order, local slots and SSA result numbers.
class BodyNumbering {
    blocks: HashMap<u32, usize>
    order: ArrayList<MirBlockId>
    results: HashMap<u32, usize>
    locals: HashMap<usize, usize>
    next_local: usize
}

imply BodyNumbering {
    micro visit(mut self, id: MirBlockId) -> unit {
        if self.blocks.get(id.index).is_none() {
            self.blocks.insert(id.index, self.order.length())
            self.order.push(id)
        }
    }

    micro local(mut self, mut out: SemanticEncoding, slot: usize) -> unit {
        match self.locals.get(slot) {
            case Some(index): out.number(index)
            case None:
                out.number(self.next_local)
                self.locals.insert(slot, self.next_local)
                self.next_local = self.next_local + 1
        }
    }

    micro operand(self, mut out: SemanticEncoding, value: u32) -> unit {
        match self.results.get(value) {
            case Some(index): out.number(index)
            case None: out.valid = false
        }
    }

    micro operands(self, mut out: SemanticEncoding, values: [u32]) -> unit {
        out.number(values.length())
        let mut i: usize = 0
        while i < values.length() {
            self.operand(out, values⁅i⁆)
            i = i + 1
        }
    }
}

structure BodyEvidence {
    digest: utf8
    calls: [DeclarationId]
}

private micro evidence_integer(mut out: SemanticEncoding, value: ExactInteger) -> unit {
    out.flag(value.negative)
    out.number(value.magnitude.limbs.length())
    let mut i: usize = 0
    while i < value.magnitude.limbs.length() {
        out.number(value.magnitude.limbs⁅i⁆ as usize)
        i = i + 1
    }
}

private micro evidence_callee(mut ids: SemanticIdentities, mut out: SemanticEncoding, mut calls: ArrayList<DeclarationId>, id: DeclarationId) -> unit {
    match ids.callable(id) {
        case Fine(key):
            out.atom(key)
            calls.push(id)
        case Fail(_): out.valid = false
    }
}

# Encode the verified subset consumed by this projection. New instruction
# forms must have a lossless encoding before they can participate in a receipt.
private micro evidence_instruction(mut ids: SemanticIdentities, mut slots: BodyNumbering, mut out: SemanticEncoding,
    mut calls: ArrayList<DeclarationId>, op: MirInstruction) -> unit {
    ids.encode_type(out, op.ty)
    match op.kind {
        case EnumVariant { variant }:
            out.atom("enum")
            ids.nominal(out, variant.declaration)
            out.number(variant.index as usize)
        case VariantConstruct { variant, field_ids, field_values }:
            out.atom("variant-construct")
            ids.nominal(out, variant.declaration)
            out.number(variant.index as usize)
            out.number(field_ids.length())
            let mut i: usize = 0
            while i < field_ids.length() {
                out.number(field_ids⁅i⁆.field as usize)
                i = i + 1
            }
            slots.operands(out, field_values)
        case VariantField { value, field }:
            out.atom("variant-field")
            slots.operand(out, value)
            ids.nominal(out, field.declaration)
            out.number(field.variant as usize)
            out.number(field.field as usize)
        case VariantTest { value, variant }:
            out.atom("variant-test")
            slots.operand(out, value)
            ids.nominal(out, variant.declaration)
            out.number(variant.index as usize)
        case ConstInt { value }:
            out.atom("integer")
            evidence_integer(out, value)
        case ConstChar { value }:
            out.atom("character")
            out.number(value as usize)
        case ConstBool { value }:
            out.atom("boolean")
            out.flag(value)
        case ConstString { value }:
            out.atom("string")
            out.atom(value)
        case ConstNullDataPointer:
            out.atom("null-data-pointer")
        case ConstUnit: out.atom("unit")
        case LoadLocal { local, ty }:
            out.atom("load")
            slots.local(out, local.index)
        case StoreLocal { local, value, ty }:
            out.atom("store")
            slots.local(out, local.index)
            slots.operand(out, value)
        case PointerLoad { pointer }:
            out.atom("pointer-load")
            slots.operand(out, pointer)
        case PointerStore { pointer, value }:
            out.atom("pointer-store")
            slots.operand(out, pointer)
            slots.operand(out, value)
        case Cast { value, ty }:
            out.atom("cast")
            slots.operand(out, value)
        case InvokeDirect { declaration, arguments }:
            out.atom("direct")
            evidence_callee(ids, out, calls, declaration)
            slots.operands(out, arguments)
        case Closure { declaration, captures }:
            out.atom("closure")
            evidence_callee(ids, out, calls, declaration)
            out.number(captures.length())
            let mut capture_index: usize = 0
            while capture_index < captures.length() {
                let capture: MirCapture = captures⁅capture_index⁆
                slots.local(out, capture.source.index)
                out.number(capture.field.index)
                out.flag(capture.shared)
                ids.encode_type(out, capture.ty)
                capture_index = capture_index + 1
            }
        case LoadCapture { field }:
            out.atom("capture-load")
            out.number(field.index)
        case StoreCapture { field, value }:
            out.atom("capture-store")
            out.number(field.index)
            slots.operand(out, value)
        case ArrayLiteral { elements }:
            out.atom("array-literal")
            slots.operands(out, elements)
        case InvokeValue { callee, arguments }:
            out.atom("indirect")
            slots.operand(out, callee)
            slots.operands(out, arguments)
        case TupleLiteral { elements }:
            out.atom("tuple")
            slots.operands(out, elements)
        case TupleField { object, index }:
            out.atom("tuple-field")
            slots.operand(out, object)
            out.number(index as usize)
        case StructNew { declaration, field_ids, field_values }:
            out.atom("record")
            ids.nominal(out, declaration)
            out.number(field_ids.length())
            let mut j: usize = 0
            while j < field_ids.length() {
                out.number(field_ids⁅j⁆.index as usize)
                j = j + 1
            }
            slots.operands(out, field_values)
        case FieldGet { object, field }:
            out.atom("field")
            slots.operand(out, object)
            ids.nominal(out, field.declaration)
            out.number(field.index as usize)
        case FieldReplace { object, field, value }:
            out.atom("field-replace")
            slots.operand(out, object)
            ids.nominal(out, field.declaration)
            out.number(field.index as usize)
            slots.operand(out, value)
        case FieldSet { object, field, value }:
            out.atom("field-store")
            slots.operand(out, object)
            ids.nominal(out, field.declaration)
            out.number(field.index as usize)
            slots.operand(out, value)
        else: out.valid = false
    }
}

private micro evidence_literal(mut out: SemanticEncoding, pattern: HirPatternValue) -> unit {
    match pattern {
        case PatternInteger { value }:
            out.atom("integer")
            evidence_integer(out, value)
        case PatternChar { value }:
            out.atom("character")
            out.number(value as usize)
        case PatternBool { value }:
            out.atom("boolean")
            out.flag(value)
        else: out.valid = false
    }
}

micro semantic_body(mut ids: SemanticIdentities, body: MirFunction) -> Result<BodyEvidence, utf8> {
    if body.entry_block.is_none() { return Fail("missing body") }
    let mut slots: BodyNumbering = BodyNumbering { blocks: HashMap::new(0), order: ArrayList::new(0),
        results: HashMap::new(0), locals: HashMap::new(0), next_local: 0 }
    let mut blocks: HashMap<u32, MirBlock> = HashMap::new(body.blocks.length())
    let mut i: usize = 0
    while i < body.blocks.length() {
        let block: MirBlock = body.blocks⁅i⁆
        if blocks.insert(block.id.index, block).is_some() { return Fail("ambiguous block") }
        i = i + 1
    }
    slots.visit(body.entry_block.unwrap())
    let mut next: usize = 0
    i = 0
    while i < slots.order.length() {
        let block: MirBlock = match blocks.get(slots.order⁅i⁆.index) {
            case Some(value): value
            case None: return Fail("missing projected block")
        }
        let mut j: usize = 0
        while j < block.instructions.length() {
            if slots.results.insert(block.instructions⁅j⁆.result, next).is_some() { return Fail("ambiguous definition") }
            next = next + 1
            j = j + 1
        }
        match block.terminator {
            case Jump { target }: slots.visit(target)
            case CondBranch { condition, then_target, else_target }:
                slots.visit(then_target)
                slots.visit(else_target)
            case LiteralBranch { value, literal, then_target, else_target }:
                slots.visit(then_target)
                slots.visit(else_target)
            case Return { value }: ()
            case Raise { value }: ()
            case ReturnVoid: ()
            case Unreachable: ()
            else: return Fail("unsupported control transfer")
        }
        i = i + 1
    }
    # A discarded join after returning arms may be disconnected. Only an
    # empty dead end can be omitted; a branch to one is encoded below.
    i = 0
    while i < body.blocks.length() {
        let block: MirBlock = body.blocks⁅i⁆
        if slots.blocks.get(block.id.index).is_none() {
            match block.terminator {
                case Unreachable: if block.instructions.length() != 0 { return Fail("unaccounted instructions") }
                else: return Fail("unaccounted projected block")
            }
        }
        i = i + 1
    }
    let mut calls: ArrayList<DeclarationId> = ArrayList::new(0)
    let mut out: SemanticEncoding = SemanticEncoding::new()
    out.atom("valkyrie.mir-body/v0")
    ids.encode_type(out, body.return_type)
    out.number(body.params.length())
    i = 0
    while i < body.params.length() {
        let parameter: MirParam = body.params⁅i⁆
        slots.local(out, parameter.local.index)
        ids.encode_type(out, parameter.ty)
        out.flag(parameter.is_mutable)
        out.flag(parameter.is_self)
        i = i + 1
    }
    out.number(body.captures.length())
    i = 0
    while i < body.captures.length() {
        let capture: MirCapture = body.captures⁅i⁆
        slots.local(out, capture.local.index)
        out.number(capture.field.index)
        out.flag(capture.shared)
        ids.encode_type(out, capture.ty)
        i = i + 1
    }
    out.number(slots.order.length())
    i = 0
    while i < slots.order.length() {
        let block: MirBlock = blocks.get(slots.order⁅i⁆.index).unwrap()
        out.number(block.instructions.length())
        let mut j: usize = 0
        while j < block.instructions.length() {
            evidence_instruction(ids, slots, out, calls, block.instructions⁅j⁆)
            j = j + 1
        }
        match block.terminator {
            case Jump { target }:
                out.atom("jump")
                out.number(slots.blocks.get(target.index).unwrap())
            case CondBranch { condition, then_target, else_target }:
                out.atom("branch")
                slots.operand(out, condition)
                out.number(slots.blocks.get(then_target.index).unwrap())
                out.number(slots.blocks.get(else_target.index).unwrap())
            case LiteralBranch { value, literal, then_target, else_target }:
                out.atom("pattern")
                slots.operand(out, value)
                evidence_literal(out, literal)
                out.number(slots.blocks.get(then_target.index).unwrap())
                out.number(slots.blocks.get(else_target.index).unwrap())
            case Return { value }:
                out.atom("return")
                slots.operand(out, value)
            case Raise { value }:
                out.atom("raise")
                slots.operand(out, value)
            case ReturnVoid: out.atom("return-void")
            case Unreachable: out.atom("unreachable")
            else: return Fail("unsupported terminator")
        }
        i = i + 1
    }
    match out.digest() {
        case Fine(value): return Fine(BodyEvidence { digest: value, calls: calls.to_array() })
        case Fail(error): return Fail(error)
    }
}
