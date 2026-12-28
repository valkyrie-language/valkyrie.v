namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.{TargetField, target_field};
using std.types.{Option};
using std.collection.{ArrayList};
using std.data.text.valkyrie;

# The target receives predicates, never the module's expression table.
unite ProviderRequirement {
    [constructor]
    TargetEquals { field: TargetField, value: utf8 }
    [constructor]
    FeatureEnabled { feature: utf8 }
    [constructor]
    HostEquals { contract: utf8 }
}

structure ProviderConditions {
    valid: bool
    requirements: [ProviderRequirement]
}

private micro read_provider_when(module: ValkyrieModule, argument: ValkyrieAttributeArgument, mut out: ArrayList<ProviderRequirement>) -> bool {
    let field: Option<TargetField> = target_field(argument.label)
    let value: utf8 = attribute_string(module, argument)
    if field.is_none() || value.length() == 0 { return false }
    out.push(TargetEquals { field: field.unwrap(), value: value })
    return true
}

# Repeating a condition in a scope has no implicit conjunction or disjunction.
private micro read_provider_scope(module: ValkyrieModule, attributes: [ValkyrieAttribute], mut out: ArrayList<ProviderRequirement>) -> bool {
    let mut seen_when: bool = false
    let mut seen_gate: bool = false
    let mut i: usize = 0
    while i < attributes.length() {
        let attr: ValkyrieAttribute = attributes⁅i⁆
        i = i + 1
        if attr.name == "when" {
            if seen_when || attr.arguments.length() != 1 { return false }
            if !read_provider_when(module, attr.arguments⁅0⁆, out) { return false }
            seen_when = true
        }
        if attr.name == "gate" {
            if seen_gate || attr.arguments.length() != 1 { return false }
            let argument: ValkyrieAttributeArgument = attr.arguments⁅0⁆
            let value: utf8 = attribute_string(module, argument)
            if value.length() == 0 { return false }
            if argument.label == "feature" { out.push(FeatureEnabled { feature: value }) }
            else if argument.label == "host_abi" { out.push(HostEquals { contract: value }) }
            else { return false }
            seen_gate = true
        }
    }
    return true
}

micro provider_attribute_conditions(module: ValkyrieModule, attributes: [ValkyrieAttribute]) -> ProviderConditions {
    let mut requirements: ArrayList<ProviderRequirement> = ArrayList::new(0)
    if !read_provider_scope(module, module.file_attributes, requirements)
        || !read_provider_scope(module, attributes, requirements) {
        return ProviderConditions { valid: false, requirements: [] }
    }
    return ProviderConditions { valid: true, requirements: requirements.to_array() }
}

micro provider_declaration_conditions(module: ValkyrieModule, slot: usize) -> ProviderConditions {
    if slot >= module.functions.length() { return ProviderConditions { valid: false, requirements: [] } }
    return provider_attribute_conditions(module, module.functions⁅slot⁆.attributes)
}

imply ValkyrieAnalyzer {
    micro provider_conditions(self, provider_symbol: ValkyrieFunctionSymbol) -> ProviderConditions {
        let invalid: ProviderConditions = ProviderConditions { valid: false, requirements: [] }
        let origin: usize = provider_symbol.module_index
        let slot: usize = provider_symbol.function_index
        if origin >= self._modules.length() || provider_symbol.declaration_id < 0 { return invalid }
        if self.find_symbol_by_origin(origin, slot) != provider_symbol.declaration_id { return invalid }
        return provider_declaration_conditions(self._modules⁅origin⁆, slot)
    }
}
