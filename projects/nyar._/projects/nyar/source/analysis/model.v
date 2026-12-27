namespace nyar.analysis.model;

using nyar.analysis.model;
using std.operator.{reference_equal};
using std.collection.{ArrayList};
using std.types.{Option, Some, None};

# Values and declarations are local to an analysis. Neither a source path nor
# a slot in a different scope grants access to the facts of this scope.
unite AnalysisSlot {
    AnalysisInput
    Constructing
    RejectedModel
    [constructor] PublishedModel { result: usize }
}

class AnalysisArena { slots: ArrayList<AnalysisSlot> }

structure AnalysisValueId {
    arena: AnalysisArena
    index: usize
}

micro analysis_value_available(value: AnalysisValueId) -> bool {
    if value.index >= value.arena.slots.length() { return false }
    match value.arena.slots⁅value.index⁆ {
        case AnalysisInput: return true
        case PublishedModel { result }: return true
        else: return false
    }
}

micro same_analysis_value(left: AnalysisValueId, right: AnalysisValueId) -> bool {
    return left.index == right.index && reference_equal(left.arena, right.arena)
}

structure ModelDeclarationId {
    arena: AnalysisArena
    index: usize
}

structure AnalysisModelId {
    value: AnalysisValueId
    declaration: ModelDeclarationId
    inputs: [AnalysisValueId]
}

# Fact owners prepare append-only writes. No analysis or selection runs at commit.
# The scope detaches the queue on return, including on rejection and re-entry.
structure ModelAppend { apply: micro(AnalysisValueId) -> unit }
class ModelPublication {
    key: AnalysisValueId
    _pending: Option<ArrayList<ModelAppend>>
}

micro stage_model_fact(publication: ModelPublication, append: ModelAppend) -> bool {
    match publication._pending {
        case None: return false
        case Some(pending):
            pending.push(append)
            return true
    }
}

structure ModelConstructor {
    path: utf8
    arity: usize
    run: micro(ModelPublication, [AnalysisValueId]) -> bool
}

private micro copy_model_inputs(values: [AnalysisValueId]) -> [AnalysisValueId] {
    let mut copy: ArrayList<AnalysisValueId> = ArrayList::new(values.length())
    let mut i: usize = 0
    while i < values.length() {
        copy.push(values⁅i⁆)
        i = i + 1
    }
    return copy.to_array()
}

class ModelScope {
    declarations: ArrayList<ModelConstructor>
    arena: AnalysisArena
    results: ArrayList<AnalysisModelId>
    _publishing: bool
}

imply ModelScope {
    micro new() -> Self {
        return ModelScope { declarations: ArrayList::new(0), arena: AnalysisArena { slots: ArrayList::new(0) }, results: ArrayList::new(0), _publishing: false }
    }

    micro declare(mut self, constructor: ModelConstructor) -> bool {
        if self._publishing { return false }
        self.declarations.push(constructor)
        return true
    }

    micro fresh_value(mut self) -> AnalysisValueId {
        let index: usize = self.arena.slots.length()
        self.arena.slots.push(AnalysisInput)
        return AnalysisValueId { arena: self.arena, index: index }
    }

    micro resolve(self, path: utf8, arity: usize) -> Option<ModelDeclarationId> {
        if path.length() == 0 { return None }
        let mut found: Option<ModelDeclarationId> = None
        let mut i: usize = 0
        while i < self.declarations.length() {
            let candidate: ModelConstructor = self.declarations⁅i⁆
            if candidate.path == path && candidate.arity == arity {
                if found.is_some() { return None }
                found = Some(ModelDeclarationId { arena: self.arena, index: i })
            }
            i = i + 1
        }
        return found
    }

    micro apply(mut self, declaration: ModelDeclarationId, arguments: [AnalysisValueId]) -> Option<AnalysisModelId> {
        if self._publishing { return None }
        if !reference_equal(self.arena, declaration.arena) || declaration.index >= self.declarations.length() { return None }
        let constructor: ModelConstructor = self.declarations⁅declaration.index⁆
        if constructor.arity != arguments.length() || !self.unique_candidate(declaration, constructor) { return None }
        let mut i: usize = 0
        while i < arguments.length() {
            let argument: AnalysisValueId = arguments⁅i⁆
            if !reference_equal(self.arena, argument.arena) || !analysis_value_available(argument) { return None }
            i = i + 1
        }
        # A callback can retain its key or re-enter this scope. Do not expose
        # provisional facts as inputs, even when the callback ultimately fails.
        let inputs: [AnalysisValueId] = copy_model_inputs(arguments)
        let key: AnalysisValueId = AnalysisValueId { arena: self.arena, index: self.arena.slots.length() }
        self.arena.slots.push(Constructing)
        let pending: ArrayList<ModelAppend> = ArrayList::new(0)
        let mut publication: ModelPublication = ModelPublication { key: key, _pending: Some(pending) }
        let accepted: bool = constructor.run(publication, copy_model_inputs(inputs))
        publication._pending = None
        if !accepted || !self.unique_candidate(declaration, constructor) {
            self.arena.slots⁅key.index⁆ = RejectedModel
            return None
        }
        self._publishing = true
        let mut next: usize = 0
        while next < pending.length() {
            let append: ModelAppend = pending⁅next⁆
            append.apply(key)
            next = next + 1
        }
        let result: usize = self.results.length()
        self.results.push(AnalysisModelId { value: key, declaration: declaration, inputs: inputs })
        self.arena.slots⁅key.index⁆ = PublishedModel { result: result }
        self._publishing = false
        return self.origin(key)
    }

    micro unique_candidate(self, declaration: ModelDeclarationId, constructor: ModelConstructor) -> bool {
        match self.resolve(constructor.path, constructor.arity) {
            case Some(selected): return selected.index == declaration.index
            case None: return false
        }
    }

    micro origin(self, value: AnalysisValueId) -> Option<AnalysisModelId> {
        if !reference_equal(self.arena, value.arena) || value.index >= self.arena.slots.length() { return None }
        match self.arena.slots⁅value.index⁆ {
            case PublishedModel { result }:
                if result >= self.results.length() { return None }
                let model: AnalysisModelId = self.results⁅result⁆
                return Some(AnalysisModelId { value: model.value, declaration: model.declaration, inputs: copy_model_inputs(model.inputs) })
            else: return None
        }
    }
}

# A relation for properties with no payload. Membership is by model, never spelling.
class ModelSet { members: ArrayList<AnalysisValueId> }

imply ModelSet {
    micro new() -> Self { return ModelSet { members: ArrayList::new(0) } }

    micro contains(self, model: Option<AnalysisModelId>) -> bool {
        match model {
            case None: return false
            case Some(key): return self.contains_value(key.value)
        }
    }

    micro contains_value(self, key: AnalysisValueId) -> bool {
        if !analysis_value_available(key) { return false }
        let mut i: usize = 0
        while i < self.members.length() {
            if same_analysis_value(self.members⁅i⁆, key) { return true }
            i = i + 1
        }
        return false
    }

    micro include(mut self, publication: ModelPublication) -> bool {
        let members: ArrayList<AnalysisValueId> = self.members
        return stage_model_fact(publication, ModelAppend { apply: micro(key: AnalysisValueId) -> unit { members.push(key) } })
    }
}

micro membership(path: utf8, facts: ModelSet) -> ModelConstructor {
    return ModelConstructor {
        path: path, arity: 0,
        run: micro(publication: ModelPublication, arguments: [AnalysisValueId]) -> bool {
            return facts.include(publication)
        }
    }
}
