namespace nyar.language.valkyrie.mir;

using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;

using std.collection.{ArrayList};
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

imply MirLowerer {
    micro lower_expr(mut self, expr_id: i32) -> u32 {
        if expr_id < 0 || expr_id as usize >= self._hir.expressions.length() {
            self.fail_code("valkyrie.mir.unknown_expr", [])
            return 0
        }
        let expr: HirExpr = self._hir.expressions⁅expr_id as usize⁆
        let span: ValkyrieSpan = expr.span
        let expr_type: utf8 = expr.ty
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
            case Name { path }:
                return self.emit(LoadLocal { name: path, ty: expr_type }, expr_type, span)
            case Unary { op, operand }:
                let value: u32 = self.lower_expr(operand)
                if self._failed {
                    return 0
                }
                return self.emit(Unary { op: op, operand: value }, expr_type, span)
            case Binary { op, left, right }:
                let left_value: u32 = self.lower_expr(left)
                if self._failed {
                    return 0
                }
                let right_value: u32 = self.lower_expr(right)
                if self._failed {
                    return 0
                }
                return self.emit(Binary { op: op, left: left_value, right: right_value }, expr_type, span)
            case Call { symbol, callee_text, arguments, declaration }:
                let mut argument_values: [u32] = []
                let mut index: usize = 0
                while index < arguments.length() && !self._failed {
                    let arg_value: u32 = self.lower_expr(arguments⁅index⁆)
                    argument_values = mir_push_item(argument_values, arg_value)
                    index = index + 1
                }
                if self._failed {
                    return 0
                }
                return self.emit(Call { symbol: symbol, arguments: argument_values, return_type: expr_type }, expr_type, span)
            case Field { object, field }:
                let object_value: u32 = self.lower_expr(object)
                if self._failed {
                    return 0
                }
                return self.emit(FieldGet { object: object_value, field: field }, expr_type, span)
            case Deref { value, mutable }:
                let pointer_value: u32 = self.lower_expr(value)
                if self._failed {
                    return 0
                }
                return self.emit(PointerLoad { pointer: pointer_value }, expr_type, span)
            case Index { object, index, cardinal }:
                let object_value: u32 = self.lower_expr(object)
                if self._failed {
                    return 0
                }
                let index_value: u32 = self.lower_expr(index)
                if self._failed {
                    return 0
                }
                return self.emit(ArrayGet { object: object_value, index: index_value, cardinal: cardinal }, expr_type, span)
            case Cast { value, ty }:
                let inner: u32 = self.lower_expr(value)
                if self._failed {
                    return 0
                }
                return self.emit(Cast { value: inner, ty: ty }, expr_type, span)
            case StructLiteral { type_name, field_names, field_values }:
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
                let resolved_type_name: utf8 = if type_name == "Self" { self._current_owner_type } else { type_name }
                return self.emit(StructNew {
                    type_name: resolved_type_name,
                    field_names: field_names,
                    field_values: values
                }, expr_type, span)
            case Block { block }:
                return self.lower_block_value(block, expr_type)
            case If { condition, then_block, has_else, else_block }:
                return self.lower_if_expression(expr_id, condition, then_block, has_else, else_block, expr_type, span)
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
            case Lambda { function_name }:
                return self.emit(Closure { function_name: function_name }, expr_type, span)
            case EnumVariant { type_name, variant }:
                let resolved_variant_type: utf8 = if type_name == "Self" { self._current_owner_type } else { type_name }
                return self.emit(EnumVariant { type_name: resolved_variant_type, variant: variant }, expr_type, span)
            case VariantConstruct { type_name, variant, field_names, field_values }:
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
                let resolved_type_name: utf8 = if type_name == "Self" { self._current_owner_type } else { type_name }
                return self.emit(VariantConstruct {
                    type_name: resolved_type_name,
                    variant: variant,
                    field_names: field_names,
                    field_values: values
                }, expr_type, span)
            case Match { scrutinee, arms }:
                return self.lower_match_expression(expr_id, scrutinee, arms, expr_type, span)
            case Missing:
                self.fail_code("valkyrie.mir.missing_expr", [])
                return 0
        }
    }

    micro lower_if_expression(mut self, expr_id: i32, condition: i32, then_block: i32, has_else: bool, else_block: i32, expr_type: utf8, span: ValkyrieSpan) -> u32 {
        let condition_value: u32 = self.lower_expr(condition)
        if self._failed {
            return 0
        }
        let temp_name: utf8 = "$if_result_{expr_id}"
        let then_id: u32 = self.alloc_block()
        let else_id: u32 = self.alloc_block()
        let join_id: u32 = self.alloc_block()
        self.close_block(CondBranch { condition: condition_value, then_target: then_id, else_target: else_id }, span)

        self.open_block(then_id, "if_then")
        let then_value: u32 = self.lower_block_value(then_block, expr_type)
        if !self._failed && !self._terminated {
            let stored: u32 = self.emit(StoreLocal { name: temp_name, value: then_value, ty: expr_type }, expr_type, span)
            self.close_block(Jump { target: join_id }, span)
        }

        self.open_block(else_id, "if_else")
        let mut else_value: u32 = 0
        if has_else && else_block >= 0 {
            else_value = self.lower_block_value(else_block, expr_type)
        }
        else {
            else_value = self.emit(ConstNull, expr_type, span)
        }
        if !self._failed && !self._terminated {
            let stored: u32 = self.emit(StoreLocal { name: temp_name, value: else_value, ty: expr_type }, expr_type, span)
            self.close_block(Jump { target: join_id }, span)
        }

        self.open_block(join_id, "if_join")
        return self.emit(LoadLocal { name: temp_name, ty: expr_type }, expr_type, span)
    }

    # match 表达式：顺序测试每个分支，命中后把分支结果写入临时局部并跳到汇合块。
    micro lower_match_expression(mut self, expr_id: i32, scrutinee: i32, arms: [i32], expr_type: utf8, span: ValkyrieSpan) -> u32 {
        let scrutinee_value: u32 = self.lower_expr(scrutinee)
        if self._failed {
            return 0
        }
        let temp_name: utf8 = "$match_result_{expr_id}"
        let join_id: u32 = self.alloc_block()
        let mut index: usize = 0
        while index < arms.length() && !self._failed {
            let arm_id: i32 = arms⁅index⁆
            if arm_id < 0 || arm_id as usize >= self._hir.match_arms.length() {
                self.fail_code("valkyrie.mir.unknown_match_arm", [])
                return 0
            }
            let arm: HirMatchArm = self._hir.match_arms⁅arm_id as usize⁆
            let body_id: u32 = self.alloc_block()
            let next_id: u32 = self.alloc_block()
            let mut pattern_index: i32 = arm.pattern
            if pattern_index < 0 || pattern_index as usize >= self._hir.match_patterns.length() {
                pattern_index = -1
            }
            if pattern_index < 0 {
                self.close_block(Jump { target: body_id }, span)
            }
            else {
                let pattern: HirMatchPattern = self._hir.match_patterns⁅pattern_index as usize⁆
                if hir_pattern_is_literal(pattern) {
                    let literal_type: utf8 = if pattern.type_name.length() > 0 {
                        pattern.type_name
                    }
                    else {
                        self.hir_expr_type(scrutinee)
                    }
                    let literal_value: u32 = self.lower_literal_pattern(pattern.text, literal_type, span)
                    if self._failed {
                        return 0
                    }
                    let test: u32 = self.emit(Binary { op: Equal, left: scrutinee_value, right: literal_value }, "bool", span)
                    self.close_block(CondBranch { condition: test, then_target: body_id, else_target: next_id }, span)
                }
                else {
                    let test: u32 = self.emit(VariantTest {
                        value: scrutinee_value,
                        type_name: pattern.type_name,
                        variant: pattern.text
                    }, "bool", span)
                    self.close_block(CondBranch { condition: test, then_target: body_id, else_target: next_id }, span)
                }
            }

            self.open_block(body_id, "match_arm")
            if pattern_index >= 0 {
                let pattern: HirMatchPattern = self._hir.match_patterns⁅pattern_index as usize⁆
                if !hir_pattern_is_literal(pattern) {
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
                let eval_id: u32 = self.alloc_block()
                self.close_block(CondBranch { condition: guard_value, then_target: eval_id, else_target: next_id }, span)
                self.open_block(eval_id, "match_guard")
            }
            let body_value: u32 = self.lower_expr(arm.body)
            if self._failed {
                return 0
            }
            if !self._terminated {
                let stored: u32 = self.emit(StoreLocal { name: temp_name, value: body_value, ty: expr_type }, expr_type, span)
                self.close_block(Jump { target: join_id }, span)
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
        self.open_block(join_id, "match_join")
        return self.emit(LoadLocal { name: temp_name, ty: expr_type }, expr_type, span)
    }

    micro bind_match_pattern_fields(mut self, scrutinee_value: u32, pattern: HirMatchPattern, span: ValkyrieSpan) -> unit {
        let mut index: usize = 0
        while index < pattern.bindings.length() && !self._failed {
            let mut field_name: utf8 = ""
            if index < pattern.binding_fields.length() && pattern.binding_fields⁅index⁆.length() > 0 {
                field_name = pattern.binding_fields⁅index⁆
            }
            if field_name.length() == 0 {
                # 位置绑定按声明字段顺序取源字段名，不能用绑定变量名充当字段名。
                let mut unite_index: usize = 0
                while unite_index < self._hir.unites.length() && field_name.length() == 0 {
                    let item: HirUnite = self._hir.unites⁅unite_index⁆
                    if item.name == pattern.type_name || valkyrie_namespace_path_equal(item.namespace_name ++ "." ++ item.name, pattern.type_name) {
                        let mut variant_index: usize = 0
                        while variant_index < item.variants.length() && field_name.length() == 0 {
                            let variant: HirVariant = item.variants⁅variant_index⁆
                            if variant.name == pattern.text && index < variant.fields.length() {
                                field_name = variant.fields⁅index⁆.name
                            }
                            variant_index = variant_index + 1
                        }
                    }
                    unite_index = unite_index + 1
                }
            }
            if field_name.length() == 0 {
                field_name = pattern.bindings⁅index⁆
            }
            let field_ty: utf8 = if index < pattern.binding_types.length() {
                pattern.binding_types⁅index⁆
            }
            else {
                "unit"
            }
            let field_value: u32 = self.emit(VariantField {
                value: scrutinee_value,
                type_name: pattern.type_name,
                variant: pattern.text,
                field: field_name
            }, field_ty, span)
            let stored: u32 = self.emit(StoreLocal {
                name: pattern.bindings⁅index⁆,
                value: field_value,
                ty: field_ty
            }, field_ty, span)
            index = index + 1
        }
    }

    micro lower_literal_pattern(mut self, text: utf8, ty: utf8, span: ValkyrieSpan) -> u32 {
        if text.length() == 0 {
            return self.emit(ConstNull, ty, span)
        }
        if valkyrie_text_encoding_for_key(ty).length() > 0 {
            return self.emit(ConstString { value: text }, ty, span)
        }
        if valkyrie_type_is_char(ty) {
            return self.emit(ConstChar { value: text }, ty, span)
        }
        let dot_index: i32 = valkyrie_last_separator_index(text)
        if dot_index >= 0 || text.ends_with("f32") || text.ends_with("f64") {
            return self.emit(ConstFloat { value: text }, ty, span)
        }
        return self.emit(ConstInt { value: text }, ty, span)
    }
}

micro mir_compound_operator(op: ValkyrieAssignOperator) -> ValkyrieBinaryOperator {
    match op {
        case AddAssign:
            return Add
        case SubtractAssign:
            return Subtract
        case MultiplyAssign:
            return Multiply
        case DivideAssign:
            return Divide
        case RemainderAssign:
            return Remainder
        case Assign:
            return Add
    }
}

micro mir_drop_last_u32(items: [u32]) -> [u32] {
    if items.length() == 0 {
        return []
    }
    let mut result: ArrayList<u32> = ArrayList::new(items.length())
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

micro mir_lower_hir_module(hir: HirModule) -> MirLowerOutcome {
    let mut lowerer: MirLowerer = MirLowerer::new(hir)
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
    # 对每个函数执行结构验证与目标块验证
    let mut function_index: usize = 0
    while function_index < module.functions.length() {
        let f: MirFunction = module.functions⁅function_index⁆
        if f.blocks.length() == 0 as usize {
            function_index = function_index + 1
            continue
        }
        let value_failure: MirVerifyFailure = mir_verify_function(f)
        if value_failure.code.length() > 0 {
            return MirLowerOutcome {
                module: module,
                ok: false,
                error_code: value_failure.code,
                error_arguments: value_failure.arguments,
                error_span: ValkyrieSpan { start: 0, stop: 0 }
            }
        }
        let target_failure: MirVerifyFailure = mir_verify_targets(f)
        if target_failure.code.length() > 0 {
            return MirLowerOutcome {
                module: module,
                ok: false,
                error_code: target_failure.code,
                error_arguments: target_failure.arguments,
                error_span: ValkyrieSpan { start: 0, stop: 0 }
            }
        }
        function_index = function_index + 1
    }
    return MirLowerOutcome {
        module: module,
        ok: true,
        error_code: "",
        error_arguments: [],
        error_span: ValkyrieSpan { start: 0, stop: 0 }
    }
}
