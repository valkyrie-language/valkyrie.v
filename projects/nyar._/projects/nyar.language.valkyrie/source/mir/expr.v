namespace nyar.language.valkyrie.mir;

using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;

using std.collection.{ArrayList};
using std.types.{Option, Some, None};
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;

structure MirValueJoin {
    destination: MirBlockId
    local: LocalId
}

imply MirLowerer {
    micro lower_invocation_arguments(mut self, arguments: [i32]) -> [u32] {
        let mut lowered: ArrayList<u32> = ArrayList::new(arguments.length())
        let mut index: usize = 0
        while index < arguments.length() && !self._failed {
            lowered.push(self.lower_expr(arguments⁅index⁆))
            index = index + 1
        }
        return lowered.to_array()
    }

    micro lower_expr(mut self, expr_id: i32) -> u32 {
        if expr_id < 0 || expr_id as usize >= self._hir.expressions.length() {
            self.fail_code("valkyrie.mir.unknown_expr", [])
            return 0
        }
        let expr: HirExpr = self._hir.expressions⁅expr_id as usize⁆
        let span: ValkyrieSpan = expr.span
        let expr_type: TypeId = self.lower_type(expr.ty)
        match expr.kind {
            case IntegerLiteral { value }:
                return self.emit(ConstInt { value: value }, expr_type, span)
            case FloatLiteral { value }:
                return self.emit(ConstFloat { value: value }, expr_type, span)
            case StringLiteral { value }:
                return self.emit(ConstString { value: value }, expr_type, span)
            case CharLiteral { value }:
                return self.emit(ConstChar { value: value }, expr_type, span)
            case BoolLiteral { value }:
                return self.emit(ConstBool { value: value }, expr_type, span)
            case UnitLiteral:
                return self.emit(ConstUnit, expr_type, span)
            case NullLiteral:
                return self.emit(ConstNull, expr_type, span)
            case NullDataPointer:
                return self.emit(ConstNullDataPointer, expr_type, span)
            case CaptureField { field }:
                return self.emit(LoadCapture { field: field }, expr_type, span)
            case Local { local }:
                return self.emit(LoadLocal { local: local, ty: expr_type }, expr_type, span)
            case InvokeDirect { declaration, arguments }:
                let lowered: [u32] = self.lower_invocation_arguments(arguments)
                if self._failed { return 0 }
                return self.emit(InvokeDirect { declaration: declaration, arguments: lowered }, expr_type, span)
            case MessageReference { key, arguments }:
                let lowered: [u32] = self.lower_invocation_arguments(arguments)
                if self._failed { return 0 }
                return self.emit(MessageReference { key: key, arguments: lowered }, expr_type, span)
            case InvokeValue { callee, arguments }:
                let callee_value: u32 = self.lower_expr(callee)
                if self._failed {
                    return 0
                }
                let lowered: [u32] = self.lower_invocation_arguments(arguments)
                if self._failed { return 0 }
                return self.emit(InvokeValue { callee: callee_value, arguments: lowered }, expr_type, span)
            case Field { object, field }:
                let object_value: u32 = self.lower_expr(object)
                if self._failed {
                    return 0
                }
                return self.emit(FieldGet { object: object_value, field: field }, expr_type, span)
            case TupleField { object, index }:
                let object_value: u32 = self.lower_expr(object)
                if self._failed {
                    return 0
                }
                return self.emit(TupleField { object: object_value, index: index }, expr_type, span)
            case Deref { value, mutable }:
                let pointer_value: u32 = self.lower_expr(value)
                if self._failed {
                    return 0
                }
                return self.emit(PointerLoad { pointer: pointer_value }, expr_type, span)
            case Cast { value, ty }:
                let inner: u32 = self.lower_expr(value)
                if self._failed {
                    return 0
                }
                return self.emit(Cast { value: inner, ty: self.lower_type(ty) }, expr_type, span)
            case StructLiteral { declaration, field_ids, field_values }:
                let mut values: [u32] = []
                let mut index: usize = 0
                while index < field_values.length() && !self._failed {
                    let item_value: u32 = self.lower_expr(field_values⁅index⁆)
                    values = mir_push_item(values, item_value)
                    index = index + 1
                }
                if self._failed {
                    return 0
                }
                return self.emit(StructNew {
                    declaration: declaration,
                    field_ids: field_ids,
                    field_values: values
                }, expr_type, span)
            case Block { block }:
                return self.lower_block_value(block, expr_type)
            case If { condition, then_block, has_else, else_block }:
                return self.lower_if_expression(condition, then_block, has_else, else_block, expr_type, span)
            case ArrayLiteral { elements }:
                let mut values_builder: ArrayList<u32> = ArrayList::new(elements.length())
                let mut element_index: usize = 0
                while element_index < elements.length() && !self._failed {
                    let element_value: u32 = self.lower_expr(elements⁅element_index⁆)
                    values_builder.push(element_value)
                    element_index = element_index + 1
                }
                if self._failed {
                    return 0
                }
                return self.emit(ArrayLiteral { elements: values_builder.to_array() }, expr_type, span)
            case TupleLiteral { elements }:
                let mut tuple_values: [u32] = []
                let mut tuple_index: usize = 0
                while tuple_index < elements.length() && !self._failed {
                    let element_value: u32 = self.lower_expr(elements⁅tuple_index⁆)
                    tuple_values = mir_push_item(tuple_values, element_value)
                    tuple_index = tuple_index + 1
                }
                if self._failed {
                    return 0
                }
                return self.emit(TupleLiteral { elements: tuple_values }, expr_type, span)
            case CallableReference { declaration, captures }:
                let environment: [MirCapture] = self.lower_captures(captures)
                return self.emit(Closure { declaration: declaration, captures: environment }, expr_type, span)
            case FlagRead { member }:
                return self.emit(LoadFlag { member: member }, expr_type, span)
            case EnumVariant { variant }:
                return self.emit(EnumVariant { variant: variant }, expr_type, span)
            case VariantConstruct { variant, field_ids, field_values }:
                let mut values: [u32] = []
                let mut value_index: usize = 0
                while value_index < field_values.length() && !self._failed {
                    let item_value: u32 = self.lower_expr(field_values⁅value_index⁆)
                    values = mir_push_item(values, item_value)
                    value_index = value_index + 1
                }
                if self._failed {
                    return 0
                }
                return self.emit(VariantConstruct {
                    variant: variant,
                    field_ids: field_ids,
                    field_values: values
                }, expr_type, span)
            case Match { scrutinee, arms }:
                return self.lower_match_expression(scrutinee, arms, Some(expr_type), span)
            case Missing:
                self.fail_code("valkyrie.mir.missing_expr", [DiagnosticArgument { name: "expr_id", value: "{expr_id}" }, DiagnosticArgument { name: "start", value: "{span.start}" }, DiagnosticArgument { name: "stop", value: "{span.stop}" }])
                return 0
        }
    }

    # 只有真实落入汇合点的分支才有结果值。已终止的分支没有后继，也不分配结果槽。
    micro join_branch(mut self, join: Option<MirValueJoin>, value: u32, ty: TypeId, span: ValkyrieSpan) -> Option<MirValueJoin> {
        if self._failed || self._terminated { return join }
        let merge: MirValueJoin = match join {
            case Some(existing): existing
            case None: MirValueJoin { destination: self.alloc_block(), local: self.temporary() }
        }
        let stored: u32 = self.emit(StoreLocal { local: merge.local, value: value, ty: ty }, ty, span)
        let destination: MirBlockId = merge.destination
        self.close_block(Jump { target: destination }, span)
        return Some(merge)
    }

    micro open_value_join(mut self, join: Option<MirValueJoin>, label: utf8, ty: TypeId, span: ValkyrieSpan) -> u32 {
        if self._failed || join.is_none() { return 0 }
        let merge: MirValueJoin = join.unwrap()
        let destination: MirBlockId = merge.destination
        self.open_block(destination, label)
        return self.emit(LoadLocal { local: merge.local, ty: ty }, ty, span)
    }

    micro lower_if_expression(mut self, condition: i32, then_block: i32, has_else: bool, else_block: i32, expr_type: TypeId, span: ValkyrieSpan) -> u32 {
        let condition_value: u32 = self.lower_expr(condition)
        if self._failed || self._terminated {
            return 0
        }
        let mut join: Option<MirValueJoin> = None
        let then_id: MirBlockId = self.alloc_block()
        let else_id: MirBlockId = self.alloc_block()
        self.close_block(CondBranch { condition: condition_value, then_target: then_id, else_target: else_id }, span)

        self.open_block(then_id, "if_then")
        let then_value: u32 = self.lower_block_value(then_block, expr_type)
        join = self.join_branch(join, then_value, expr_type, span)

        self.open_block(else_id, "if_else")
        let mut else_value: u32 = 0
        if has_else && else_block >= 0 {
            else_value = self.lower_block_value(else_block, expr_type)
        }
        else {
            else_value = self.emit(ConstNull, expr_type, span)
        }
        join = self.join_branch(join, else_value, expr_type, span)
        return self.open_value_join(join, "if_join", expr_type, span)
    }

    # A statement join needs only a successor. Only a value use owns a result slot.
    micro lower_match_expression(mut self, scrutinee: i32, arms: [i32], result: Option<TypeId>, span: ValkyrieSpan) -> u32 {
        let scrutinee_value: u32 = self.lower_expr(scrutinee)
        if self._failed || self._terminated {
            return 0
        }
        let mut join: Option<MirValueJoin> = None
        let mut continuation: Option<MirBlockId> = None
        let mut index: usize = 0
        while index < arms.length() && !self._failed {
            let arm_id: i32 = arms⁅index⁆
            if arm_id < 0 || arm_id as usize >= self._hir.match_arms.length() {
                self.fail_code("valkyrie.mir.unknown_match_arm", [])
                return 0
            }
            let arm: HirMatchArm = self._hir.match_arms⁅arm_id as usize⁆
            let body_id: MirBlockId = self.alloc_block()
            let next_id: MirBlockId = self.alloc_block()
            let pattern_index: i32 = arm.pattern
            if pattern_index >= 0 && pattern_index as usize >= self._hir.match_patterns.length() {
                self.fail_code("valkyrie.mir.unknown_match_pattern", [])
                return 0
            }
            if pattern_index < 0 {
                self.close_block(Jump { target: body_id }, span)
            }
            else {
                let pattern: HirMatchPattern = self._hir.match_patterns⁅pattern_index as usize⁆
                if hir_pattern_is_literal(pattern) {
                    match pattern.literal {
                        case Some(bound):
                            self.close_block(LiteralBranch {
                                value: scrutinee_value, literal: bound, then_target: body_id, else_target: next_id
                            }, span)
                        case None:
                            self.fail_code("valkyrie.mir.unbound_literal_pattern", [])
                            return 0
                    }
                }
                else {
                    if hir_pattern_is_wildcard(pattern) {
                        self.close_block(Jump { target: body_id }, span)
                    }
                    else {
                        match pattern.variant {
                            case Some(bound):
                                let bool_type: TypeId = self.lower_type(bound.condition_type)
                                let test: u32 = self.emit(VariantTest {
                                    value: scrutinee_value,
                                    variant: bound.variant
                                }, bool_type, span)
                                self.close_block(CondBranch { condition: test, then_target: body_id, else_target: next_id }, span)
                            case None:
                                self.fail_code("valkyrie.mir.missing_variant", [
                                    DiagnosticArgument { name: "pattern", value: pattern.text },
                                    DiagnosticArgument { name: "span", value: "{span.start}" }
                                ])
                                return 0
                        }
                    }
                }
            }

            self.open_block(body_id, "match_arm")
            if pattern_index >= 0 {
                let pattern: HirMatchPattern = self._hir.match_patterns⁅pattern_index as usize⁆
                if !hir_pattern_is_literal(pattern) && !hir_pattern_is_wildcard(pattern) {
                    self.bind_match_pattern_fields(scrutinee_value, pattern, span)
                }
            }
            if self._failed {
                return 0
            }
            if arm.guard >= 0 {
                let guard_value: u32 = self.lower_expr(arm.guard)
                if self._failed {
                    return 0
                }
                let eval_id: MirBlockId = self.alloc_block()
                self.close_block(CondBranch { condition: guard_value, then_target: eval_id, else_target: next_id }, span)
                self.open_block(eval_id, "match_guard")
            }
            match result {
                case Some(ty):
                    let body_value: u32 = self.lower_expr(arm.body)
                    if self._failed { return 0 }
                    join = self.join_branch(join, body_value, ty, span)
                case None:
                    self.lower_discarded_expr(arm.body)
                    if self._failed { return 0 }
                    if !self._terminated {
                        if continuation.is_none() { continuation = Some(self.alloc_block()) }
                        self.close_block(Jump { target: continuation.unwrap() }, span)
                    }
            }
            self.open_block(next_id, "match_next")
            index = index + 1
        }
        if self._failed {
            return 0
        }
        if !self._terminated {
            self.close_block(Unreachable, span)
        }
        if result.is_some() { return self.open_value_join(join, "match_join", result.unwrap(), span) }
        if continuation.is_some() { self.open_block(continuation.unwrap(), "match_join") }
        return 0
    }

    micro bind_match_pattern_fields(mut self, scrutinee_value: u32, pattern: HirMatchPattern, span: ValkyrieSpan) -> unit {
        let mut index: usize = 0
        while index < pattern.bindings.length() && !self._failed {
            let binding: HirPatternBinding = pattern.bindings⁅index⁆
            let field_id: VariantFieldId = binding.field
            if pattern.variant.is_none() || pattern.variant.unwrap().variant.declaration.value != field_id.declaration.value
                || pattern.variant.unwrap().variant.index != field_id.variant {
                self.fail_code("valkyrie.mir.variant_field_owner_invalid", [])
                return
            }
            let field_ty: TypeId = self.lower_type(binding.ty)
            let field_value: u32 = self.emit(VariantField {
                value: scrutinee_value,
                field: field_id
            }, field_ty, span)
            let stored: u32 = self.emit(StoreLocal {
                local: binding.local,
                value: field_value,
                ty: field_ty
            }, field_ty, span)
            index = index + 1
        }
    }
}


micro mir_drop_last_block(items: [MirBlockId]) -> [MirBlockId] {
    if items.length() == 0 {
        return []
    }
    let mut result: ArrayList<MirBlockId> = ArrayList::new(items.length())
    let mut index: usize = 0
    while index + 1 < items.length() {
        result.push(items⁅index⁆)
        index = index + 1
    }
    return result.to_array()
}

# HIR 模块 → 私有 MIR 模块。返回结果同时给出首个 lowering 失败的稳定错误码与结构化参数。
structure MirLowerOutcome {
    module: MirModule
    ok: bool
    error_code: utf8
    error_arguments: [DiagnosticArgument]
    error_span: ValkyrieSpan
}

micro mir_lower_hir_module(hir: HirModule, destination: TypeTable) -> MirLowerOutcome {
    let mut lowerer: MirLowerer = MirLowerer::new(hir, destination)
    let module: MirModule = lowerer.lower_module()
    if lowerer.failed() {
        let span: ValkyrieSpan = if hir.functions.length() > 0 { hir.functions⁅0⁆.span } else { ValkyrieSpan { start: 0, stop: 0 } }
        return MirLowerOutcome {
            module: module,
            ok: false,
            error_code: lowerer.error_code(),
            error_arguments: lowerer.error_arguments(),
            error_span: span
        }
    }
    return MirLowerOutcome {
        module: module,
        ok: true,
        error_code: "",
        error_arguments: [],
        error_span: ValkyrieSpan { start: 0, stop: 0 }
    }
}
