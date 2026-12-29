namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.data.text.valkyrie;
using nyar.language.valkyrie.type_table;
using nyar.language.valkyrie.hir.{DeclarationId};

# The parameter slots come from the selected declaration; the TypeIds come
# from its closed instance key. The syntax tree keeps its original binders.
structure ValkyrieInstanceBindings {
    parameters: [utf8]
    arguments: [TypeId]
    projection_owner: Option<TypeId>
    receiver: Option<TypeId>
}

# Node indices live in one body arena. The file, imports and attributes
# always belong to the defining source, including for nested closures.
structure ValkyrieBodySyntax {
    expressions: [ValkyrieExpression]
    statements: [ValkyrieStatement]
    blocks: [ValkyrieBlock]
    patterns: [ValkyriePattern]
    match_arms: [ValkyrieMatchArm]
    functions: [ValkyrieFunction]
    symbols: [i32]
}

# Only a newly interned contract needs its implementation edges closed.
# Calls always keep the same declaration identity, including on cache hits.
structure ValkyrieSpecializedTarget {
    declaration: i32
    instance: Option<ItemInstanceId>
    created: bool
}

micro valkyrie_no_specialized_target() -> ValkyrieSpecializedTarget {
    return ValkyrieSpecializedTarget { declaration: -1, instance: None, created: false }
}

# A clone touches one function in a source module, whose original node IDs
# can start far from zero. Keep only visited IDs in the clone's remap table.
class ValkyrieSpecNodeMap {
    keys: ArrayList<i32>
    values: ArrayList<i32>
    count: usize
}

micro specialization_node_map_new(capacity: usize) -> ValkyrieSpecNodeMap {
    let mut keys: ArrayList<i32> = ArrayList::new(capacity)
    let mut values: ArrayList<i32> = ArrayList::new(capacity)
    let mut index: usize = 0
    while index < capacity {
        keys.push(-1)
        values.push(-1)
        index = index + 1
    }
    return ValkyrieSpecNodeMap { keys: keys, values: values, count: 0 }
}

private micro specialization_node_map_slot(map: ValkyrieSpecNodeMap, key: i32) -> usize {
    let capacity: usize = map.keys.length()
    let mut slot: usize = (key as usize) % capacity
    while true {
        let prior: i32 = map.keys⁅slot⁆
        if prior < 0 { return slot }
        if prior == key { return slot }
        slot = (slot + 1) % capacity
    }
    return slot
}

micro specialization_node_map_find(map: ValkyrieSpecNodeMap, key: i32) -> i32 {
    if key < 0 || map.count == 0 {
        return -1
    }
    return map.values⁅specialization_node_map_slot(map, key)⁆
}

micro specialization_node_map_put(mut map: ValkyrieSpecNodeMap, key: i32, value: i32) -> ValkyrieSpecNodeMap {
    if key < 0 {
        return map
    }
    let mut target: ValkyrieSpecNodeMap = map
    if target.keys.length() == 0 {
        target = specialization_node_map_new(8)
    }
    let mut slot: usize = specialization_node_map_slot(target, key)
    if target.keys⁅slot⁆ < 0 {
        if target.count >= target.keys.length() / 2 {
            let mut grown: ValkyrieSpecNodeMap = specialization_node_map_new(target.keys.length() * 2)
            let mut index: usize = 0
            while index < target.keys.length() {
                let old_key: i32 = target.keys⁅index⁆
                if old_key >= 0 {
                    let new_slot: usize = specialization_node_map_slot(grown, old_key)
                    grown.keys⁅new_slot⁆ = old_key
                    grown.values⁅new_slot⁆ = target.values⁅index⁆
                }
                index = index + 1
            }
            grown.count = target.count
            target = grown
            slot = specialization_node_map_slot(target, key)
        }
        target.keys⁅slot⁆ = key
        target.count = target.count + 1
    }
    target.values⁅slot⁆ = value
    return target
}

class ValkyrieSpecializeClone {
    source: ValkyrieModule
    type_params: [utf8]
    expressions: ArrayList<ValkyrieExpression>
    statements: ArrayList<ValkyrieStatement>
    blocks: ArrayList<ValkyrieBlock>
    patterns: ArrayList<ValkyriePattern>
    match_arms: ArrayList<ValkyrieMatchArm>
    functions: ArrayList<ValkyrieFunction>
    function_sources: ArrayList<i32>
    expr_map: ValkyrieSpecNodeMap
    stmt_map: ValkyrieSpecNodeMap
    block_map: ValkyrieSpecNodeMap
    pattern_map: ValkyrieSpecNodeMap
    arm_map: ValkyrieSpecNodeMap
    function_map: ValkyrieSpecNodeMap
    touched_nodes: usize
    failed: bool
}

# A function is a reference object. Materialization owns the body index and
# remaining binders; it must never write them into the parsed declaration.
private micro project_body_function(original: ValkyrieFunction, owner: utf8, parameters: [utf8],
    bounds: [ValkyrieTypeBound], block: i32) -> ValkyrieFunction {
    return ValkyrieFunction {
        name: original.name, keyword: original.keyword, form: original.form,
        owner_type: owner, namespace_path: original.namespace_path, type_parameters: parameters,
        parameters: original.parameters, return_type: original.return_type, return_type_syntax: original.return_type_syntax,
        bounds: bounds, has_body: original.has_body, body_block: block, attributes: original.attributes,
        is_private: original.is_private, is_lambda: original.is_lambda, span: original.span
    }
}

imply ValkyrieSpecializeClone {
    micro new(source: ValkyrieModule, type_params: [utf8]) -> Self {
        return ValkyrieSpecializeClone {
            source: source,
            type_params: type_params,
            expressions: ArrayList::new(4),
            statements: ArrayList::new(4),
            blocks: ArrayList::new(4),
            patterns: ArrayList::new(4),
            match_arms: ArrayList::new(4),
            functions: ArrayList::new(4),
            function_sources: ArrayList::new(4),
            expr_map: specialization_node_map_new(0),
            stmt_map: specialization_node_map_new(0),
            block_map: specialization_node_map_new(0),
            pattern_map: specialization_node_map_new(0),
            arm_map: specialization_node_map_new(0),
            function_map: specialization_node_map_new(0),
            touched_nodes: 0,
            failed: false
        }
    }

    micro map_slots(self) -> usize {
        return self.expr_map.values.length() + self.stmt_map.values.length() + self.block_map.values.length()
            + self.pattern_map.values.length() + self.arm_map.values.length() + self.function_map.values.length()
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
        let cached: i32 = specialization_node_map_find(self.pattern_map, old_id)
        if cached >= 0 {
            return cached
        }
        let pattern: ValkyriePattern = self.source.patterns⁅old_id as usize⁆
        let new_id: i32 = self.patterns.length() as i32
        self.patterns.push(pattern)
        self.pattern_map = specialization_node_map_put(self.pattern_map, old_id, new_id)
        self.touched_nodes = self.touched_nodes + 1
        return new_id
    }

    micro map_arm(mut self, old_id: i32) -> i32 {
        if old_id < 0 || old_id as usize >= self.source.match_arms.length() {
            return -1
        }
        let cached: i32 = specialization_node_map_find(self.arm_map, old_id)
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
        self.arm_map = specialization_node_map_put(self.arm_map, old_id, new_id)
        self.touched_nodes = self.touched_nodes + 1
        return new_id
    }

    micro map_block(mut self, old_id: i32) -> i32 {
        if old_id < 0 || old_id as usize >= self.source.blocks.length() {
            return -1
        }
        let cached: i32 = specialization_node_map_find(self.block_map, old_id)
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
        self.block_map = specialization_node_map_put(self.block_map, old_id, new_id)
        self.touched_nodes = self.touched_nodes + 1
        return new_id
    }

    micro map_stmt(mut self, old_id: i32) -> i32 {
        if old_id < 0 || old_id as usize >= self.source.statements.length() {
            return -1
        }
        let cached: i32 = specialization_node_map_find(self.stmt_map, old_id)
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
                    ty: ty,
                    has_type: has_type,
                    has_init: has_init,
                    init: self.map_expr(init)
                }
            case Assign { target, value }:
                kind = Assign { target: self.map_expr(target), value: self.map_expr(value) }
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
            case Raise { value }:
                kind = Raise { value: self.map_expr(value) }
            case NestedFunction { function_index }:
                self.failed = true
                kind = Break
            else:
                kind = Break
        }
        let new_id: i32 = self.statements.length() as i32
        self.statements.push(ValkyrieStatement { kind: kind, span: stmt.span })
        self.stmt_map = specialization_node_map_put(self.stmt_map, old_id, new_id)
        self.touched_nodes = self.touched_nodes + 1
        return new_id
    }

    micro map_lambda(mut self, old_function_index: i32) -> i32 {
        if old_function_index < 0 || old_function_index as usize >= self.source.functions.length() {
            self.failed = true
            return -1
        }
        let cached: i32 = specialization_node_map_find(self.function_map, old_function_index)
        if cached >= 0 {
            return cached
        }
        let original: ValkyrieFunction = self.source.functions⁅old_function_index as usize⁆
        if !original.has_body || original.body_block < 0 {
            self.failed = true
            return -1
        }
        let new_index: i32 = self.functions.length() as i32
        self.functions.push(original)
        self.function_sources.push(old_function_index)
        self.function_map = specialization_node_map_put(self.function_map, old_function_index, new_index)
        let new_body: i32 = self.map_block(original.body_block)
        if self.failed || new_body < 0 {
            return -1
        }
        let mut lambda_type_params: ArrayList<utf8> = ArrayList::new(original.type_parameters.length())
        let mut lambda_tp_index: usize = 0
        while lambda_tp_index < original.type_parameters.length() {
            let tp: utf8 = original.type_parameters⁅lambda_tp_index⁆
            if valkan_string_list_index(self.type_params, tp) < 0 {
                lambda_type_params.push(tp)
            }
            lambda_tp_index = lambda_tp_index + 1
        }
        let mut bounds: ArrayList<ValkyrieTypeBound> = ArrayList::new(original.bounds.length())
        let mut bound_index: usize = 0
        while bound_index < original.bounds.length() {
            let bound: ValkyrieTypeBound = original.bounds⁅bound_index⁆
            if valkan_string_list_index(lambda_type_params.to_array(), bound.parameter) >= 0 {
                bounds.push(bound)
            }
            bound_index = bound_index + 1
        }
        self.functions⁅new_index as usize⁆ = project_body_function(original, original.owner_type,
            lambda_type_params.to_array(), bounds.to_array(), new_body)
        self.touched_nodes = self.touched_nodes + 1
        return new_index
    }

    micro map_expr(mut self, old_id: i32) -> i32 {
        if old_id < 0 || old_id as usize >= self.source.expressions.length() {
            return -1
        }
        let cached: i32 = specialization_node_map_find(self.expr_map, old_id)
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
            case Name { path, applied_types }:
                kind = Name { path: path, applied_types: applied_types }
            case LocaleRef { key, arguments }:
                kind = LocaleRef { key: key, arguments: self.map_expr_list(arguments) }
            case PrefixCall { spelling, operator_span, operand }:
                kind = PrefixCall { spelling: spelling, operator_span: operator_span, operand: self.map_expr(operand) }
            case InfixCall { spelling, operator_span, left, right }:
                kind = InfixCall { spelling: spelling, operator_span: operator_span, left: self.map_expr(left), right: self.map_expr(right) }
            case Call { callee, arguments }:
                kind = Call { callee: self.map_expr(callee), arguments: self.map_expr_list(arguments) }
            case Field { object, field }:
                kind = Field { object: self.map_expr(object), field: field }
            case Deref { value, mutable }:
                kind = Deref { value: self.map_expr(value), mutable: mutable }
            case Index { object, index, cardinal }:
                kind = Index { object: self.map_expr(object), index: self.map_expr(index), cardinal: cardinal }
            case Cast { value, ty }:
                kind = Cast { value: self.map_expr(value), ty: ty }
            case StructLiteral { type_name, field_names, field_values }:
                kind = StructLiteral {
                    type_name: type_name,
                    field_names: field_names,
                    field_values: self.map_expr_list(field_values)
                }
            case ArrayLiteral { elements }:
                kind = ArrayLiteral { elements: self.map_expr_list(elements) }
            case TupleLiteral { elements }:
                kind = TupleLiteral { elements: self.map_expr_list(elements) }
            case Lambda { function_index }:
                let mapped_function: i32 = self.map_lambda(function_index)
                if mapped_function < 0 {
                    self.failed = true
                    kind = Missing
                }
                else {
                    kind = Lambda { function_index: mapped_function }
                }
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
            case Interpolation { segments }:
                kind = Interpolation { segments: self.map_expr_list(segments) }
            case InterpolationHole { value }:
                kind = InterpolationHole { value: self.map_expr(value) }
            case Missing:
                kind = Missing
            else:
                kind = Missing
        }
        let new_id: i32 = self.expressions.length() as i32
        self.expressions.push(ValkyrieExpression { kind: kind, span: expr.span, form: expr.form })
        self.expr_map = specialization_node_map_put(self.expr_map, old_id, new_id)
        self.touched_nodes = self.touched_nodes + 1
        return new_id
    }
}


imply ValkyrieAnalyzer {
    micro body_type_argument(self, parameter: utf8) -> Option<TypeId> {
        if parameter.length() == 0 { return None }
        match self._substitution {
            case Some(bound):
                if valkyrie_type_is_self(parameter) { return bound.receiver }
                let slot: i32 = valkan_string_list_index(bound.parameters, parameter)
                if slot >= 0 { return Some(bound.arguments⁅slot as usize⁆) }
            case None: ()
        }
        return None
    }

    micro project_instance_body(mut self, chosen: ValkyrieFunctionSymbol, body: DeclarationId,
        type_params: [utf8]) -> Option<ValkyrieBodySyntax> {
        let module: ValkyrieModule = self._modules⁅chosen.module_index⁆
        let original: ValkyrieFunction = module.functions⁅chosen.function_index⁆
        let mut clone: ValkyrieSpecializeClone = ValkyrieSpecializeClone::new(module, type_params)
        clone.functions.push(original)
        clone.function_sources.push(chosen.function_index as i32)
        let new_body: i32 = if original.has_body { clone.map_block(original.body_block) } else { -1 }
        if clone.failed || (original.has_body && new_body < 0) { return None }
        let owner_type: utf8 = if valkan_string_list_index(type_params, "Self") >= 0 { "Self" } else { original.owner_type }
        clone.functions⁅0⁆ = project_body_function(original, owner_type, [], [], new_body)
        let mut symbols: ArrayList<i32> = ArrayList::new(clone.functions.length())
        symbols.push(body.index as i32)
        let mut i: usize = 1
        while i < clone.functions.length() {
            let source: i32 = self.find_symbol_by_origin(chosen.module_index, clone.function_sources⁅i⁆ as usize)
            if source < 0 { return None }
            let mut symbol: ValkyrieFunctionSymbol = self._symbols⁅source as usize⁆
            symbol.declaration_id = self._symbols.length() as i32
            symbol.type_parameters = clone.functions⁅i⁆.type_parameters
            symbol.is_exported = false
            self._symbols.push(symbol)
            self._symbol_next.push(-1)
            symbols.push(symbol.declaration_id)
            i = i + 1
        }
        self._instances.touched_nodes = self._instances.touched_nodes + clone.touched_nodes
        self._instances.map_slots = self._instances.map_slots + clone.map_slots()
        return Some(ValkyrieBodySyntax {
            expressions: clone.expressions.to_array(), statements: clone.statements.to_array(),
            blocks: clone.blocks.to_array(), patterns: clone.patterns.to_array(), match_arms: clone.match_arms.to_array(),
            functions: clone.functions.to_array(), symbols: symbols.to_array()
        })
    }

    # Candidate matching owns inference and constraint selection. Only closed identities enter the instance table.
    micro ensure_specialized_function(mut self, chosen: ValkyrieFunctionSymbol, params: [utf8],
        instance_key: SpecializationInstanceKey) -> ValkyrieSpecializedTarget {
        if !self._body_costs.active { return self.ensure_specialized_function_inner(chosen, params, instance_key) }
        let started: i64 = self._body_costs.start()
        let value: ValkyrieSpecializedTarget = self.ensure_specialized_function_inner(chosen, params, instance_key)
        let elapsed: i64 = self._body_costs.finish(started)
        self._body_costs.specialization = self._body_costs.specialization + elapsed
        return value
    }

    micro ensure_specialized_function_inner(mut self, chosen: ValkyrieFunctionSymbol, params: [utf8],
        instance_key: SpecializationInstanceKey) -> ValkyrieSpecializedTarget {
        if chosen.module_index >= self._modules.length() || chosen.function_index >= self._modules⁅chosen.module_index⁆.functions.length()
            || chosen.implementation.is_none() || params.length() == 0 { return valkyrie_no_specialized_target() }
        if instance_key.receiver_type.is_some() && !type_table_is_closed(self._hir_types, instance_key.receiver_type.unwrap()) {
            return valkyrie_no_specialized_target()
        }
        let mut i: usize = 0
        while i < instance_key.argument_types.length() {
            if !type_table_is_closed(self._hir_types, instance_key.argument_types⁅i⁆) { return valkyrie_no_specialized_target() }
            i = i + 1
        }
        let contract: bool = chosen.implementation.unwrap().is_contract()
        let target: ValkyrieSpecializedTarget = self.intern_closed_function(chosen, params, instance_key)
        if contract && target.created {
            self.publish_provider_candidates(DeclarationId { index: target.declaration as usize }, target.instance)
        }
        return target
    }

    # Interning neither selects nor expands providers. Contract and implementation
    # share a structural substitution but have independent declaration IDs.
    micro intern_closed_function(mut self, chosen: ValkyrieFunctionSymbol, params: [utf8],
        instance_key: SpecializationInstanceKey) -> ValkyrieSpecializedTarget {
        if params.length() != instance_key.argument_types.length() || chosen.declaration_id as usize != instance_key.declaration.index {
            return valkyrie_no_specialized_target()
        }
        if self._applications.constrained {
            let source: ValkyrieFunction = self._modules⁅chosen.module_index⁆.functions⁅chosen.function_index⁆
            let env: ValkyrieInstanceBindings = ValkyrieInstanceBindings {
                parameters: params, arguments: instance_key.argument_types, projection_owner: None, receiver: instance_key.receiver_type
            }
            self.check_signature_applications(source, chosen.module_index, env)
            if self._failed { return valkyrie_no_specialized_target() }
        }
        match self._instances.lookup(instance_key) {
            case Some(id):
                let prior: ValkyrieSpecializationRecord = self._instances.records⁅id.index⁆
                return ValkyrieSpecializedTarget { declaration: prior.body.index as i32, instance: Some(id), created: false }
            case None: ()
        }
        let decl: ValkyrieFunction = self._modules⁅chosen.module_index⁆.functions⁅chosen.function_index⁆
        if self._instances.records.length() >= self._instances.limit {
            if self._stage_log { self._instances.trace_limit(instance_key) }
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.specialization_limit",
                "",
                [DiagnosticArgument { name: "symbol", value: chosen.symbol }],
                chosen.module_index,
                decl.span
            )
            return valkyrie_no_specialized_target()
        }
        # Reserve identity before inspecting the body. A recursive demand reuses
        # this record; a filtered provider needs no node projection at all.
        let body: DeclarationId = DeclarationId { index: self._symbols.length() }
        let mut symbol: ValkyrieFunctionSymbol = chosen
        symbol.declaration_id = body.index as i32
        symbol.type_parameters = []
        symbol.is_exported = false
        self._symbols.push(symbol)
        self._symbol_next.push(-1)
        let instance: ItemInstanceId = self._instances.intern(instance_key, body)
        self._instance_bodies.schedule(instance, body, params)
        return ValkyrieSpecializedTarget { declaration: symbol.declaration_id, instance: Some(instance), created: true }
    }

    micro specialize_target(mut self, chosen: ValkyrieFunctionSymbol, receiver: Option<TypeId>, selected: ValkyrieCandidateMatch) -> ValkyrieSpecializedTarget {
        return self.ensure_specialized_function(chosen, chosen.type_parameters, SpecializationInstanceKey {
            declaration: DeclarationId { index: chosen.declaration_id as usize }, receiver_type: receiver,
            argument_types: selected.arguments, evidence: selected.proofs
        })
    }

    micro specialize_default_target(mut self, chosen: ValkyrieFunctionSymbol, receiver: TypeId,
        inherited: ValkyrieDefaultCandidate, selected: ValkyrieCandidateMatch) -> ValkyrieSpecializedTarget {
        let method: [utf8] = self._modules⁅chosen.module_index⁆.functions⁅chosen.function_index⁆.type_parameters
        if method.length() != selected.arguments.length() { return valkyrie_no_specialized_target() }
        let outer: ValkyrieInstanceBindings = inherited.environment
        let offset: usize = outer.parameters.length()
        if offset != outer.arguments.length() { return valkyrie_no_specialized_target() }
        let mut params: ArrayList<utf8> = ArrayList::new(offset + method.length())
        let mut args: ArrayList<TypeId> = ArrayList::new(offset + method.length())
        let mut i: usize = 0
        while i < offset {
            params.push(outer.parameters⁅i⁆)
            args.push(outer.arguments⁅i⁆)
            i = i + 1
        }
        i = 0
        while i < method.length() {
            params.push(method⁅i⁆)
            args.push(selected.arguments⁅i⁆)
            i = i + 1
        }
        # Self occupies the first slot. Method proofs refer to the trailing method binders.
        let mut proofs: ArrayList<ValkyrieConstraintEvidence> = ArrayList::new(selected.proofs.length() + 1)
        proofs.push(inherited.proof)
        i = 0
        while i < selected.proofs.length() {
            let proof: ValkyrieConstraintEvidence = selected.proofs⁅i⁆
            proofs.push(ValkyrieConstraintEvidence {
                parameter_index: proof.parameter_index + (offset as i32),
                trait_declaration: proof.trait_declaration, implementation: proof.implementation
            })
            i = i + 1
        }
        return self.ensure_specialized_function(chosen, params.to_array(), SpecializationInstanceKey {
            declaration: DeclarationId { index: chosen.declaration_id as usize }, receiver_type: Some(receiver),
            argument_types: args.to_array(), evidence: proofs.to_array()
        })
    }
}
