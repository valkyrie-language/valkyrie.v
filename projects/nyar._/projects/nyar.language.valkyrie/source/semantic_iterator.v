namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;
using std.data.text.valkyrie;
using std.collection::{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

structure ValkyrieIteratorMethod {
    declaration: DeclarationId
    result: TypeId
    syntax: utf8
    proof: BoundImplementation
}

imply ValkyrieAnalyzer {
    micro resolve_iterator_method(mut self, receiver: ValkyrieCheckedType, protocol: utf8, selector: utf8) -> Result<ValkyrieIteratorMethod, utf8> {
        let slot: i64 = self.standard_declaration_slot(protocol, self._current_module)
        if slot < 0 || !type_declaration_is_trait(self._type_entries⁅slot as usize⁆.kind) { return Fail("iterator protocol declaration is missing") }
        let actual: TypeId = self.checked_id(receiver)
        if !type_table_is_closed(self._hir_types, actual) { return Fail("iterator receiver did not close") }
        let resolved: utf8 = self.canonical_array_sugar(self.resolve_receiver_type(receiver.syntax))
        let mut candidates: ArrayList<ValkyrieMemberCandidate> = ArrayList::new(2)
        let mut chosen_proof: Option<BoundImplementation> = None
        let mut cursor: i64 = self.impl_head(actual)
        while cursor >= 0 {
            let index: usize = cursor as usize
            cursor = self._impl_next⁅index⁆
            let proof: BoundImplementation = match self.bind_implementation(index, TypeDeclId { value: slot as u32 }, actual) {
                case Some(value): value
                case None: continue
            }
            if chosen_proof.is_some() { return Fail("iterator protocol implementation is ambiguous") }
            chosen_proof = Some(proof)
            self.collect_trait_members(self._impl_entries⁅index⁆.origin, slot, selector, 0, proof, Ordinary, true, candidates)
        }
        if candidates.length() == 0 { return Fail("iterator protocol implementation is missing") }
        if candidates.length() > 1 { return Fail("iterator protocol implementation is ambiguous") }
        let candidate: ValkyrieMemberCandidate = candidates⁅0⁆
        let matched: ValkyrieCandidateMatch = self.match_candidate(candidate.signature, [actual], None, [], false, candidate.inherited)
        if !matched.ok || matched.result_identity.is_none() { return Fail("iterator protocol signature mismatch") }
        let chosen: ValkyrieFunctionSymbol = self._symbols⁅candidate.signature.declaration_id as usize⁆
        let declaration: i32 = self.close_member(chosen, resolved, Some(actual), candidate.inherited, matched)
        if declaration < 0 { return Fail("iterator protocol implementation did not close") }
        return Fine(ValkyrieIteratorMethod {
            declaration: DeclarationId { index: declaration as usize }, result: matched.result_identity.unwrap(),
            syntax: matched.return_type, proof: chosen_proof.unwrap()
        })
    }

    micro bind_iteration(mut self, source: ValkyrieCheckedType) -> Result<ValkyrieLoopBinding, utf8> {
        let start: ValkyrieIteratorMethod = match self.resolve_iterator_method(source, "std.iterator.IntoIterator", "into_iterator") {
            case Fine(method): method
            case Fail(reason): return Fail(reason)
        }
        let iterator: Option<TypeId> = start.proof.associated_type("Iter")
        if iterator.is_none() || iterator.unwrap().value != start.result.value { return Fail("IntoIterator.Iter mismatch") }
        let receiver: ValkyrieCheckedType = ValkyrieCheckedType { syntax: start.syntax, identity: Some(start.result) }
        let step: ValkyrieIteratorMethod = match self.resolve_iterator_method(receiver, "std.iterator.Iterator", "next") {
            case Fine(method): method
            case Fail(reason): return Fail(reason)
        }
        let source_item: Option<TypeId> = start.proof.associated_type("Item")
        let item: Option<TypeId> = step.proof.associated_type("Item")
        if source_item.is_none() || item.is_none() || source_item.unwrap().value != item.unwrap().value {
            return Fail("IntoIterator.Item and Iterator.Item disagree")
        }
        let option: i64 = self.standard_declaration_slot("std.types.Option", self._current_module)
        let record: TypeRecord = self._hir_types.records⁅step.result.value as usize⁆
        if option < 0 || !type_table_kind_is_nominal(self._hir_types, step.result) || record.declaration.value as i64 != option
            || record.child_ids.length() != 1 || record.child_ids⁅0⁆ != item.unwrap().value {
            return Fail("Iterator.next must return Option<Item>")
        }
        let entry: ValkyrieTypeIndexEntry = self._type_entries⁅option as usize⁆
        if !type_declaration_is_unite(entry.kind) { return Fail("invalid iteration result declaration") }
        let union_decl: ValkyrieUnite = self._modules⁅entry.module_index⁆.unites⁅entry.decl_index⁆
        if union_decl.type_parameters.length() != 1 || union_decl.variants.length() != 2 { return Fail("invalid iteration result shape") }
        let success: TypeVariantId = match self.declared_variant(record.declaration, "Some") {
            case Some(id): id
            case None: return Fail("unbound iteration success variant")
        }
        let end: TypeVariantId = match self.declared_variant(record.declaration, "None") {
            case Some(id): id
            case None: return Fail("unbound iteration end variant")
        }
        let member: ValkyrieVariant = union_decl.variants⁅success.index as usize⁆
        if member.fields.length() != 1 || union_decl.variants⁅end.index as usize⁆.fields.length() != 0 {
            return Fail("invalid iteration result payload")
        }
        let payload: VariantFieldId = match self.variant_field_id(success, "value") {
            case Fine(id): id
            case Fail(reason): return Fail(reason)
        }
        let env: ValkyrieInstanceBindings = self.open_type_parameters(union_decl.type_parameters, TypeDeclaration, record.declaration.value)
        let field: TypeId = self.bind_type_syntax(member.fields⁅payload.field as usize⁆.ty, entry.module_index, Some(env))
        if field.value != env.arguments⁅0⁆.value { return Fail("iteration payload must project the type parameter") }
        let truth: ValkyrieCheckedType = self.foundation_type(self._hir_types.truth)
        if truth.identity.is_none() { return Fail("incomplete iteration protocol") }
        return Fine(ValkyrieLoopBinding {
            into_iterator: start.declaration, next: step.declaration, iterator_type: start.result, option_type: step.result,
            item_type: item.unwrap(), condition_type: truth.identity.unwrap(), success: success, payload: payload
        })
    }
}
