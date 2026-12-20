namespace nyar.language.valkyrie;

using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

imply ValkyrieAnalyzer {
    micro check_statement(mut self, stmt_id: i32) -> unit {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        if stmt_id < 0 || stmt_id as usize >= module.statements.length() {
            self.fail_at("typecheck", "VAL_TYPECHECK_STATEMENT", "未知语句", self._current_module, ValkyrieSpan { start: 0, stop: 0 })
            return
        }
        let stmt: ValkyrieStatement = module.statements⁅stmt_id as usize⁆
        match stmt.kind {
            case Let { is_mutable, name, ty, has_type, has_init, init }:
                let mut declared: utf8 = valkyrie_trim_type_text(ty)
                if has_type {
                    if !self.type_is_known(declared) {
                        self.fail_at("typecheck", "VAL_TYPECHECK_UNKNOWN_TYPE",
                            "未知类型标注：" ++ declared, self._current_module, stmt.span)
                        return
                    }
                }
                let mut init_type: utf8 = "unit"
                if has_init && init >= 0 {
                    init_type = self.check_expr(init)
                    if self._failed {
                        return
                    }
                }
                if !has_type {
                    declared = init_type
                }
                else if has_init {
                    let compatible: bool = self.types_compatible(declared, init_type, init)
                    if !compatible {
                        self.fail_at("typecheck", "VAL_TYPECHECK_ASSIGN",
                            "初始化类型不匹配：期望 " ++ declared ++ "，实际 " ++ init_type,
                            self._current_module, stmt.span)
                        return
                    }
                    if valkyrie_is_numeric_type(declared) && init_type == "i64" && self.ast_expr_is_unsuffixed_integer(init) {
                        self.set_expr_type(init, declared)
                    }
                    if declared.starts_with("[") && init_type == "[]" {
                        self.set_expr_type(init, declared)
                    }
                }
                self._current_locals = valkan_push(self._current_locals, ValkyrieLocal {
                    name: name,
                    ty: declared,
                    is_mutable: is_mutable
                })
            case Assign { target, op, value }:
                let target_type: utf8 = self.check_lvalue_type(target)
                if self._failed {
                    return
                }
                let value_type: utf8 = self.check_expr(value)
                if self._failed {
                    return
                }
                if op == "=" {
                    if !self.types_compatible(target_type, value_type, value) {
                        self.fail_at("typecheck", "VAL_TYPECHECK_ASSIGN",
                            "赋值类型不匹配：期望 " ++ target_type ++ "，实际 " ++ value_type,
                            self._current_module, stmt.span)
                        return
                    }
                    if valkyrie_is_numeric_type(target_type) && value_type == "i64" && self.ast_expr_is_unsuffixed_integer(value) {
                        self.set_expr_type(value, target_type)
                    }
                    if target_type.starts_with("[") && value_type == "[]" {
                        self.set_expr_type(value, target_type)
                    }
                }
                else {
                    if !valkyrie_is_numeric_type(target_type) {
                        self.fail_at("typecheck", "VAL_TYPECHECK_ASSIGN",
                            "复合赋值需要数值左值：" ++ target_type, self._current_module, stmt.span)
                        return
                    }
                    if !self.types_compatible(target_type, value_type, value) {
                        self.fail_at("typecheck", "VAL_TYPECHECK_ASSIGN",
                            "复合赋值类型不匹配：" ++ target_type ++ " 与 " ++ value_type,
                            self._current_module, stmt.span)
                        return
                    }
                }
            case Expr { expr }:
                let ignored: utf8 = self.check_expr(expr)
            case Return { has_value, value }:
                if has_value {
                    let value_type: utf8 = self.check_expr(value)
                    if self._failed {
                        return
                    }
                    if self._current_return_type == "unit" || self._current_return_type == "void" {
                        if value_type != "unit" && value_type != "void" {
                            self.fail_at("typecheck", "VAL_TYPECHECK_RETURN",
                                "unit 函数不能返回非 unit 值：实际 " ++ value_type, self._current_module, stmt.span)
                            return
                        }
                        self._current_has_return = true
                        return
                    }
                    if !self.types_compatible(self._current_return_type, value_type, value) {
                        self.fail_at("typecheck", "VAL_TYPECHECK_RETURN",
                            "返回值类型不匹配：期望 " ++ self._current_return_type ++ "，实际 " ++ value_type,
                            self._current_module, stmt.span)
                        return
                    }
                    if valkyrie_is_numeric_type(self._current_return_type) && value_type == "i64" && self.ast_expr_is_unsuffixed_integer(value) {
                        self.set_expr_type(value, self._current_return_type)
                    }
                    if self._current_return_type.starts_with("[") && value_type == "[]" {
                        self.set_expr_type(value, self._current_return_type)
                    }
                    self._current_has_return = true
                }
                else {
                    if self._current_return_type != "unit" && self._current_return_type != "void" {
                        self.fail_at("typecheck", "VAL_TYPECHECK_RETURN",
                            "非 unit 函数必须返回值：期望 " ++ self._current_return_type,
                            self._current_module, stmt.span)
                        return
                    }
                    self._current_has_return = true
                }
            case If { condition, then_block, has_else, else_block }:
                let condition_type: utf8 = self.check_expr(condition)
                if self._failed {
                    return
                }
                if condition_type != "bool" {
                    self.fail_at("typecheck", "VAL_TYPECHECK_CONDITION",
                        "if 条件必须是 bool，实际 " ++ condition_type, self._current_module, stmt.span)
                    return
                }
                let ignored_then: utf8 = self.check_block(then_block)
                if self._failed {
                    return
                }
                if has_else && else_block >= 0 {
                    let ignored_else: utf8 = self.check_block(else_block)
                }
            case While { condition, body }:
                let condition_type: utf8 = self.check_expr(condition)
                if self._failed {
                    return
                }
                if condition_type != "bool" {
                    self.fail_at("typecheck", "VAL_TYPECHECK_CONDITION",
                        "while 条件必须是 bool，实际 " ++ condition_type, self._current_module, stmt.span)
                    return
                }
                self._current_loop_depth = self._current_loop_depth + 1
                let ignored_body: utf8 = self.check_block(body)
                self._current_loop_depth = self._current_loop_depth - 1
            case Break:
                if self._current_loop_depth <= 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_BREAK", "break 位于循环之外", self._current_module, stmt.span)
                }
            case Continue:
                if self._current_loop_depth <= 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_CONTINUE", "continue 位于循环之外", self._current_module, stmt.span)
                }
            case NestedFunction { function_index }:
                ()
        }
    }

    micro check_lvalue_type(mut self, target_id: i32) -> utf8 {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        if target_id < 0 || target_id as usize >= module.expressions.length() {
            self.fail_at("typecheck", "VAL_TYPECHECK_ASSIGN", "赋值目标无效", self._current_module, ValkyrieSpan { start: 0, stop: 0 })
            return ""
        }
        let expr: ValkyrieExpression = module.expressions⁅target_id as usize⁆
        match expr.kind {
            case Name { path }:
                let local_index: i32 = self.find_local(path)
                if local_index < 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_UNDEFINED",
                        "未定义的局部变量：" ++ path, self._current_module, expr.span)
                    return ""
                }
                let local: ValkyrieLocal = self._current_locals⁅local_index as usize⁆
                if !local.is_mutable {
                    self.fail_at("typecheck", "VAL_TYPECHECK_IMMUTABLE",
                        "不可变绑定不能赋值：" ++ path, self._current_module, expr.span)
                    return ""
                }
                self.set_expr_type(target_id, local.ty)
                return local.ty
            case Field { object, field }:
                return self.check_expr(target_id)
            else:
                self.fail_at("typecheck", "VAL_TYPECHECK_ASSIGN", "赋值目标必须是局部变量或字段", self._current_module, expr.span)
                return ""
        }
    }

    micro types_compatible(self, expected: utf8, actual: utf8, expr_id: i32) -> bool {
        let exp_norm: utf8 = valkyrie_trim_type_text(expected)
        let act_norm: utf8 = valkyrie_trim_type_text(actual)
        if exp_norm == act_norm {
            return true
        }
        if (exp_norm == "utf8" && act_norm == "string") || (exp_norm == "string" && act_norm == "utf8") {
            return true
        }
        if (exp_norm == "unit" && act_norm == "void") || (exp_norm == "void" && act_norm == "unit") {
            return true
        }
        if valkyrie_is_numeric_type(exp_norm) && act_norm == "i64" && self.ast_expr_is_unsuffixed_integer(expr_id) {
            return true
        }
        if exp_norm.starts_with("[") && exp_norm.ends_with("]") && act_norm == "[]" {
            return true
        }
        return false
    }

    micro tuple_field_type(self, raw_type: utf8, field: utf8) -> utf8 {
        let ty: utf8 = valkyrie_trim_type_text(raw_type)
        if !ty.starts_with("(") || !ty.ends_with(")") || ty.length() < 3 {
            return ""
        }
        if field.length() == 0 {
            return ""
        }
        let digits: [utf8] = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"]
        let mut index: i32 = 0
        let mut cursor: usize = 0
        while cursor < field.length() {
            let ch: utf8 = field.slice(cursor, 1)
            let mut digit_value: i32 = -1
            let mut d_index: usize = 0
            while d_index < digits.length() {
                if digits⁅d_index⁆ == ch {
                    digit_value = d_index as i32
                }
                d_index = d_index + 1
            }
            if digit_value < 0 {
                return ""
            }
            index = index * 10 + digit_value
            cursor = cursor + 1
        }
        let inner: utf8 = ty.slice(1, ty.length() - 2)
        let parts: [utf8] = inner.split(",")
        if index as usize >= parts.length() {
            return ""
        }
        return parts⁅index as usize⁆.trim()
    }

    micro check_expr(mut self, expr_id: i32) -> utf8 {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        if expr_id < 0 || expr_id as usize >= module.expressions.length() {
            self.fail_at("typecheck", "VAL_TYPECHECK_EXPR", "未知表达式", self._current_module, ValkyrieSpan { start: 0, stop: 0 })
            return ""
        }
        let expr: ValkyrieExpression = module.expressions⁅expr_id as usize⁆
        match expr.kind {
            case IntegerLiteral { value }:
                let ty: utf8 = valkyrie_integer_literal_type(value)
                self.set_expr_type(expr_id, ty)
                return ty
            case FloatLiteral { value }:
                let ty: utf8 = if value.ends_with("f32") { "f32" } else { "f64" }
                self.set_expr_type(expr_id, ty)
                return ty
            case StringLiteral { value }:
                let ty: utf8 = "utf8"
                self.set_expr_type(expr_id, ty)
                return ty
            case BoolLiteral { value }:
                let ty: utf8 = "bool"
                self.set_expr_type(expr_id, ty)
                return ty
            case UnitLiteral:
                let unit_ty: utf8 = "unit"
                self.set_expr_type(expr_id, unit_ty)
                return unit_ty
            case NullLiteral:
                self.set_expr_type(expr_id, "null")
                return "null"
            case Name { path }:
                let local_index: i32 = self.find_local(path)
                if local_index >= 0 {
                    let ty: utf8 = self._current_locals⁅local_index as usize⁆.ty
                    self.set_expr_type(expr_id, ty)
                    return ty
                }
                self.fail_at("typecheck", "VAL_TYPECHECK_UNDEFINED",
                    "未定义的标识符：" ++ path, self._current_module, expr.span)
                return ""
            case Unary { op, operand }:
                let operand_type: utf8 = self.check_expr(operand)
                if self._failed {
                    return ""
                }
                if op == "-" {
                    if !valkyrie_is_numeric_type(operand_type) {
                        self.fail_at("typecheck", "VAL_TYPECHECK_UNARY",
                            "负号需要数值操作数，实际 " ++ operand_type, self._current_module, expr.span)
                        return ""
                    }
                    self.set_expr_type(expr_id, operand_type)
                    return operand_type
                }
                if op == "!" {
                    if operand_type != "bool" {
                        self.fail_at("typecheck", "VAL_TYPECHECK_UNARY",
                            "逻辑非需要 bool，实际 " ++ operand_type, self._current_module, expr.span)
                        return ""
                    }
                    self.set_expr_type(expr_id, "bool")
                    return "bool"
                }
                self.fail_at("typecheck", "VAL_TYPECHECK_UNARY", "不支持的一元运算：" ++ op, self._current_module, expr.span)
                return ""
            case Binary { op, left, right }:
                let left_type: utf8 = self.check_expr(left)
                if self._failed {
                    return ""
                }
                let right_type: utf8 = self.check_expr(right)
                if self._failed {
                    return ""
                }
                let result_type: utf8 = self.check_binary_type(op, left, left_type, right, right_type)
                self.set_expr_type(expr_id, result_type)
                return result_type
            case Call { callee, arguments }:
                return self.check_call(expr_id, callee, arguments)
            case Field { object, field }:
                let object_id: i32 = object
                if object_id >= 0 && object_id < module.expressions.length() as i32 {
                    let object_expr: ValkyrieExpression = module.expressions⁅object_id as usize⁆
                    match object_expr.kind {
                        case Name { path }:
                            if self.find_local(path) < 0 && self.enum_type_exists(path) {
                                if !self.enum_has_variant(path, field) {
                                    self.fail_at("typecheck", "VAL_TYPECHECK_ENUM_VARIANT",
                                        "枚举 " ++ valkyrie_type_last_segment(valkyrie_type_base(path)) ++ " 不存在变体 " ++ field,
                                        self._current_module, expr.span)
                                    return ""
                                }
                                let enum_type: utf8 = valkyrie_type_last_segment(valkyrie_type_base(path))
                                self.set_expr_type(expr_id, enum_type)
                                if expr_id >= 0 && expr_id < self._variant_types.length() as i32 {
                                    self._variant_types⁅expr_id as usize⁆ = enum_type
                                    self._variant_names⁅expr_id as usize⁆ = field
                                }
                                return enum_type
                            }
                        else:
                            ()
                    }
                }
                let object_type: utf8 = self.check_expr(object_id)
                if self._failed {
                    return ""
                }
                let mut field_type: utf8 = self.struct_field_type(object_type, field)
                if field_type.length() == 0 {
                    field_type = self.tuple_field_type(object_type, field)
                }
                if field_type.length() == 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_FIELD",
                        "类型 " ++ object_type ++ " 上不存在字段 " ++ field, self._current_module, expr.span)
                    return ""
                }
                self.set_expr_type(expr_id, field_type)
                return field_type
            case Index { object, index, cardinal }:
                let object_type: utf8 = self.check_expr(object)
                if self._failed {
                    return ""
                }
                let index_type: utf8 = self.check_expr(index)
                if self._failed {
                    return ""
                }
                if !valkyrie_is_integer_type(index_type) {
                    self.fail_at("typecheck", "VAL_TYPECHECK_INDEX",
                        "索引必须是整数，实际 " ++ index_type, self._current_module, expr.span)
                    return ""
                }
                let element_type: utf8 = self.index_result_type(object_type)
                if element_type.length() == 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_INDEX",
                        "类型不可索引：" ++ object_type, self._current_module, expr.span)
                    return ""
                }
                self.set_expr_type(expr_id, element_type)
                return element_type
            case Cast { value, ty }:
                let value_type: utf8 = self.check_expr(value)
                if self._failed {
                    return ""
                }
                let target_type: utf8 = valkyrie_trim_type_text(ty)
                if !self.type_is_known(target_type) {
                    self.fail_at("typecheck", "VAL_TYPECHECK_UNKNOWN_TYPE",
                        "未知转换目标类型：" ++ target_type, self._current_module, expr.span)
                    return ""
                }
                if !valkyrie_is_numeric_type(value_type) && !valkyrie_is_numeric_type(target_type) {
                    self.fail_at("typecheck", "VAL_TYPECHECK_CAST",
                        "不支持的类型转换：" ++ value_type ++ " as " ++ target_type, self._current_module, expr.span)
                    return ""
                }
                self.set_expr_type(expr_id, target_type)
                return target_type
            case StructLiteral { type_name, field_names, field_values }:
                return self.check_struct_literal(expr_id, type_name, field_names, field_values, expr.span)
            case ArrayLiteral { elements }:
                return self.check_array_literal(expr_id, elements, expr.span)
            case BlockExpr { block }:
                let block_type: utf8 = self.check_block(block)
                if self._failed {
                    return ""
                }
                self.set_expr_type(expr_id, block_type)
                return block_type
            case IfExpr { condition, then_block, has_else, else_block }:
                let condition_type: utf8 = self.check_expr(condition)
                if self._failed {
                    return ""
                }
                if condition_type != "bool" {
                    self.fail_at("typecheck", "VAL_TYPECHECK_CONDITION",
                        "if 表达式条件必须是 bool，实际 " ++ condition_type, self._current_module, expr.span)
                    return ""
                }
                let then_type: utf8 = self.check_block(then_block)
                if self._failed {
                    return ""
                }
                if !has_else || else_block < 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_IF_EXPR",
                        "if 表达式缺少 else 分支", self._current_module, expr.span)
                    return ""
                }
                let else_type: utf8 = self.check_block(else_block)
                if self._failed {
                    return ""
                }
                let unified: utf8 = self.normalize_common_type(-1, then_type, -1, else_type)
                if then_type != else_type && unified.length() == 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_IF_EXPR",
                        "if 分支类型不一致：" ++ then_type ++ " 与 " ++ else_type, self._current_module, expr.span)
                    return ""
                }
                let result_type: utf8 = if unified.length() > 0 { unified } else { then_type }
                self.set_expr_type(expr_id, result_type)
                return result_type
            case MatchExpr { scrutinee, arms }:
                return self.check_match_expression(expr_id, scrutinee, arms, expr.span)
            case Missing:
                self.fail_at("typecheck", "VAL_TYPECHECK_MISSING", "缺少表达式", self._current_module, expr.span)
                return ""
        }
    }

    micro check_match_expression(mut self, expr_id: i32, scrutinee: i32, arms: [i32], span: ValkyrieSpan) -> utf8 {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        let scrutinee_type: utf8 = self.check_expr(scrutinee)
        if self._failed {
            return ""
        }
        if arms.length() == 0 {
            self.fail_at("typecheck", "VAL_TYPECHECK_MATCH_EMPTY",
                "match 至少需要一个分支", self._current_module, span)
            return ""
        }
        let saved_locals: [ValkyrieLocal] = self._current_locals
        let mut covered: [utf8] = []
        let mut has_else: bool = false
        let mut result_type: utf8 = ""
        let mut index: usize = 0
        while index < arms.length() && !self._failed {
            let arm_id: i32 = arms⁅index⁆
            if arm_id < 0 || arm_id as usize >= module.match_arms.length() {
                self.fail_at("typecheck", "VAL_TYPECHECK_MATCH",
                    "未知 match 分支", self._current_module, span)
                return ""
            }
            let arm: ValkyrieMatchArm = module.match_arms⁅arm_id as usize⁆
            self._current_locals = saved_locals
            if arm.pattern < 0 {
                if index + 1 != arms.length() {
                    self.fail_at("typecheck", "VAL_TYPECHECK_MATCH",
                        "match 的 else 分支必须位于最后", self._current_module, arm.span)
                    return ""
                }
                has_else = true
            }
            else {
                if arm.pattern as usize >= module.patterns.length() {
                    self.fail_at("typecheck", "VAL_TYPECHECK_MATCH",
                        "未知 match 模式", self._current_module, arm.span)
                    return ""
                }
                let pattern: ValkyriePattern = module.patterns⁅arm.pattern as usize⁆
                self.check_match_pattern(arm.pattern, pattern, scrutinee_type, arm.span)
                if self._failed {
                    return ""
                }
                if arm.guard >= 0 {
                    let guard_type: utf8 = self.check_expr(arm.guard)
                    if self._failed {
                        return ""
                    }
                    if guard_type != "bool" {
                        self.fail_at("typecheck", "VAL_TYPECHECK_MATCH_GUARD",
                            "match 分支守卫必须是 bool，实际 " ++ guard_type, self._current_module, arm.span)
                        return ""
                    }
                }
                if pattern.kind != "literal" && arm.guard < 0 {
                    covered = valkan_push(covered, pattern.text)
                }
            }
            let body_type: utf8 = self.check_expr(arm.body)
            if self._failed {
                return ""
            }
            if index == 0 {
                result_type = body_type
            }
            else {
                let unified: utf8 = self.normalize_common_type(-1, result_type, -1, body_type)
                if result_type != body_type && unified.length() == 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_MATCH_ARMS",
                        "match 分支类型不一致：" ++ result_type ++ " 与 " ++ body_type, self._current_module, arm.span)
                    return ""
                }
                if unified.length() > 0 {
                    result_type = unified
                }
            }
            index = index + 1
        }
        self._current_locals = saved_locals
        if self._failed {
            return ""
        }
        if !has_else {
            let enum_variants: [utf8] = self.enum_declaration_variants(scrutinee_type)
            let mut enum_variant_index: usize = 0
            while enum_variant_index < enum_variants.length() {
                if !valkan_string_list_contains(covered, enum_variants⁅enum_variant_index⁆) {
                    self.fail_at("typecheck", "VAL_TYPECHECK_MATCH_NON_EXHAUSTIVE",
                        "match 未覆盖枚举变体：" ++ enum_variants⁅enum_variant_index⁆, self._current_module, span)
                    return ""
                }
                enum_variant_index = enum_variant_index + 1
            }
            let unite_variants: [ValkyrieVariant] = self.unite_declaration_variants(scrutinee_type)
            let mut unite_variant_index: usize = 0
            while unite_variant_index < unite_variants.length() {
                if !valkan_string_list_contains(covered, unite_variants⁅unite_variant_index⁆.name) {
                    self.fail_at("typecheck", "VAL_TYPECHECK_MATCH_NON_EXHAUSTIVE",
                        "match 未覆盖变体：" ++ unite_variants⁅unite_variant_index⁆.name, self._current_module, span)
                    return ""
                }
                unite_variant_index = unite_variant_index + 1
            }
        }
        self.set_expr_type(expr_id, result_type)
        return result_type
    }

    micro literal_pattern_matches(self, scrutinee_type: utf8, text: utf8) -> bool {
        let ty: utf8 = valkyrie_trim_type_text(scrutinee_type)
        if text.length() == 0 {
            return false
        }
        let first: utf8 = text.slice(0, 1)
        if first == "\"" || first == "'" {
            return ty == "utf8" || ty == "string" || ty == "char"
        }
        if text == "true" || text == "false" {
            return ty == "bool"
        }
        let dot_index: i32 = valkyrie_last_separator_index(text)
        let float_like: bool = dot_index >= 0 || text.ends_with("f32") || text.ends_with("f64")
        if valkyrie_is_integer_type(ty) {
            if float_like {
                return false
            }
            if valkyrie_has_integer_suffix(text) {
                return valkyrie_integer_literal_type(text) == ty
            }
            return true
        }
        if valkyrie_is_float_type(ty) {
            return float_like || !valkyrie_has_integer_suffix(text)
        }
        return false
    }

    micro check_match_pattern(mut self, pattern_id: i32, pattern: ValkyriePattern, scrutinee_type: utf8, span: ValkyrieSpan) -> unit {
        if pattern.kind == "literal" {
            if !self.literal_pattern_matches(scrutinee_type, pattern.text) {
                self.fail_at("typecheck", "VAL_TYPECHECK_PATTERN",
                    "字面量模式类型不匹配：" ++ pattern.text ++ " 与 " ++ scrutinee_type,
                    self._current_module, span)
            }
            return
        }
        let base_type: utf8 = valkyrie_type_last_segment(valkyrie_type_base(scrutinee_type))
        if self.enum_type_exists(base_type) {
            if pattern.kind != "variant_name" {
                self.fail_at("typecheck", "VAL_TYPECHECK_PATTERN",
                    "枚举变体不接受绑定：" ++ pattern.text, self._current_module, span)
                return
            }
            if !self.enum_has_variant(base_type, pattern.text) {
                self.fail_at("typecheck", "VAL_TYPECHECK_PATTERN",
                    "枚举 " ++ base_type ++ " 不存在变体 " ++ pattern.text, self._current_module, span)
                return
            }
            if pattern_id >= 0 && pattern_id < self._pattern_types.length() as i32 {
                self._pattern_types⁅pattern_id as usize⁆ = base_type
            }
            return
        }
        if !self.unite_has_variant(base_type, pattern.text) {
            self.fail_at("typecheck", "VAL_TYPECHECK_PATTERN",
                "类型 " ++ scrutinee_type ++ " 不存在变体 " ++ pattern.text, self._current_module, span)
            return
        }
        let layout: ValkyriePatternLayout = self.pattern_binding_layout(pattern, base_type)
        if !layout.ok {
            self.fail_at("typecheck", "VAL_TYPECHECK_PATTERN", layout.message, self._current_module, span)
            return
        }
        if pattern_id >= 0 && pattern_id < self._pattern_types.length() as i32 {
            self._pattern_types⁅pattern_id as usize⁆ = base_type
        }
        let mut binding_index: usize = 0
        while binding_index < pattern.bindings.length() {
            self._current_locals = valkan_push(self._current_locals, ValkyrieLocal {
                name: pattern.bindings⁅binding_index⁆,
                ty: layout.binding_types⁅binding_index⁆,
                is_mutable: false
            })
            binding_index = binding_index + 1
        }
    }
}
