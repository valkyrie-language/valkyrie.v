namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.hir.{DeclarationId};
using std.collection.{ArrayList, HashMap};
using std.data.text.valkyrie;
using std.types.{Option, Some, None};

structure CheckedInstanceBody {
    instance: ItemInstanceId
    syntax: ValkyrieBodySyntax
    facts: ValkyrieModuleAnnotation
}

unite InstanceBodyState {
    PendingBody
    CheckingBody
    CheckedBody
    [constructor] FailedBody { error: ValkyrieCompileError }
}

class InstanceBodyWork {
    parameters: [utf8]
    state: InstanceBodyState
}

class InstanceBodies {
    by_callable: HashMap<usize, ItemInstanceId>
    items: ArrayList<InstanceBodyWork>
    checked: ArrayList<CheckedInstanceBody>
}

imply InstanceBodies {
    micro new() -> Self {
        return InstanceBodies { by_callable: HashMap::new(0), items: ArrayList::new(0), checked: ArrayList::new(0) }
    }

    micro schedule(mut self, id: ItemInstanceId, body: DeclarationId, parameters: [utf8]) -> unit {
        self.by_callable.insert(body.index, id)
        self.items.push(InstanceBodyWork { parameters: parameters, state: PendingBody })
    }
}

imply ValkyrieAnalyzer {
    micro select_source_body(mut self, index: usize) -> unit {
        let source: ValkyrieModule = self._modules⁅index⁆
        self._current_module = index
        self._substitution = None
        self._hir_type_text_ids = ValkyrieNameTable::new(0)
        self._body = ValkyrieBodySyntax {
            expressions: source.expressions, statements: source.statements, blocks: source.blocks,
            patterns: source.patterns, match_arms: source.match_arms, functions: source.functions,
            symbols: self._module_function_symbols⁅index⁆
        }
    }

    micro body_bindings(self, id: ItemInstanceId) -> ValkyrieInstanceBindings {
        let key: SpecializationInstanceKey = self._instances.records⁅id.index⁆.key
        return ValkyrieInstanceBindings { parameters: self._instance_bodies.items⁅id.index⁆.parameters,
            arguments: key.argument_types, projection_owner: None, receiver: key.receiver_type }
    }

    micro check_instance_body(mut self, id: ItemInstanceId) -> unit {
        if !self._body_costs.active { self.check_instance_body_inner(id); return }
        let started: i64 = self._body_costs.start()
        self.check_instance_body_inner(id)
        let elapsed: i64 = self._body_costs.finish(started)
        self._body_costs.instances = self._body_costs.instances + elapsed
    }

    micro check_instance_body_inner(mut self, id: ItemInstanceId) -> unit {
        let mut work: InstanceBodyWork = self._instance_bodies.items⁅id.index⁆
        match work.state {
            case PendingBody: work.state = CheckingBody
            case FailedBody { error }:
                self._error = error
                self._failed = true
                return
            else: return
        }
        let record: ValkyrieSpecializationRecord = self._instances.records⁅id.index⁆
        let symbol: ValkyrieFunctionSymbol = self._symbols⁅record.key.declaration.index⁆
        let scope: usize = symbol.module_index
        let bindings: ValkyrieInstanceBindings = self.body_bindings(id)
        match self.project_instance_body(symbol, record.body, bindings.parameters) {
            case None:
                let decl: ValkyrieFunction = self._modules⁅scope⁆.functions⁅symbol.function_index⁆
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.generic_specialization_failed", "",
                    [DiagnosticArgument { name: "callee", value: symbol.symbol }], scope, decl.span)
            case Some(syntax):
                self._current_module = scope
                self._body = syntax
                self._substitution = Some(bindings)
                self._hir_type_text_ids = ValkyrieNameTable::new(0)
                self.begin_body_annotations()
                self.check_function(scope, 0)
                self._substitution = None
                self._hir_type_text_ids = ValkyrieNameTable::new(0)
                if !self._failed {
                    self._instance_bodies.checked.push(CheckedInstanceBody { instance: id, syntax: syntax, facts: self.current_annotations() })
                    work.state = CheckedBody
                    return
                }
        }
        work.state = FailedBody { error: self._error }
    }
}
