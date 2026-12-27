namespace nyar.analysis.integer;

using nyar.analysis.integer;
using nyar.analysis.model;
using std.collection.{ArrayList};
using std.types.{Option, Some, None};

structure IntegerFact {
    model: AnalysisValueId
    domain: IntegerDomain
}

class IntegerFacts { entries: ArrayList<IntegerFact> }

imply IntegerFacts {
    micro new() -> Self { return IntegerFacts { entries: ArrayList::new(0) } }

    micro lookup(self, model: Option<AnalysisModelId>) -> Option<IntegerDomain> {
        match model {
            case None: return None
            case Some(key): return self.lookup_value(key.value)
        }
    }

    micro lookup_value(self, key: AnalysisValueId) -> Option<IntegerDomain> {
        if !analysis_value_available(key) { return None }
        let mut i: usize = 0
        while i < self.entries.length() {
            let fact: IntegerFact = self.entries⁅i⁆
            if same_analysis_value(fact.model, key) { return Some(fact.domain) }
            i = i + 1
        }
        return None
    }

    micro record(mut self, publication: ModelPublication, domain: IntegerDomain) -> bool {
        let entries: ArrayList<IntegerFact> = self.entries
        return stage_model_fact(publication, ModelAppend { apply: micro(key: AnalysisValueId) -> unit {
            entries.push(IntegerFact { model: key, domain: domain })
        } })
    }
}

structure MagnitudeFact {
    key: AnalysisValueId
    magnitude: IntegerMagnitude
}

# Neither the producer nor a model constructor owns the stored limb array.
private micro copy_magnitude(value: IntegerMagnitude) -> IntegerMagnitude {
    let mut words: ArrayList<u32> = ArrayList::new(value.limbs.length())
    let mut index: usize = 0
    while index < value.limbs.length() {
        words.push(value.limbs⁅index⁆)
        index = index + 1
    }
    return IntegerMagnitude { limbs: words.to_array(), bit_length: value.bit_length }
}

class MagnitudeFacts { entries: ArrayList<MagnitudeFact> }

imply MagnitudeFacts {
    micro new() -> Self { return MagnitudeFacts { entries: ArrayList::new(0) } }

    micro record(mut self, mut scope: ModelScope, magnitude: IntegerMagnitude) -> AnalysisValueId {
        let key: AnalysisValueId = scope.fresh_value()
        self.entries.push(MagnitudeFact { key: key, magnitude: copy_magnitude(magnitude) })
        return key
    }

    micro lookup(self, key: AnalysisValueId) -> Option<IntegerMagnitude> {
        if !analysis_value_available(key) { return None }
        let mut i: usize = 0
        while i < self.entries.length() {
            let entry: MagnitudeFact = self.entries⁅i⁆
            if same_analysis_value(entry.key, key) { return Some(copy_magnitude(entry.magnitude)) }
            i = i + 1
        }
        return None
    }

    micro width(self, key: AnalysisValueId) -> Option<usize> {
        let magnitude: Option<IntegerMagnitude> = self.lookup(key)
        if magnitude.is_none() { return None }
        match integer_magnitude_u64(magnitude.unwrap()) {
            case None: return None
            case Some(bits):
                let width: usize = bits as usize
                if width as u64 != bits { return None }
                return Some(width)
        }
    }
}

micro integer_constructor(path: utf8, build: micro(usize) -> Option<IntegerDomain>, values: MagnitudeFacts, facts: IntegerFacts) -> ModelConstructor {
    return ModelConstructor {
        path: path, arity: 1,
        run: micro(publication: ModelPublication, arguments: [AnalysisValueId]) -> bool {
            let width: Option<usize> = values.width(arguments⁅0⁆)
            if width.is_none() { return false }
            match build(width.unwrap()) {
                case None: return false
                case Some(domain):
                    return facts.record(publication, domain)
            }
        }
    }
}

micro install_integer_models(mut scope: ModelScope, values: MagnitudeFacts, facts: IntegerFacts) -> bool {
    if !scope.declare(integer_constructor("integer.signed", signed, values, facts)) { return false }
    return scope.declare(integer_constructor("integer.unsigned", unsigned, values, facts))
}
