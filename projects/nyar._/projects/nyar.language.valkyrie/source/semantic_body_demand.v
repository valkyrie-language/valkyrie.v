namespace nyar.language.valkyrie;

using nyar;
using std.io;
using nyar.language.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;
using std.collection.{ArrayList, HashMap};
using std.data.text.valkyrie;
using std.types.{Option, Some, None};

# Exclusive elapsed time on the single analysis thread. Each scope starts
# with all completed intervals removed. Its children settle before it finishes,
# so recursion and nested queries cannot charge the same interval twice.
class BodyCosts {
    active: bool
    charged: i64
    binding: i64
    lookup: i64
    calls: i64
    matching: i64
    fields: i64
    specialization: i64
    instances: i64
}

imply BodyCosts {
    micro new() -> Self {
        return BodyCosts { active: false, charged: 0, binding: 0, lookup: 0,
            calls: 0, matching: 0, fields: 0, specialization: 0, instances: 0 }
    }

    micro start(self) -> i64 { return std.io.monotonic_ns() - self.charged }

    micro finish(mut self, started: i64) -> i64 {
        let elapsed: i64 = std.io.monotonic_ns() - self.charged - started
        self.charged = self.charged + elapsed
        return elapsed
    }

    micro report(self, visited: usize) -> unit {
        valkyrie_stage_trace("valkyrie.stage body_cost_ns visited={visited} binding={self.binding} lookup={self.lookup} calls={self.calls} matching={self.matching} fields={self.fields} specialization={self.specialization} instances={self.instances} charged={self.charged}")
    }
}

# An adapter may request bodies for the current input. It gets no callable
# IDs and cannot replace a declaration or resolve an overload.
structure ProviderBodyQuery {
    reads: SessionReads
    required: micro(mut SessionReads, ProviderConditions) -> bool
}

# A work list local to one analysis. Only the binder adds edges, using the
# selected declaration (including a closed instance), never an operator name.
class ValkyrieBodyDemand {
    root: Option<utf8>
    intent: SessionDemand
    roots: ArrayList<DeclarationId>
    selected: ArrayList<bool>
    pending: ArrayList<DeclarationId>
    body_query: Option<ProviderBodyQuery>
    # Declaration -> relation slots, independent of body demand.
    providers: HashMap<usize, ArrayList<usize>>
}

imply ValkyrieBodyDemand {
    micro all() -> Self {
        return ValkyrieBodyDemand { root: None, intent: FullCheck, roots: ArrayList::new(0), selected: ArrayList::new(0), pending: ArrayList::new(0), body_query: None, providers: HashMap::new(0) }
    }

    micro from_package(root: utf8, intent: SessionDemand) -> Self {
        return ValkyrieBodyDemand { root: Some(root), intent: intent, roots: ArrayList::new(0), selected: ArrayList::new(0), pending: ArrayList::new(0), body_query: None, providers: HashMap::new(0) }
    }

    micro provider_required(mut self, conditions: ProviderConditions) -> bool {
        match self.body_query {
            case Some(query):
                let mut reads: SessionReads = query.reads
                return query.required(reads, conditions)
            case None: return true
        }
    }

    micro add_provider(mut self, contract: DeclarationId, relation: usize) -> unit {
        let mut slots: ArrayList<usize> = match self.providers.get(contract.index) {
            case Some(existing): existing
            case None:
                let fresh: ArrayList<usize> = ArrayList::new(1)
                self.providers.insert(contract.index, fresh)
                fresh
        }
        slots.push(relation)
    }

    micro includes(self, id: DeclarationId) -> bool {
        return self.root.is_none() || (id.index < self.selected.length() && self.selected⁅id.index⁆)
    }

    micro request(mut self, id: DeclarationId) -> unit {
        if self.includes(id) { return }
        while self.selected.length() <= id.index { self.selected.push(false) }
        self.selected⁅id.index⁆ = true
        self.pending.push(id)
    }
}

micro valkyrie_entry_attribute(decl: ValkyrieFunction, name: utf8) -> bool {
    let mut index: usize = 0
    while index < decl.attributes.length() {
        if decl.attributes⁅index⁆.name == name { return true }
        index = index + 1
    }
    return false
}

imply ValkyrieAnalyzer {
    micro entry_matches(self, symbol: ValkyrieFunctionSymbol, decl: ValkyrieFunction, intent: SessionDemand) -> bool {
        match intent {
            case LibraryExports: return symbol.is_exported
            case ProgramEntry: return valkyrie_entry_attribute(decl, "main")
            case AllTests: return valkyrie_entry_attribute(decl, "test")
            case NamedEntry { name }:
                return !symbol.is_private && symbol.owner_type == "" && self.entry_name_matches(symbol, name)
            case NamedTest { name }:
                return valkyrie_entry_attribute(decl, "test") && self.entry_name_matches(symbol, name)
            else: return false
        }
    }

    micro entry_name_matches(self, symbol: ValkyrieFunctionSymbol, name: utf8) -> bool {
        return name != "" && (name == symbol.name || name == self.function_base_symbol(symbol.module_index, symbol.function_index))
    }

    micro seed_package_bodies(mut self) -> unit {
        if self._demand.root.is_none() { return }
        let root: utf8 = self._demand.root.unwrap()
        let intent: SessionDemand = self._demand.intent
        let mut unique: bool = true
        let mut label: utf8 = ""
        match intent {
            case NoEntries: return
            case LibraryExports: unique = false
            case ProgramEntry: label = "main"
            case AllTests:
                unique = false
                label = "test"
            case NamedEntry { name }: label = name
            case NamedTest { name }: label = name
            else:
                self.fail_at_with_arguments(Bind, "valkyrie.bind.missing_demand", "", [], self._units.length(), ValkyrieSpan { start: 0, stop: 0 })
                return
        }
        let mut found: bool = false
        let mut index: usize = 0
        while index < self._symbols.length() {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅index⁆
            if self._unit_package_ids⁅symbol.module_index⁆ == root {
                let decl: ValkyrieFunction = self._modules⁅symbol.module_index⁆.functions⁅symbol.function_index⁆
                if self.entry_matches(symbol, decl, intent) {
                    if found && unique {
                        self.fail_at_with_arguments(Bind, "valkyrie.bind.ambiguous_entry", "",
                            [DiagnosticArgument { name: "entry", value: label }], symbol.module_index, decl.span)
                        return
                    }
                    if !decl.has_body || symbol.type_parameters.length() != 0 || symbol.has_self {
                        self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_entry", "",
                            [DiagnosticArgument { name: "entry", value: symbol.symbol }], symbol.module_index, decl.span)
                        return
                    }
                    found = true
                    let id: DeclarationId = DeclarationId { index: index }
                    self._demand.roots.push(id)
                    self._demand.request(id)
                    let signature: OpenSignature = self.candidate_signature(symbol, None)
                    let mut p: usize = 0
                    while p < signature.parameters.length() {
                        if type_table_is_utf8(self._hir_types, signature.parameters⁅p⁆) {
                            self.request_utf8_boundary(symbol.module_index, false)
                        }
                        p = p + 1
                    }
                }
            }
            index = index + 1
        }
        if !found && (unique || label != "") {
            self.fail_at_with_arguments(Bind, "valkyrie.bind.missing_entry", "",
                [DiagnosticArgument { name: "entry", value: label }], self._units.length(), ValkyrieSpan { start: 0, stop: 0 })
        }
    }

    micro begin_body_annotations(mut self) -> unit {
        let module: ValkyrieBodySyntax = self._body
        self._local_bindings = valkyrie_local_bindings(module.expressions.length(), module.statements.length(), module.functions.length())
        self._flags = []
        self._flag_reads = None
        let mut types: ArrayList<ValkyrieCheckedType> = ArrayList::new(module.expressions.length())
        while types.length() < module.expressions.length() { types.push(valkyrie_type_syntax("")) }
        self._expr_types = types.to_array()
        self._literals = LiteralFacts::new()
        let mut returns: ArrayList<ValkyrieCheckedType> = ArrayList::new(module.functions.length())
        while returns.length() < module.functions.length() { returns.push(valkyrie_type_syntax("")) }
        self._closure_returns = returns.to_array()
        self._field_projections = None
        self._writes = None
        self._call_declarations = self.make_unbound_declaration_ids(module.expressions.length())
        self._function_value_declarations = self.make_unbound_declaration_ids(module.expressions.length())
        self._loop_bindings = []
        let mut indirect: ArrayList<bool> = ArrayList::new(module.expressions.length())
        let mut indirect_index: usize = 0
        while indirect_index < module.expressions.length() {
            indirect.push(false)
            indirect_index = indirect_index + 1
        }
        self._indirect_calls = indirect.to_array()
        self._constructions = None
        self._exhaustive_matches = None
        self._non_fallthrough_loops = None
        let mut variants: ArrayList<Option<BoundVariantPattern>> = ArrayList::new(module.patterns.length())
        while variants.length() < module.patterns.length() { variants.push(None) }
        self._pattern_variants = variants.to_array()
        let mut literals: ArrayList<Option<HirPatternValue>> = ArrayList::new(module.patterns.length())
        while literals.length() < module.patterns.length() { literals.push(None) }
        self._pattern_literals = literals.to_array()
        self._method_receivers = valkan_filled_i32(module.expressions.length(), -1)
    }

    micro current_annotations(self) -> ValkyrieModuleAnnotation {
        return ValkyrieModuleAnnotation {
            flags: self._flags,
            flag_reads: self._flag_reads,
            locals: self._local_bindings,
            expr_types: self._expr_types,
            literals: self._literals,
            closure_returns: self._closure_returns,
            field_projections: self._field_projections,
            writes: self._writes,
            call_declarations: self._call_declarations,
            function_value_declarations: self._function_value_declarations,
            loop_bindings: self._loop_bindings,
            indirect_calls: self._indirect_calls,
            constructions: self._constructions,
            pattern_variants: self._pattern_variants,
            exhaustive_matches: self._exhaustive_matches,
            non_fallthrough_loops: self._non_fallthrough_loops,
            pattern_literals: self._pattern_literals,
            method_receivers: self._method_receivers
        }
    }

    micro restore_annotations(mut self, annotation: ValkyrieModuleAnnotation) -> unit {
        self._flags = annotation.flags
        self._flag_reads = annotation.flag_reads
        self._local_bindings = annotation.locals
        self._expr_types = annotation.expr_types
        self._literals = annotation.literals
        self._closure_returns = annotation.closure_returns
        self._field_projections = annotation.field_projections
        self._writes = annotation.writes
        self._call_declarations = annotation.call_declarations
        self._function_value_declarations = annotation.function_value_declarations
        self._loop_bindings = annotation.loop_bindings
        self._indirect_calls = annotation.indirect_calls
        self._constructions = annotation.constructions
        self._pattern_variants = annotation.pattern_variants
        self._exhaustive_matches = annotation.exhaustive_matches
        self._non_fallthrough_loops = annotation.non_fallthrough_loops
        self._pattern_literals = annotation.pattern_literals
        self._method_receivers = annotation.method_receivers
    }

    micro check_pending_bodies(mut self) -> unit {
        let mut cursor: usize = 0
        if self._demand.root.is_none() {
            # A full check reaches every instance, including newly discovered callees.
            while cursor < self._instances.records.length() && !self._failed {
                self.check_instance_body(self._instances.records⁅cursor⁆.instance)
                cursor = cursor + 1
            }
            return
        }
        let started: i64 = if self._stage_log { std.io.monotonic() } else { 0 }
        self._body_costs.active = self._stage_log
        # Geometric checkpoints, independent of the number of functions in a module.
        let mut checkpoint: usize = 1
        while cursor < self._demand.pending.length() && !self._failed {
            if self._stage_log && cursor == checkpoint {
                valkyrie_stage_trace("valkyrie.stage bodies {std.io.monotonic() - started}ms visited={cursor} requested={self._demand.pending.length()} instances={self._instances.records.length()} types={self._hir_types.records.length()} calls={self._prof_call_count} methods={self._prof_method_count}")
                self._body_costs.report(cursor)
                checkpoint = checkpoint * 2
            }
            let id: DeclarationId = self._demand.pending⁅cursor⁆
            cursor = cursor + 1
            match self._instance_bodies.by_callable.get(id.index) {
                case Some(instance):
                    self.check_instance_body(instance)
                    continue
                case None: ()
            }
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅id.index⁆
            let module_index: usize = symbol.module_index
            # Nested functions are checked with their enclosing frame and substitution.
            if self._modules⁅module_index⁆.functions⁅symbol.function_index⁆.is_lambda { continue }
            if symbol.type_parameters.length() == 0 {
                self.publish_provider_candidates(id, None)
                if self._failed { break }
            }
            self.select_source_body(module_index)
            self.restore_annotations(self._annotations⁅module_index⁆)
            self.check_function(module_index, symbol.function_index)
            self._annotations⁅module_index⁆ = self.current_annotations()
        }
        self._body_costs.active = false
        if self._stage_log { self._body_costs.report(cursor) }
        if self._stage_log {
            valkyrie_stage_trace("valkyrie.stage bodies.end {std.io.monotonic() - started}ms visited={cursor} requested={self._demand.pending.length()} instances={self._instances.records.length()}")
            let unique: usize = self._instances.records.length()
            let hits: usize = self._instances.reused
            valkyrie_stage_trace("valkyrie.stage specialization resolved={unique + hits} unique={unique} hits={hits} checked={self._instance_bodies.checked.length()} nodes={self._instances.touched_nodes} map_slots={self._instances.map_slots}")
        }
    }
}
