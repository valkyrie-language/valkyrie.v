namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.data.text.valkyrie;

# 受约束泛型函数的按需单态化：
# 只有带 `where` 约束的泛型函数/方法在具体类型实参下被调用时，才复制其 AST 并把
# 类型参数替换为具体类型，使函数体内的 `value.display()` 等约束调用能绑定到
# 具体实现。原始泛型声明保留供类型检查与未实例化路径使用；不需要单态化的普通
# 泛型调用保持原样。

structure ValkyrieSpecializedModule {
    ok: bool
    module: ValkyrieModule
    touched_nodes: usize
    map_slots: usize
}

# 特化目标：只携带实例的声明身份（符号表下标）。符号文本仍由符号表持有，
# 调用点不再经符号文本反查声明，也不用符号文本判成败。
structure ValkyrieSpecializedTarget {
    declaration: i32
}

micro valkyrie_no_specialized_target() -> ValkyrieSpecializedTarget {
    return ValkyrieSpecializedTarget { declaration: -1 }
}

# 稀疏节点映射：只按被特化函数实际触及的 AST 节点分配槽位，
# 与来源模块总节点数无关。空槽以 -1 标记；容量翻倍时重散列。
structure ValkyrieSpecNodeMap {
    keys: [i32]
    values: [i32]
    capacity: usize
}

micro val_spec_map_new(hint: usize) -> ValkyrieSpecNodeMap {
    let mut capacity: usize = 16
    while capacity < hint * 2 + 8 {
        capacity = capacity * 2
    }
    let mut keys: ArrayList<i32> = ArrayList::new(capacity)
    let mut values: ArrayList<i32> = ArrayList::new(capacity)
    let mut index: usize = 0
    while index < capacity {
        keys.push(0 - 1)
        values.push(0 - 1)
        index = index + 1
    }
    return ValkyrieSpecNodeMap {
        keys: keys.to_array(),
        values: values.to_array(),
        capacity: capacity
    }
}

micro val_spec_map_find(map: ValkyrieSpecNodeMap, key: i32) -> i32 {
    if key < 0 {
        return -1
    }
    let mut slot: usize = (key as usize) % map.capacity
    let mut probes: usize = 0
    while probes < map.capacity {
        let current: i32 = map.keys⁅slot⁆
        if current < 0 {
            return -1
        }
        if current == key {
            return map.values⁅slot⁆
        }
        slot = (slot + 1) % map.capacity
        probes = probes + 1
    }
    return -1
}

micro val_spec_map_put(map: ValkyrieSpecNodeMap, key: i32, value: i32) -> ValkyrieSpecNodeMap {
    let mut slot: usize = (key as usize) % map.capacity
    let mut probes: usize = 0
    while probes < map.capacity {
        let current: i32 = map.keys⁅slot⁆
        if current < 0 || current == key {
            map.keys⁅slot⁆ = key
            map.values⁅slot⁆ = value
            return map
        }
        slot = (slot + 1) % map.capacity
        probes = probes + 1
    }
    # 表满：容量翻倍后重新散列。
    let mut grown: ValkyrieSpecNodeMap = val_spec_map_new(map.capacity)
    let mut index: usize = 0
    while index < map.capacity {
        let existing_key: i32 = map.keys⁅index⁆
        if existing_key >= 0 {
            grown = val_spec_map_put(grown, existing_key, map.values⁅index⁆)
        }
        index = index + 1
    }
    return val_spec_map_put(grown, key, value)
}

# 特化实例身份 = 原始声明身份（module/function 整数下标）+ 接收者 TypeId + 位置化类型实参 TypeId。
# 键为结构体而非拼接文本：接收者与实参都按驻留 TypeId 的结构相等（构造子 + 子 TypeId）比较，
# 不做文本比较。合成符号文本只用于展示与符号索引。
structure SpecializationInstanceKey {
    module_index: i32
    function_index: i32
    receiver_id: i32
    arg_ids: [i32]
    evidence: [ValkyrieConstraintEvidence]
}

micro val_spec_evidence_eq(a: [ValkyrieConstraintEvidence], b: [ValkyrieConstraintEvidence]) -> bool {
    if a.length() != b.length() {
        return false
    }
    let mut index: usize = 0
    while index < a.length() {
        if a⁅index⁆.parameter_index != b⁅index⁆.parameter_index {
            return false
        }
        if a⁅index⁆.trait_name != b⁅index⁆.trait_name {
            return false
        }
        index = index + 1
    }
    return true
}

structure SpecializationInstanceEntry {
    key: SpecializationInstanceKey
    symbol_index: i64
}

micro val_spec_key_eq(a: SpecializationInstanceKey, b: SpecializationInstanceKey) -> bool {
    if a.module_index != b.module_index {
        return false
    }
    if a.function_index != b.function_index {
        return false
    }
    if a.receiver_id != b.receiver_id {
        return false
    }
    if a.arg_ids.length() != b.arg_ids.length() {
        return false
    }
    let mut index: usize = 0
    while index < a.arg_ids.length() {
        if a.arg_ids⁅index⁆ != b.arg_ids⁅index⁆ {
            return false
        }
        index = index + 1
    }
    if !val_spec_evidence_eq(a.evidence, b.evidence) {
        return false
    }
    return true
}

class ValkyrieSpecializeClone {
    source: ValkyrieModule
    type_params: [utf8]
    type_args: [utf8]
    expressions: ArrayList<ValkyrieExpression>
    statements: ArrayList<ValkyrieStatement>
    blocks: ArrayList<ValkyrieBlock>
    patterns: ArrayList<ValkyriePattern>
    match_arms: ArrayList<ValkyrieMatchArm>
    expr_map: ValkyrieSpecNodeMap
    stmt_map: ValkyrieSpecNodeMap
    block_map: ValkyrieSpecNodeMap
    pattern_map: ValkyrieSpecNodeMap
    arm_map: ValkyrieSpecNodeMap
    touched_nodes: usize
    failed: bool
}

imply ValkyrieSpecializeClone {
    micro new(source: ValkyrieModule, type_params: [utf8], type_args: [utf8]) -> Self {
        return ValkyrieSpecializeClone {
            source: source,
            type_params: type_params,
            type_args: type_args,
            expressions: ArrayList::new(4),
            statements: ArrayList::new(4),
            blocks: ArrayList::new(4),
            patterns: ArrayList::new(4),
            match_arms: ArrayList::new(4),
            expr_map: val_spec_map_new(0),
            stmt_map: val_spec_map_new(0),
            block_map: val_spec_map_new(0),
            pattern_map: val_spec_map_new(0),
            arm_map: val_spec_map_new(0),
            touched_nodes: 0,
            failed: false
        }
    }

    micro map_slots(self) -> usize {
        return self.expr_map.capacity + self.stmt_map.capacity + self.block_map.capacity
            + self.pattern_map.capacity + self.arm_map.capacity
    }

    micro map_expr_list(mut self, ids: [i32]) -> [i32] {
        let mut result: ArrayList<i32> = ArrayList::new(ids.length())
        let mut index: usize = 0
        while index < ids.length() {
            result.push(self.map_expr(ids⁅index⁆))
            index = index + 1
        }
        return result.to_array()
    }

    micro map_pattern(mut self, old_id: i32) -> i32 {
        if old_id < 0 || old_id as usize >= self.source.patterns.length() {
            return -1
        }
        let cached: i32 = val_spec_map_find(self.pattern_map, old_id)
        if cached >= 0 {
            return cached
        }
        let pattern: ValkyriePattern = self.source.patterns⁅old_id as usize⁆
        let new_id: i32 = self.patterns.length() as i32
        self.patterns.push(pattern)
        self.pattern_map = val_spec_map_put(self.pattern_map, old_id, new_id)
        self.touched_nodes = self.touched_nodes + 1
        return new_id
    }

    micro map_arm(mut self, old_id: i32) -> i32 {
        if old_id < 0 || old_id as usize >= self.source.match_arms.length() {
            return -1
        }
        let cached: i32 = val_spec_map_find(self.arm_map, old_id)
        if cached >= 0 {
            return cached
        }
        let arm: ValkyrieMatchArm = self.source.match_arms⁅old_id as usize⁆
        let mapped_pattern: i32 = self.map_pattern(arm.pattern)
        let mapped_guard: i32 = self.map_expr(arm.guard)
        let mapped_body: i32 = self.map_expr(arm.body)
        let new_id: i32 = self.match_arms.length() as i32
        self.match_arms.push(ValkyrieMatchArm {
            pattern: mapped_pattern,
            guard: mapped_guard,
            body: mapped_body,
            span: arm.span
        })
        self.arm_map = val_spec_map_put(self.arm_map, old_id, new_id)
        self.touched_nodes = self.touched_nodes + 1
        return new_id
    }

    micro map_block(mut self, old_id: i32) -> i32 {
        if old_id < 0 || old_id as usize >= self.source.blocks.length() {
            return -1
        }
        let cached: i32 = val_spec_map_find(self.block_map, old_id)
        if cached >= 0 {
            return cached
        }
        let block: ValkyrieBlock = self.source.blocks⁅old_id as usize⁆
        let mut mapped_statements: ArrayList<i32> = ArrayList::new(block.statements.length())
        let mut index: usize = 0
        while index < block.statements.length() {
            mapped_statements.push(self.map_stmt(block.statements⁅index⁆))
            index = index + 1
        }
        let mapped_tail: i32 = self.map_expr(block.tail)
        let new_id: i32 = self.blocks.length() as i32
        self.blocks.push(ValkyrieBlock {
            statements: mapped_statements.to_array(),
            has_tail: block.has_tail,
            tail: mapped_tail,
            span: block.span
        })
        self.block_map = val_spec_map_put(self.block_map, old_id, new_id)
        self.touched_nodes = self.touched_nodes + 1
        return new_id
    }

    micro map_stmt(mut self, old_id: i32) -> i32 {
        if old_id < 0 || old_id as usize >= self.source.statements.length() {
            return -1
        }
        let cached: i32 = val_spec_map_find(self.stmt_map, old_id)
        if cached >= 0 {
            return cached
        }
        let stmt: ValkyrieStatement = self.source.statements⁅old_id as usize⁆
        let mut kind: ValkyrieStmtKind = Break
        match stmt.kind {
            case Let { is_mutable, name, ty, has_type, has_init, init }:
                kind = Let {
                    is_mutable: is_mutable,
                    name: name,
                    ty: self.valkyrie_substitute_type(ty, self.type_params, self.type_args),
                    has_type: has_type,
                    has_init: has_init,
                    init: self.map_expr(init)
                }
            case Assign { target, op, value }:
                kind = Assign { target: self.map_expr(target), op: op, value: self.map_expr(value) }
            case Expr { expr }:
                kind = Expr { expr: self.map_expr(expr) }
            case Return { has_value, value }:
                kind = Return { has_value: has_value, value: self.map_expr(value) }
            case If { condition, then_block, has_else, else_block }:
                kind = If {
                    condition: self.map_expr(condition),
                    then_block: self.map_block(then_block),
                    has_else: has_else,
                    else_block: self.map_block(else_block)
                }
            case While { condition, body }:
                kind = While { condition: self.map_expr(condition), body: self.map_block(body) }
            case LoopIn { name, iterable, body }:
                kind = LoopIn { name: name, iterable: self.map_expr(iterable), body: self.map_block(body) }
            case Break:
                kind = Break
            case Continue:
                kind = Continue
            case NestedFunction { function_index }:
                self.failed = true
                kind = Break
            else:
                kind = Break
        }
        let new_id: i32 = self.statements.length() as i32
        self.statements.push(ValkyrieStatement { kind: kind, span: stmt.span })
        self.stmt_map = val_spec_map_put(self.stmt_map, old_id, new_id)
        self.touched_nodes = self.touched_nodes + 1
        return new_id
    }

    micro map_expr(mut self, old_id: i32) -> i32 {
        if old_id < 0 || old_id as usize >= self.source.expressions.length() {
            return -1
        }
        let cached: i32 = val_spec_map_find(self.expr_map, old_id)
        if cached >= 0 {
            return cached
        }
        let expr: ValkyrieExpression = self.source.expressions⁅old_id as usize⁆
        let mut kind: ValkyrieExprKind = Missing
        match expr.kind {
            case IntegerLiteral { value }:
                kind = IntegerLiteral { value: value }
            case FloatLiteral { value }:
                kind = FloatLiteral { value: value }
            case StringLiteral { value, quote, quote_prefix, template }:
                kind = StringLiteral { value: value, quote: quote, quote_prefix: quote_prefix, template: template }
            case BoolLiteral { value }:
                kind = BoolLiteral { value: value }
            case UnitLiteral:
                kind = UnitLiteral
            case NullLiteral:
                kind = NullLiteral
            case Name { path }:
                kind = Name { path: self.valkyrie_substitute_type(path, self.type_params, self.type_args) }
            case LocaleRef { key, arguments }:
                kind = LocaleRef { key: key, arguments: self.map_expr_list(arguments) }
            case Unary { op, operand }:
                kind = Unary { op: op, operand: self.map_expr(operand) }
            case Binary { op, left, right }:
                kind = Binary { op: op, left: self.map_expr(left), right: self.map_expr(right) }
            case Call { callee, arguments }:
                kind = Call { callee: self.map_expr(callee), arguments: self.map_expr_list(arguments) }
            case Field { object, field }:
                kind = Field { object: self.map_expr(object), field: field }
            case Deref { value, mutable }:
                kind = Deref { value: self.map_expr(value), mutable: mutable }
            case Index { object, index, cardinal }:
                kind = Index { object: self.map_expr(object), index: self.map_expr(index), cardinal: cardinal }
            case Cast { value, ty }:
                kind = Cast { value: self.map_expr(value), ty: self.valkyrie_substitute_type(ty, self.type_params, self.type_args) }
            case StructLiteral { type_name, field_names, field_values }:
                kind = StructLiteral {
                    type_name: self.valkyrie_substitute_type(type_name, self.type_params, self.type_args),
                    field_names: field_names,
                    field_values: self.map_expr_list(field_values)
                }
            case ArrayLiteral { elements }:
                kind = ArrayLiteral { elements: self.map_expr_list(elements) }
            case TupleLiteral { elements }:
                kind = TupleLiteral { elements: self.map_expr_list(elements) }
            case Lambda { function_index }:
                self.failed = true
                kind = Missing
            case IfExpr { condition, then_block, has_else, else_block }:
                kind = IfExpr {
                    condition: self.map_expr(condition),
                    then_block: self.map_block(then_block),
                    has_else: has_else,
                    else_block: self.map_block(else_block)
                }
            case BlockExpr { block }:
                kind = BlockExpr { block: self.map_block(block) }
            case MatchExpr { scrutinee, arms }:
                let mut mapped_arms: ArrayList<i32> = ArrayList::new(arms.length())
                let mut arm_index: usize = 0
                while arm_index < arms.length() {
                    mapped_arms.push(self.map_arm(arms⁅arm_index⁆))
                    arm_index = arm_index + 1
                }
                kind = MatchExpr { scrutinee: self.map_expr(scrutinee), arms: mapped_arms.to_array() }
            case Missing:
                kind = Missing
            else:
                kind = Missing
        }
        let new_id: i32 = self.expressions.length() as i32
        self.expressions.push(ValkyrieExpression { kind: kind, span: expr.span })
        self.expr_map = val_spec_map_put(self.expr_map, old_id, new_id)
        self.touched_nodes = self.touched_nodes + 1
        return new_id
    }
}


imply ValkyrieAnalyzer {
    micro valkyrie_specialize_function_module(
        self,
        module: ValkyrieModule,
        function_index: usize,
        type_params: [utf8],
        type_args: [utf8],
        receiver_type: utf8,
        new_name: utf8,
        remaining_type_params: [utf8]
    ) -> ValkyrieSpecializedModule {
        if function_index >= module.functions.length() {
            return ValkyrieSpecializedModule { ok: false, module: module, touched_nodes: 0, map_slots: 0 }
        }
        let original: ValkyrieFunction = module.functions⁅function_index⁆
        if !original.has_body || original.body_block < 0 {
            return ValkyrieSpecializedModule { ok: false, module: module, touched_nodes: 0, map_slots: 0 }
        }
        let mut clone: ValkyrieSpecializeClone = ValkyrieSpecializeClone::new(module, type_params, type_args)
        let new_body: i32 = clone.map_block(original.body_block)
        if clone.failed || new_body < 0 {
            return ValkyrieSpecializedModule { ok: false, module: module, touched_nodes: 0, map_slots: 0 }
        }
        let mut parameters: ArrayList<ValkyrieParameter> = ArrayList::new(original.parameters.length())
        let mut param_index: usize = 0
        while param_index < original.parameters.length() {
            let param: ValkyrieParameter = original.parameters⁅param_index⁆
            let mut p_ty: utf8 = self.valkyrie_substitute_type(param.ty, type_params, type_args)
            if param.is_self && (p_ty.length() == 0 || valkyrie_type_is_self(p_ty)) {
                p_ty = receiver_type
            }
            parameters.push(ValkyrieParameter {
                name: param.name,
                ty: p_ty,
                # 特化实例的类型文本已经过泛型代入，原语法节点不再对应；结构身份待 T4 重建。
                ty_syntax: -1,
                is_mutable: param.is_mutable,
                is_self: param.is_self,
                default_text: param.default_text,
                span: param.span
            })
            param_index = param_index + 1
        }
        # 保留仍被外层泛型形参引用的约束证据，并同步代入已确定的类型实参。
        let mut remaining_bounds: ArrayList<ValkyrieTypeBound> = ArrayList::new(original.bounds.length())
        let mut bound_index: usize = 0
        while bound_index < original.bounds.length() {
            let bound: ValkyrieTypeBound = original.bounds⁅bound_index⁆
            if valkan_string_list_contains(remaining_type_params, bound.parameter) {
                remaining_bounds.push(ValkyrieTypeBound {
                    parameter: bound.parameter,
                    trait_name: self.valkyrie_substitute_type(bound.trait_name, type_params, type_args)
                })
            }
            bound_index = bound_index + 1
        }
        let new_function: ValkyrieFunction = ValkyrieFunction {
            name: IdentifierNode { name: new_name, span: original.name.span },
            keyword: original.keyword,
            owner_type: self.valkyrie_substitute_type(original.owner_type, type_params, type_args),
            namespace_path: original.namespace_path,
            # 泛型上下文内实例化时仍被引用的外层形参必须保留，供类型检查识别。
            type_parameters: remaining_type_params,
            parameters: parameters.to_array(),
            return_type: self.valkyrie_substitute_type(original.return_type, type_params, type_args),
            return_type_syntax: -1,
            bounds: remaining_bounds.to_array(),
            has_body: true,
            body_block: new_body,
            attributes: original.attributes,
            is_private: original.is_private,
            is_lambda: original.is_lambda,
            span: original.span
        }
        let mut functions: ArrayList<ValkyrieFunction> = ArrayList::new(1)
        functions.push(new_function)
        # 特化实例保留原始模块路径：实例身份由符号与模块索引区分，
        # 诊断必须回到原始 Source ID、包实例与真实行号，不得暴露合成路径后缀。
        let mut specialized: ValkyrieModule = empty_valkyrie_module(module.path)
        specialized.namespace_path = module.namespace_path
        specialized.imports = module.imports
        specialized.functions = functions.to_array()
        specialized.expressions = clone.expressions.to_array()
        specialized.statements = clone.statements.to_array()
        specialized.blocks = clone.blocks.to_array()
        specialized.patterns = clone.patterns.to_array()
        specialized.match_arms = clone.match_arms.to_array()
        return ValkyrieSpecializedModule {
            ok: true,
            module: specialized,
            touched_nodes: clone.touched_nodes,
            map_slots: clone.map_slots()
        }
    }

    # 给定带约束泛型函数与已解出的类型实参，取得或生成具体化符号；不适用时返回空串。
    micro ensure_specialized_function(
        mut self,
        chosen: ValkyrieFunctionSymbol,
        owner_params: [utf8],
        owner_args: [utf8],
        receiver_type: utf8
    ) -> ValkyrieSpecializedTarget {
        if chosen.module_index >= self._modules.length() {
            return valkyrie_no_specialized_target()
        }
        if chosen.function_index >= self._modules⁅chosen.module_index⁆.functions.length() {
            return valkyrie_no_specialized_target()
        }
        let decl: ValkyrieFunction = self._modules⁅chosen.module_index⁆.functions⁅chosen.function_index⁆
        # 无约束泛型同样需要具体化：模板本身不进入 HIR/MIR 发射。
        if !decl.has_body {
            return valkyrie_no_specialized_target()
        }
        let mut params_list: ArrayList<utf8> = ArrayList::new(owner_params.length())
        let mut args_list: ArrayList<utf8> = ArrayList::new(owner_args.length())
        let mut index: usize = 0
        while index < owner_params.length() {
            params_list.push(owner_params⁅index⁆)
            index = index + 1
        }
        index = 0
        while index < owner_args.length() {
            args_list.push(valkyrie_type_canonical(owner_args⁅index⁆))
            index = index + 1
        }
        let params: [utf8] = params_list.to_array()
        let args: [utf8] = args_list.to_array()
        if params.length() != args.length() || params.length() == 0 {
            return valkyrie_no_specialized_target()
        }
        # 约束证据（形参位置 + trait）在查缓存前收集，属于实例身份的一部分。
        let mut constraint_evidence: ArrayList<ValkyrieConstraintEvidence> = ArrayList::new(decl.bounds.length())
        let mut evidence_index: usize = 0
        while evidence_index < decl.bounds.length() {
            let bound: ValkyrieTypeBound = decl.bounds⁅evidence_index⁆
            constraint_evidence.push(ValkyrieConstraintEvidence {
                parameter_index: valkan_string_list_index(chosen.type_parameters, bound.parameter),
                trait_name: bound.trait_name
            })
            evidence_index = evidence_index + 1
        }
        # 实例身份由声明整数下标 + 接收者 TypeId + 位置化实参 TypeId 的结构相等确定，不做文本拼接。
        let mut arg_ids_list: ArrayList<i32> = ArrayList::new(args.length())
        let mut arg_id_index: usize = 0
        while arg_id_index < args.length() {
            arg_ids_list.push(self.type_id_of(args⁅arg_id_index⁆))
            arg_id_index = arg_id_index + 1
        }
        let instance_key: SpecializationInstanceKey = SpecializationInstanceKey {
            module_index: chosen.module_index,
            function_index: chosen.function_index,
            receiver_id: self.type_id_of(receiver_type),
            arg_ids: arg_ids_list.to_array(),
            evidence: constraint_evidence.to_array()
        }
        let mut existing_symbol_index: i64 = -1
        let mut entry_index: usize = 0
        while existing_symbol_index < 0 && entry_index < self._specialization_index.length() {
            let entry: SpecializationInstanceEntry = self._specialization_index⁅entry_index⁆
            if val_spec_key_eq(entry.key, instance_key) {
                existing_symbol_index = entry.symbol_index
            }
            entry_index = entry_index + 1
        }
        if existing_symbol_index >= 0 {
            self._specialization_reused = self._specialization_reused + 1
            let existing: ValkyrieFunctionSymbol = self._symbols⁅existing_symbol_index as usize⁆
            return ValkyrieSpecializedTarget { declaration: existing.declaration_id }
        }
        # 实例显示名沿用来源声明符号；实例身份由带证据的 SpecializationInstanceKey 决定，
        # 不再拼 `$sp` 合成后缀，也不让符号表长度决定内部符号拼写。
        let spec_symbol: utf8 = chosen.symbol
        # 单次分析内的特化实例上限：防止递归泛型生成无限实例。
        if self._specialization_count >= 4096 {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.specialization_limit",
                "",
                [DiagnosticArgument { name: "symbol", value: chosen.symbol }],
                self._current_module,
                ValkyrieSpan { start: 0, stop: 0 }
            )
            return valkyrie_no_specialized_target()
        }
        self._specialization_count = self._specialization_count + 1
        # 实例化结果仍引用外层泛型形参时，实例仍是模板，不生成也不进入发射。
        let mut remaining_params_list: ArrayList<utf8> = ArrayList::new(self._current_type_parameters.length())
        let mut remaining_index: usize = 0
        while remaining_index < self._current_type_parameters.length() {
            let candidate: utf8 = self._current_type_parameters⁅remaining_index⁆
            let mut referenced: bool = valkyrie_type_references_name(receiver_type, candidate)
            if !referenced {
                let mut arg_index: usize = 0
                while arg_index < args.length() {
                    if valkyrie_type_references_name(args⁅arg_index⁆, candidate) {
                        referenced = true
                    }
                    arg_index = arg_index + 1
                }
            }
            if referenced {
                remaining_params_list.push(candidate)
            }
            remaining_index = remaining_index + 1
        }
        let remaining_params: [utf8] = remaining_params_list.to_array()
        if remaining_params.length() > 0 {
            return valkyrie_no_specialized_target()
        }
        self._specialization_records.push(ValkyrieSpecializationRecord {
            symbol: spec_symbol,
            source_symbol: chosen.symbol,
            owner_params: owner_params,
            owner_args: args,
            receiver_type: receiver_type,
            type_parameters: chosen.type_parameters,
            constraints: constraint_evidence.to_array(),
            candidate_symbol: chosen.symbol
        })
        let new_name: utf8 = chosen.name
        let specialized: ValkyrieSpecializedModule = self.valkyrie_specialize_function_module(
            self._modules⁅chosen.module_index⁆,
            chosen.function_index,
            params,
            args,
            receiver_type,
            new_name,
            remaining_params)
        if !specialized.ok {
            return valkyrie_no_specialized_target()
        }
        self._specialization_touched_nodes = self._specialization_touched_nodes + specialized.touched_nodes
        self._specialization_map_slots = self._specialization_map_slots + specialized.map_slots
        let original_unit: ValkyrieSourceUnit = self._units⁅chosen.module_index⁆
        let new_module_index: usize = self._modules.length()
        self._modules.push(specialized.module)
        let caller_scope: i32 = self._specialized_scope⁅self._current_module⁆
        if caller_scope >= 0 {
            self._specialized_scope.push(caller_scope)
        }
        else {
            self._specialized_scope.push(self._current_module as i32)
        }
        # 特化模块复制原模块导入，直接共享原模块的导入索引表。
        if chosen.module_index < self._import_path_tables.length() {
            self._import_path_tables.push(self._import_path_tables⁅chosen.module_index⁆)
            self._import_prefix_tables.push(self._import_prefix_tables⁅chosen.module_index⁆)
        }
        else {
            self._import_path_tables.push(ValkyrieNameTable::new(0))
            self._import_prefix_tables.push(ValkyrieNameTable::new(0))
        }
        self._units.push(ValkyrieSourceUnit {
            package_name: original_unit.package_name,
            # 特化实例复用原始源码身份：诊断回到原始文件与真实行号。
            path: original_unit.path,
            source: original_unit.source
        })
        let source_package_id: utf8 = if chosen.module_index < self._unit_package_ids.length() {
            self._unit_package_ids⁅chosen.module_index⁆
        }
        else {
            ""
        }
        self._unit_package_ids.push(source_package_id)
        let mut param_types_list: ArrayList<utf8> = ArrayList::new(chosen.param_types.length())
        let mut param_index: usize = 0
        while param_index < chosen.param_types.length() {
            let mut p_ty: utf8 = self.valkyrie_substitute_type(chosen.param_types⁅param_index⁆, params, args)
            if param_index == 0 && chosen.has_self && (p_ty.length() == 0 || valkyrie_type_is_self(p_ty)) {
                p_ty = receiver_type
            }
            param_types_list.push(p_ty)
            param_index = param_index + 1
        }
        let param_types: [utf8] = param_types_list.to_array()
        let return_type: utf8 = self.valkyrie_substitute_type(chosen.return_type, params, args)
        self._symbols.push(ValkyrieFunctionSymbol {
            declaration_id: self._symbols.length() as i32,
            provider_operation: chosen.provider_operation,
            symbol: spec_symbol,
            package_name: original_unit.package_name,
            namespace_name: chosen.namespace_name,
            owner_type: "",
            name: new_name,
            module_index: new_module_index,
            function_index: 0,
            param_names: chosen.param_names,
            param_types: param_types,
            return_type: return_type,
            type_parameters: [],
            is_private: chosen.is_private,
            is_exported: false,
            has_self: chosen.has_self
        })
        let new_symbol_index: i64 = self._symbols.length() as i64 - 1
        # 合成特化实例不写回源码短名候选索引：它只能通过实例引用到达，
        # 不能被普通名字解析命中；`_symbol_full_index` 仅保留显示/去重查询。
        self._symbol_next.push(-1)
        # 实例沿用来源符号显示名：不写回 `_symbol_full_index`，避免遮蔽原声明的全名条目；
        # 特化实例只能经声明引用到达。
        self._symbol_full_next.push(-1)
        # 特化模块只有一个函数：来源索引追加对应槽位。
        let mut specialized_origin: ArrayList<i32> = ArrayList::new(1)
        specialized_origin.push(new_symbol_index as i32)
        self._module_function_symbols.push(specialized_origin.to_array())
        self._specialization_index.push(SpecializationInstanceEntry { key: instance_key, symbol_index: new_symbol_index })
        return ValkyrieSpecializedTarget { declaration: new_symbol_index as i32 }
    }

    # Array syntax carries the same owner argument as the nominal Array declaration.
    micro method_receiver_type_arguments(self, receiver_type: utf8, resolved_receiver: utf8) -> [utf8] {
        if self.type_shape_is_array(resolved_receiver) {
            return [self.type_inner_text(resolved_receiver)]
        }
        return valkyrie_type_arguments(receiver_type)
    }

    micro specialize_method_target(self, chosen: ValkyrieFunctionSymbol, receiver_type: utf8) -> ValkyrieSpecializedTarget {
        let owner_params: [utf8] = valkyrie_owner_type_parameters(chosen.owner_type)
        if owner_params.length() == 0 {
            return valkyrie_no_specialized_target()
        }
        let mut method_params: ArrayList<utf8> = ArrayList::new(chosen.type_parameters.length())
        let mut tp_index: usize = 0
        while tp_index < chosen.type_parameters.length() {
            let tp: utf8 = chosen.type_parameters⁅tp_index⁆
            if valkan_string_list_index(owner_params, tp) < 0 {
                method_params.push(tp)
            }
            tp_index = tp_index + 1
        }
        if method_params.length() > 0 {
            return valkyrie_no_specialized_target()
        }
        let resolved_receiver: utf8 = self.valkyrie_unwrap_reference(self.resolve_transparent_alias(receiver_type))
        let owner_args: [utf8] = self.method_receiver_type_arguments(receiver_type, resolved_receiver)
        return self.ensure_specialized_function(chosen, owner_params, owner_args, valkyrie_type_canonical(receiver_type))
    }

    micro specialize_free_function_target(self, chosen: ValkyrieFunctionSymbol, argument_ids: [i32], argument_types: [utf8]) -> ValkyrieSpecializedTarget {
        if chosen.type_parameters.length() == 0 {
            return valkyrie_no_specialized_target()
        }
        let mut bindings: [utf8] = valkan_empty_strings(chosen.type_parameters.length())
        let mut index: usize = 0
        while index < chosen.param_types.length() && index < argument_types.length() {
            let outcome: ValkyrieBindOutcome = self.bind_generic_pattern(
                chosen.param_types⁅index⁆,
                argument_types⁅index⁆,
                argument_ids⁅index⁆,
                chosen.type_parameters,
                bindings)
            if !outcome.ok {
                return valkyrie_no_specialized_target()
            }
            bindings = outcome.bindings
            index = index + 1
        }
        let mut concrete_list: ArrayList<utf8> = ArrayList::new(bindings.length())
        let mut binding_index: usize = 0
        while binding_index < bindings.length() {
            let bound: utf8 = bindings⁅binding_index⁆
            if bound.length() == 0 || valkan_string_list_contains(chosen.type_parameters, bound) {
                return valkyrie_no_specialized_target()
            }
            concrete_list.push(bound)
            binding_index = binding_index + 1
        }
        return self.ensure_specialized_function(chosen, chosen.type_parameters, concrete_list.to_array(), "")
    }
}
