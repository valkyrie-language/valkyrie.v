namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.type_table;
using nyar.analysis.model;
using nyar.analysis.integer;
using nyar.analysis.integer.{IntegerMagnitude};
using nyar.analysis.floating;
using std.collection.{ArrayList};
using std.data.text.valkyrie;
using std.types.{Option, Some, None};

# Tool declarations belong to this analysis only. No target package imports the tool.
micro install_analysis_scope(mut scope: ModelScope, types: TypeTable, magnitudes: MagnitudeFacts) -> bool {
    if !install_integer_models(scope, magnitudes, types.integers) { return false }
    if !install_floating_models(scope, types.floating) { return false }
    if !scope.declare(binary_parameters(magnitudes, types.floating)) { return false }
    if !scope.declare(membership("logic.boolean", types.truth)) { return false }
    if !scope.declare(membership("core.unit_value", types.unit_values)) { return false }
    if !scope.declare(membership("core.void_value", types.void_values)) { return false }
    if !scope.declare(membership("core.dynamic_value", types.dynamic_values)) { return false }
    if !scope.declare(membership("core.null_value", types.null_values)) { return false }
    if !scope.declare(membership("text.character", types.characters)) { return false }
    if !scope.declare(membership("text.text_value", types.text_values)) { return false }
    if !scope.declare(membership("text.utf8_value", types.utf8_values)) { return false }
    return scope.declare(membership("text.utf16_value", types.utf16_values))
}

# The tool installs declarations into each fresh binding environment. Only
# extensions that need a particular relation request it from the environment.
class ValkyrieModelBindings {
    installed: bool
    scope: ModelScope
    literals: MagnitudeFacts
    integers: IntegerFacts
    literal_fallbacks: ModelSet
    floating_defaults: ModelSet
}

imply ValkyrieModelBindings {
    micro new(types: TypeTable) -> Self {
        let mut scope: ModelScope = ModelScope::new()
        let literals: MagnitudeFacts = MagnitudeFacts::new()
        let mut installed: bool = install_analysis_scope(scope, types, literals)
        let fallbacks: ModelSet = ModelSet::new()
        let integers: IntegerFacts = types.integers
        installed = installed && scope.declare(ModelConstructor {
            path: "literal.fallback", arity: 1,
            run: micro(publication: ModelPublication, arguments: [AnalysisValueId]) -> bool {
                if fallbacks.contains_value(arguments⁅0⁆) { return false }
                match integers.lookup_value(arguments⁅0⁆) {
                    case None: return false
                    case Some(domain):
                        if domain.signed { return false }
                        return integers.record(publication, domain) && fallbacks.include(publication)
                }
            }
        })
        let defaults: ModelSet = ModelSet::new()
        let floating: FloatingFacts = types.floating
        installed = installed && scope.declare(ModelConstructor {
            path: "literal.floating_default", arity: 1,
            run: micro(publication: ModelPublication, arguments: [AnalysisValueId]) -> bool {
                if defaults.contains_value(arguments⁅0⁆) { return false }
                match floating.lookup_value(arguments⁅0⁆) {
                    case None: return false
                    case Some(domain):
                        return floating.record(publication, domain) && defaults.include(publication)
                }
            }
        })
        return ValkyrieModelBindings { installed: installed, scope: scope, literals: literals, integers: integers, literal_fallbacks: fallbacks, floating_defaults: defaults }
    }

    micro declare(mut self, constructor: ModelConstructor) -> unit {
        self.installed = self.installed && self.scope.declare(constructor)
    }

    micro integer_input(self, value: AnalysisValueId) -> Option<IntegerDomain> {
        return self.integers.lookup(self.scope.origin(value))
    }

    micro magnitude_input(self, value: AnalysisValueId) -> Option<IntegerMagnitude> {
        return self.literals.lookup(value)
    }
}

structure AnalysisExtension {
    install: micro(ValkyrieModelBindings) -> unit
}

imply ValkyrieModelBindings {
    micro install_analysis(mut self, extensions: [AnalysisExtension]) -> unit {
        let mut i: usize = 0
        while i < extensions.length() {
            let extension: AnalysisExtension = extensions⁅i⁆
            extension.install(self)
            i = i + 1
        }
    }

    micro analysis_argument(mut self, module: ValkyrieModule, id: i32) -> Option<AnalysisValueId> {
        if id < 0 || id as usize >= module.expressions.length() { return None }
        let expression: ValkyrieExpression = module.expressions⁅id as usize⁆
        if !valkyrie_function_form_is_ordinary(expression.form) { return None }
        match expression.kind {
            case IntegerLiteral { value }:
                if valkyrie_has_integer_suffix(value) { return None }
                match valkyrie_integer_magnitude(value) {
                    case None: return None
                    case Some(number): return Some(self.literals.record(self.scope, number))
                }
            case Call { callee, arguments }:
                let path: utf8 = attribute_path(module, callee)
                let target: Option<ModelDeclarationId> = self.scope.resolve(path, arguments.length())
                if target.is_none() { return None }
                let mut inputs: ArrayList<AnalysisValueId> = ArrayList::new(arguments.length())
                let mut i: usize = 0
                while i < arguments.length() {
                    match self.analysis_argument(module, arguments⁅i⁆) {
                        case Some(input): inputs.push(input)
                        case None: return None
                    }
                    i = i + 1
                }
                match self.scope.apply(target.unwrap(), inputs.to_array()) {
                    case Some(result):
                        if !self.installed { return None }
                        return Some(result.value)
                    case None: return None
                }
            else: return None
        }
    }

    micro evaluate_model(mut self, module: ValkyrieModule, attr: ValkyrieAttribute) -> Option<AnalysisModelId> {
        if attr.arguments.length() != 1 || attr.arguments⁅0⁆.label.length() != 0 { return None }
        match self.analysis_argument(module, attr.arguments⁅0⁆.expression) {
            case Some(value): return self.scope.origin(value)
            case None: return None
        }
    }
}
