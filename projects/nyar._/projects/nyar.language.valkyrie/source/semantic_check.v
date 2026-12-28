namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList, HashMap};
using std.io;
using std.types.{Fine, Fail, Option, Some, None};
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;

imply ValkyrieAnalyzer {
    micro check_loop_body(mut self, body: i32) -> bool {
        let outer: Option<bool> = self._loop_has_break
        self._loop_has_break = Some(false)
        self.check_statement_block(body)
        let has_break: bool = self._loop_has_break.unwrap()
        self._loop_has_break = outer
        return has_break
    }

    # Only the outer result is discarded. Conditions, operands and call arguments
    # are still value uses. A branch tail inherits the use of its enclosing join.
    micro check_discarded_expr(mut self, id: i32) -> unit {
        if id < 0 || id as usize >= self._body.expressions.length() {
            let ignored: utf8 = self.check_expr(id)
            return
        }
        let expr: ValkyrieExpression = self._body.expressions⁅id as usize⁆
        match expr.kind {
            case MatchExpr { scrutinee, arms }:
                let ignored: utf8 = self.check_match_expression(id, scrutinee, arms, expr.span, None)
                return
            case BlockExpr { block }: self.check_statement_block(block)
            case IfExpr { condition, then_block, has_else, else_block }:
                self.check_if_statement(condition, then_block, has_else, else_block, expr.span)
            else:
                let ignored: utf8 = self.check_expr(id)
                return
        }
        if !self._failed { self.set_checked_type(id, self.no_block_value()) }
    }

    micro check_if_statement(mut self, condition: i32, then_block: i32, has_else: bool, else_block: i32, span: ValkyrieSpan) -> unit {
        let condition_type: utf8 = self.check_expr(condition)
        if self._failed {
            return
        }
        if !self.checked_truth(self.checked_result(condition, condition_type)) {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.if_condition",
                "",
                [DiagnosticArgument { name: "actual", value: condition_type }],
                self._current_module,
                span
            )
            return
        }
        self.check_statement_block(then_block)
        if !self._failed && has_else && else_block >= 0 { self.check_statement_block(else_block) }
    }

    micro check_statement(mut self, stmt_id: i32) -> unit {
        let module: ValkyrieBodySyntax = self._body
        if stmt_id < 0 || stmt_id as usize >= module.statements.length() {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.statement",
                "",
                [],
                self._current_module,
                ValkyrieSpan { start: 0, stop: 0 }
            )
            return
        }
        let stmt: ValkyrieStatement = module.statements⁅stmt_id as usize⁆
        match stmt.kind {
            case Let { is_mutable, name, ty, has_type, has_init, init }:
                let mut declared: utf8 = valkyrie_trim_type_text(ty)
                if valkyrie_type_is_self(declared) && self._current_owner_type.length() > 0 {
                    declared = self._current_owner_type
                }
                let mut local_type: ValkyrieCheckedType = valkyrie_type_syntax("")
                if has_type {
                    declared = valkyrie_type_canonical(declared)
                    local_type = self.body_annotation(declared, stmt.span)
                    if !type_table_is_closed(self._hir_types, local_type.identity.unwrap()) {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.typecheck.unknown_type",
                            "",
                            [DiagnosticArgument { name: "type", value: declared }],
                            self._current_module,
                            stmt.span
                        )
                        return
                    }
                }
                let mut init_type: utf8 = ""
                if has_init && init >= 0 {
                    init_type = self.check_bound_argument(init, local_type.syntax, local_type.identity)
                    if self._failed {
                        return
                    }
                }
                if !has_type {
                    local_type = self.checked_result(init, init_type)
                }
                else if has_init {
                    let compatible: bool = self.compatible_checked(local_type, self.checked_result(init, init_type))
                    if !compatible {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.typecheck.initialization_mismatch",
                            "",
                            [
                                DiagnosticArgument { name: "expected", value: declared },
                                DiagnosticArgument { name: "actual", value: init_type }
                            ],
                            self._current_module,
                            stmt.span
                        )
                        return
                    }
                }
                self.bind_statement_local(stmt_id, name, local_type, is_mutable)
            case Assign { target, value }:
                let module_assign: ValkyrieBodySyntax = self._body
                if target >= 0 && target < module_assign.expressions.length() as i32 {
                    let target_expr: ValkyrieExpression = module_assign.expressions⁅target as usize⁆
                    match target_expr.kind {
                        case Index { object, index, cardinal }:
                            # 下标写入与读取共用普通成员 Binder，选择 suffix `[ ]=` / `⁅ ⁆=` 声明；
                            # 下标目标只求值一次，HIR 保留本次绑定的 setter 身份。
                            let set_spelling: utf8 = if cardinal { "⁅ ⁆=" } else { "[ ]=" }
                            let result: utf8 = self.check_member_call(target, -1, object, set_spelling, [index, value], stmt.span, Suffix, None)
                            if self._failed { return }
                            self.record_write(target, value)
                            return
                        else:
                            ()
                    }
                }
                let target_type: utf8 = self.check_lvalue_type(target)
                if self._failed {
                    return
                }
                let destination: ValkyrieCheckedType = self.checked_result(target, target_type)
                let value_type: utf8 = self.check_bound_argument(value, destination.syntax, destination.identity)
                if self._failed {
                    return
                }
                if !self.compatible_checked(destination, self.checked_result(value, value_type)) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.assignment_mismatch",
                        "",
                        [
                            DiagnosticArgument { name: "expected", value: target_type },
                            DiagnosticArgument { name: "actual", value: value_type }
                        ],
                        self._current_module,
                        stmt.span
                    )
                    return
                }
            case Expr { expr }: self.check_discarded_expr(expr)
            case Return { has_value, value }:
                if has_value {
                    let expected: ValkyrieCheckedType = self.return_constraint()
                    let syntax: utf8 = self.check_bound_argument(value, expected.syntax, expected.identity)
                    if !self._failed { self.constrain_return(self.checked_result(value, syntax), stmt.span) }
                } else { self.constrain_empty_return(stmt.span) }
            case If { condition, then_block, has_else, else_block }:
                self.check_if_statement(condition, then_block, has_else, else_block, stmt.span)
            case While { condition, body }:
                let condition_type: utf8 = self.check_expr(condition)
                if self._failed {
                    return
                }
                if !self.checked_truth(self.checked_result(condition, condition_type)) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.while_condition",
                        "",
                        [DiagnosticArgument { name: "actual", value: condition_type }],
                        self._current_module,
                        stmt.span
                    )
                    return
                }
                let has_break: bool = self.check_loop_body(body)
                if !self._failed && !has_break {
                    match module.expressions⁅condition as usize⁆.kind {
                        case BoolLiteral { value }:
                            if value {
                                let mut loops: HashMap<i32, bool> = match self._non_fallthrough_loops {
                                    case Some(existing): existing
                                    case None: HashMap::new(0)
                                }
                                let previous: Option<bool> = loops.insert(stmt_id, true)
                                self._non_fallthrough_loops = Some(loops)
                            }
                        else: ()
                    }
                }
            case LoopIn { name, iterable, body }:
                let iterable_type: utf8 = self.check_expr(iterable)
                if self._failed {
                    return
                }
                let binding: ValkyrieLoopBinding = match self.bind_iteration(self.checked_result(iterable, iterable_type)) {
                    case Fine(value): value
                    case Fail(reason):
                        self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.for_in_protocol_unsatisfied", reason, [], self._current_module, stmt.span)
                        return
                }
                if self._loop_bindings.length() == 0 {
                    let mut slots: ArrayList<Option<ValkyrieLoopBinding>> = ArrayList::new(module.statements.length())
                    let mut statement_index: usize = 0
                    while statement_index < module.statements.length() {
                        slots.push(None)
                        statement_index = statement_index + 1
                    }
                    self._loop_bindings = slots.to_array()
                }
                self._demand.request(binding.into_iterator)
                self._demand.request(binding.next)
                self._loop_bindings⁅stmt_id as usize⁆ = Some(binding)
                let saved_locals: usize = self._current_locals.length()
                let element: ValkyrieCheckedType = ValkyrieCheckedType {
                    syntax: type_table_display(self._hir_types, binding.item_type), identity: Some(binding.item_type)
                }
                self.bind_statement_local(stmt_id, name, element, false)
                let ignored_break: bool = self.check_loop_body(body)
                self._current_locals.truncate(saved_locals)
            case Break:
                if self._loop_has_break.is_none() {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.break",
                        "",
                        [],
                        self._current_module,
                        stmt.span
                    )
                }
                else { self._loop_has_break = Some(true) }
            case Continue:
                if self._loop_has_break.is_none() {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.continue",
                        "",
                        [],
                        self._current_module,
                        stmt.span
                    )
                }
            case Raise { value }:
                let payload_type: utf8 = self.check_expr(value)
                self.request_utf8_boundary(self._current_module, true)
            case NestedFunction { function_index }:
                ()
        }
    }

    micro record_write(mut self, target: i32, value: i32) -> unit {
        let mut writes: HashMap<i32, i32> = match self._writes {
            case Some(existing): existing
            case None: HashMap::new(0)
        }
        let previous: Option<i32> = writes.insert(target, value)
        self._writes = Some(writes)
    }

    micro check_lvalue_type(mut self, target_id: i32) -> utf8 {
        let module: ValkyrieBodySyntax = self._body
        if target_id < 0 || target_id as usize >= module.expressions.length() {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.invalid_assignment_target",
                "",
                [],
                self._current_module,
                ValkyrieSpan { start: 0, stop: 0 }
            )
            return ""
        }
        let expr: ValkyrieExpression = module.expressions⁅target_id as usize⁆
        match expr.kind {
            case Name { path, applied_types }:
                let local_index: i32 = self.find_local(path)
                if local_index < 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.undefined_local",
                        "",
                        [DiagnosticArgument { name: "name", value: path }],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                let local: ValkyrieLocal = self._current_locals⁅local_index as usize⁆
                if !local.is_mutable {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.immutable",
                        "",
                        [DiagnosticArgument { name: "name", value: path }],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                self.bind_local_use(target_id, local_index as usize)
                self.set_checked_type(target_id, local.ty)
                return local.ty.syntax
            case Field { object, field }:
                let result: utf8 = self.check_expr(target_id)
                if self._failed { return result }
                let receiver: Option<TypeId> = self._expr_types⁅object as usize⁆.identity
                match receiver {
                    case Some(ty):
                        if type_table_is_class(self._hir_types, ty) && !self.writable_field_receiver(object) {
                            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.immutable_field_receiver", "", [], self._current_module, expr.span)
                        }
                    case None: ()
                }
                return result
            case Deref { value, mutable }:
                return self.check_expr(target_id)
            else:
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.assignment_target_not_lvalue",
                    "",
                    [],
                    self._current_module,
                    expr.span
                )
                return ""
        }
    }

    micro writable_field_receiver(self, expression: i32) -> bool {
        if expression < 0 || expression as usize >= self._body.expressions.length() { return false }
        match self._body.expressions⁅expression as usize⁆.kind {
            case Name { path, applied_types }:
                let index: i32 = self.find_local(path)
                return index >= 0 && self._current_locals⁅index as usize⁆.is_mutable
            case Field { object, field }:
                if object >= expression || self._field_projections.is_none() { return false }
                let projection: Option<ValkyrieProjection> = self._field_projections.unwrap().get(expression)
                if projection.is_none() { return false }
                match projection.unwrap() {
                    case NominalField { field }: return self.writable_field_receiver(object)
                    else: return false
                }
            else: return false
        }
    }

    micro canonical_array_sugar(self, ty: utf8) -> utf8 {
        return self.array_sugar_in(ty, self._current_module)
    }

    micro array_sugar_in(self, ty: utf8, scope: usize) -> utf8 {
        let trimmed: utf8 = valkyrie_trim_type_text(ty)
        if !self.type_shape_is_array(trimmed) {
            return trimmed
        }
        let inner: utf8 = self.type_inner_text(trimmed)
        if inner.length() == 0 {
            return trimmed
        }
        if self.standard_declaration_slot("std.collection.Array", scope) < 0 { return trimmed }
        return "std.collection.Array<" ++ self.array_sugar_in(inner, scope) ++ ">"
    }

    # The dependency edge selects the instance. A namespace alone does not
    # give an unrelated package ownership of a standard declaration.
    micro standard_declaration_slot(self, path: utf8, scope: usize) -> i64 {
        let slot: i64 = self.declaration_slot(path, scope)
        if slot < 0 { return -1 }
        let owner: usize = self._type_entries⁅slot as usize⁆.module_index
        if self._units⁅owner⁆.package_name != "std" { return -1 }
        if self._package_scope.active {
            let target: ImportTarget = self.import_target(scope, path)
            if target.package_id.length() == 0 || !self.import_selects(scope, target, owner) { return -1 }
        }
        return slot
    }

    micro type_declaration_matches_key(self, type_name: utf8, module_index: usize, decl_name: utf8) -> bool {
        let slot: i64 = self.value_declaration_slot(type_name)
        if slot < 0 || slot as usize >= self._type_entries.length() { return false }
        let entry: ValkyrieTypeIndexEntry = self._type_entries⁅slot as usize⁆
        return entry.module_index == module_index && entry.name == decl_name
    }

    # 把类型文本顶层与泛型实参中、在指定模块作用域可见的名义类型改写为限定身份（命名空间.名字）。
    # 供跨模块函数符号携带声明身份，避免不同命名空间的同名类型在文本上相撞。
    # 内建类型、类型参数、指针/函数/元组等形式保持原样。
    micro qualify_type_identity(self, type_text: utf8, module_index: usize, type_params: [utf8]) -> utf8 {
        let trimmed: utf8 = valkyrie_trim_type_text(type_text)
        if trimmed.length() == 0 {
            return trimmed
        }
        if self.type_shape_is_reference(trimmed) {
            let inner: utf8 = self.type_inner_text(trimmed)
            if inner.length() > 0 {
                let prefix: utf8 = if self.type_mutable_of(trimmed) { "&mut " } else { "&" }
                return prefix ++ self.qualify_type_identity(inner, module_index, type_params)
            }
            return trimmed
        }
        if self.type_shape_is_array(trimmed) {
            let inner: utf8 = self.type_inner_text(trimmed)
            if inner.length() > 0 {
                return "[" ++ self.qualify_type_identity(inner, module_index, type_params) ++ "]"
            }
            return trimmed
        }
        if self.type_shape_is_optional(trimmed) {
            return self.qualify_type_identity(self.type_inner_text(trimmed), module_index, type_params) ++ "?"
        }
        if self.type_shape_is_function(trimmed) || self.type_shape_is_tuple(trimmed) || self.type_shape_is_pointer(trimmed) {
            return trimmed
        }
        let raw_base: utf8 = valkyrie_type_base(trimmed)
        let base: utf8 = valkyrie_type_last_segment(raw_base)
        if base.length() == 0 {
            return trimmed
        }
        let mut rewritten_base: utf8 = raw_base
        if raw_base == base && valkan_string_list_index(type_params, base) < 0 {
            let slot: i64 = self.declaration_slot(trimmed, module_index)
            if slot >= 0 && (slot as usize) < self._type_entries.length() {
                let entry: ValkyrieTypeIndexEntry = self._type_entries⁅slot as usize⁆
                rewritten_base = valkyrie_normalize_separators(self.module_namespace(entry.module_index)) ++ "." ++ entry.name
            }
        }
        let args: [utf8] = valkyrie_type_arguments(trimmed)
        if args.length() == 0 {
            return rewritten_base
        }
        let mut out: utf8 = rewritten_base ++ "<"
        let mut arg_index: usize = 0
        while arg_index < args.length() {
            if arg_index > 0 {
                out = out ++ ", "
            }
            out = out ++ self.qualify_type_identity(args⁅arg_index⁆, module_index, type_params)
            arg_index = arg_index + 1
        }
        return out ++ ">"
    }

    micro bind_tuple_position(mut self, expression: i32, owner: TypeId, field: utf8) -> Option<ValkyrieCheckedType> {
        if !type_table_is_closed(self._hir_types, owner) || field.length() == 0 { return None }
        let tuple: TypeRecord = self._hir_types.records⁅owner.value as usize⁆
        match tuple.kind {
            case Tuple: ()
            else: return None
        }
        let mut cursor: usize = 0
        while cursor < field.length() {
            if !is_val_digit(field.character_at(cursor)) { return None }
            cursor = cursor + 1
        }
        let position: i64 = match valkyrie_parse_i64_literal(field) {
            case Fine(value): value
            case Fail(_): return None
        }
        if position < 0 || position >= tuple.child_ids.length() as i64 { return None }
        let id: TypeId = TypeId { value: tuple.child_ids⁅position as usize⁆ }
        let child: ValkyrieCheckedType = ValkyrieCheckedType { syntax: type_table_display(self._hir_types, id), identity: Some(id) }
        self.record_projection(expression, TuplePosition { index: position as u32 }, child)
        return Some(child)
    }
}
