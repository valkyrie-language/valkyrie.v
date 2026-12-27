namespace nyar.test;

using nyar.analysis.model;
using nyar.analysis.floating;
using nyar.analysis.integer.{MagnitudeFacts, IntegerFacts, IntegerDomain, signed};
using nyar.analysis.integer.{IntegerMagnitude};
using std.collection.{ArrayList};

private micro probe_commit(scope: ModelScope, publication: ModelPublication, inner: ModelDeclarationId, facts: ModelSet, saved: ArrayList<ModelPublication>, violations: ArrayList<AnalysisValueId>) -> bool {
    return stage_model_fact(publication, ModelAppend { apply: micro(key: AnalysisValueId) -> unit {
        if analysis_value_available(key) || scope.origin(key).is_some() { violations.push(key) }
        if scope.declare(membership("sample.commit", facts)) { violations.push(key) }
        if scope.apply(inner, []).is_some() { violations.push(key) }
        if facts.include(publication) { violations.push(key) }
        saved.push(publication)
    } })
}

micro analysis_scope_probe() -> i64 {
    let mut scope: ModelScope = ModelScope::new()
    let mut other: ModelScope = ModelScope::new()
    let source: AnalysisValueId = scope.fresh_value()
    let foreign: AnalysisValueId = other.fresh_value()
    if same_analysis_value(source, foreign) || !same_analysis_value(source, source) { return -23 }
    let unary: ModelConstructor = ModelConstructor { path: "sample.use", arity: 1,
        run: micro(publication: ModelPublication, inputs: [AnalysisValueId]) -> bool { return true }
    }
    scope.declare(unary)
    let consumer: ModelDeclarationId = scope.resolve("sample.use", 1).unwrap()
    let saved: ArrayList<ModelPublication> = ArrayList::new(0)
    let facts: ModelSet = ModelSet::new()
    scope.declare(ModelConstructor { path: "sample.reject", arity: 0,
        run: micro(publication: ModelPublication, inputs: [AnalysisValueId]) -> bool {
            saved.push(publication)
            let key: AnalysisValueId = publication.key
            if !facts.include(publication) || facts.members.length() != 0 { return true }
            if facts.contains_value(key) || scope.apply(consumer, [key]).is_some() { return true }
            return false
        }
    })
    let reject: ModelDeclarationId = scope.resolve("sample.reject", 0).unwrap()
    if scope.apply(reject, []).is_some() || saved.length() != 1 { return -1 }
    let rejected: AnalysisValueId = saved⁅0⁆.key
    if facts.include(saved⁅0⁆) || facts.members.length() != 0 { return -13 }
    other.declare(unary)
    if scope.apply(other.resolve("sample.use", 1).unwrap(), [source]).is_some() { return -14 }
    if facts.contains_value(rejected) || scope.origin(rejected).is_some() || scope.apply(consumer, [rejected]).is_some() { return -2 }
    if scope.apply(consumer, [foreign]).is_some() { return -3 }
    let mut initial: [AnalysisValueId] = [source]
    let model: AnalysisModelId = scope.apply(consumer, initial).unwrap()
    if same_analysis_value(rejected, model.value) { return -4 }
    initial⁅0⁆ = foreign
    let mut returned: [AnalysisValueId] = model.inputs
    returned⁅0⁆ = foreign
    let mut observed: [AnalysisValueId] = scope.origin(model.value).unwrap().inputs
    if !same_analysis_value(observed⁅0⁆, source) { return -5 }
    observed⁅0⁆ = foreign
    if !same_analysis_value(scope.origin(model.value).unwrap().inputs⁅0⁆, source) { return -6 }
    scope.declare(unary)
    if scope.resolve("sample.use", 1).is_some() || scope.apply(consumer, [source]).is_some() { return -7 }
    if scope.origin(model.value).is_none() || scope.origin(source).is_some() { return -8 }
    let mut values: MagnitudeFacts = MagnitudeFacts::new()
    let mut limbs: [u32] = [24]
    let input: AnalysisValueId = values.record(scope, IntegerMagnitude { limbs: limbs, bit_length: 5 })
    limbs⁅0⁆ = 25
    let mut result: [u32] = values.lookup(input).unwrap().limbs
    if result⁅0⁆ != 24 { return -9 }
    result⁅0⁆ = 26
    if values.width(input).unwrap() != 24 { return -10 }
    let formats: FloatingFacts = FloatingFacts::new()
    scope.declare(binary_parameters(values, formats))
    let binary: ModelDeclarationId = scope.resolve("floating.binary", 2).unwrap()
    let three: AnalysisValueId = values.record(scope, IntegerMagnitude { limbs: [3], bit_length: 2 })
    let invalid: AnalysisValueId = values.record(scope, IntegerMagnitude { limbs: [1], bit_length: 1 })
    if scope.apply(binary, [three, invalid]).is_some() || scope.apply(binary, [source, input]).is_some() { return -11 }
    let custom: AnalysisModelId = scope.apply(binary, [three, input]).unwrap()
    let format: FloatingDomain = formats.lookup_value(custom.value).unwrap()
    if format.exponent_bits != 3 || format.precision != 24 { return -12 }
    let integers: IntegerFacts = IntegerFacts::new()
    let domain: IntegerDomain = signed(3).unwrap()
    scope.declare(ModelConstructor { path: "sample.inner", arity: 0,
        run: micro(publication: ModelPublication, inputs: [AnalysisValueId]) -> bool {
            saved.push(publication)
            return facts.include(publication) && integers.record(publication, domain)
        }
    })
    let inner: ModelDeclarationId = scope.resolve("sample.inner", 0).unwrap()
    scope.declare(ModelConstructor { path: "sample.outer", arity: 0,
        run: micro(publication: ModelPublication, inputs: [AnalysisValueId]) -> bool {
            saved.push(publication)
            if !facts.include(publication) || !integers.record(publication, domain) || !formats.record(publication, format) { return false }
            if scope.apply(inner, []).is_none() { return false }
            scope.declare(membership("sample.outer", facts))
            return true
        }
    })
    let outer: ModelDeclarationId = scope.resolve("sample.outer", 0).unwrap()
    if scope.apply(outer, []).is_some() || saved.length() != 3 { return -15 }
    if scope.resolve("sample.outer", 0).is_some() || scope.origin(saved⁅1⁆.key).is_some() { return -16 }
    let published: AnalysisValueId = saved⁅2⁆.key
    if !facts.contains_value(published) || integers.lookup_value(published).unwrap().width != 3 { return -17 }
    if scope.origin(published).is_none() { return -18 }
    if integers.record(saved⁅2⁆, domain) || formats.record(saved⁅1⁆, format) || facts.include(saved⁅2⁆) { return -19 }
    if facts.members.length() != 1 || integers.entries.length() != 1 || formats.entries.length() != 1 { return -20 }
    let violations: ArrayList<AnalysisValueId> = ArrayList::new(0)
    scope.declare(ModelConstructor { path: "sample.commit", arity: 0,
        run: micro(publication: ModelPublication, inputs: [AnalysisValueId]) -> bool {
            return probe_commit(scope, publication, inner, facts, saved, violations)
        }
    })
    let commit: ModelDeclarationId = scope.resolve("sample.commit", 0).unwrap()
    let committed: AnalysisModelId = scope.apply(commit, []).unwrap()
    if violations.length() != 0 || saved.length() != 4 || !same_analysis_value(saved⁅3⁆.key, committed.value) { return -21 }
    if !scope.declare(membership("sample.after", facts)) || scope.apply(inner, []).is_none() { return -22 }
    return 42
}

[test]
micro model_results_publish_only_after_success() {
    if analysis_scope_probe() != 42 { panic("invalid analysis result publication") }
}
