namespace nyar.analysis.floating;

using nyar.analysis.floating;
using nyar.analysis.integer.{MagnitudeFacts};
using nyar.analysis.model;
using std.collection.{ArrayList};
using std.types.{Option, Some, None};

structure FloatingDomain {
    exponent_bits: usize
    precision: usize
}

structure FloatingFact {
    model: AnalysisValueId
    domain: FloatingDomain
}

class FloatingFacts { entries: ArrayList<FloatingFact> }

imply FloatingFacts {
    micro new() -> Self { return FloatingFacts { entries: ArrayList::new(0) } }

    micro lookup(self, model: Option<AnalysisModelId>) -> Option<FloatingDomain> {
        match model {
            case None: return None
            case Some(key): return self.lookup_value(key.value)
        }
    }

    micro lookup_value(self, key: AnalysisValueId) -> Option<FloatingDomain> {
        if !analysis_value_available(key) { return None }
        let mut i: usize = 0
        while i < self.entries.length() {
            let fact: FloatingFact = self.entries⁅i⁆
            if same_analysis_value(fact.model, key) { return Some(fact.domain) }
            i = i + 1
        }
        return None
    }

    micro record(mut self, publication: ModelPublication, domain: FloatingDomain) -> bool {
        let entries: ArrayList<FloatingFact> = self.entries
        return stage_model_fact(publication, ModelAppend { apply: micro(key: AnalysisValueId) -> unit {
            entries.push(FloatingFact { model: key, domain: domain })
        } })
    }
}

private micro stage_binary(facts: FloatingFacts, publication: ModelPublication, exponent: usize, precision: usize) -> bool {
    if exponent < 2 || precision < 2 || exponent + precision < precision { return false }
    return facts.record(publication, FloatingDomain { exponent_bits: exponent, precision: precision })
}

micro binary_parameters(values: MagnitudeFacts, facts: FloatingFacts) -> ModelConstructor {
    return ModelConstructor {
        path: "floating.binary", arity: 2,
        run: micro(publication: ModelPublication, arguments: [AnalysisValueId]) -> bool {
            let exponent: Option<usize> = values.width(arguments⁅0⁆)
            let precision: Option<usize> = values.width(arguments⁅1⁆)
            if exponent.is_none() || precision.is_none() { return false }
            return stage_binary(facts, publication, exponent.unwrap(), precision.unwrap())
        }
    }
}

micro binary_format(path: utf8, exponent: usize, precision: usize, facts: FloatingFacts) -> ModelConstructor {
    return ModelConstructor {
        path: path, arity: 0,
        run: micro(publication: ModelPublication, arguments: [AnalysisValueId]) -> bool {
            return stage_binary(facts, publication, exponent, precision)
        }
    }
}

micro install_floating_models(mut scope: ModelScope, facts: FloatingFacts) -> bool {
    if !scope.declare(binary_format("floating.binary16", 5, 11, facts)) { return false }
    if !scope.declare(binary_format("floating.bfloat16", 8, 8, facts)) { return false }
    if !scope.declare(binary_format("floating.binary32", 8, 24, facts)) { return false }
    if !scope.declare(binary_format("floating.binary64", 11, 53, facts)) { return false }
    return scope.declare(binary_format("floating.binary128", 15, 113, facts))
}
