namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using std.collection::{ArrayList};
using std.types.{Some, None};
using std.data.text.valkyrie;
using nyar.language.valkyrie.type_table;

structure ImportTarget {
    package_id: utf8
    path: utf8
    ambiguous: bool
}

structure TypeDeclarationLookup {
    slot: i64
    ambiguous: bool
}

# Indexed view of the package instances supplied by the build session. Edges are
# keyed by their source instance, never by a display name shared across versions.
structure ValkyriePackageScope {
    active: bool
    first_unit: ValkyrieNameTable
    outgoing: ValkyrieNameTable
    edges: [ValkyriePackageEdge]
    next_edge: [i64]
}

imply ValkyriePackageScope {
    micro new(ids: [utf8], edges: [ValkyriePackageEdge]) -> Self {
        let mut first: ValkyrieNameTable = ValkyrieNameTable::new(ids.length())
        let mut i: usize = 0
        while i < ids.length() {
            let id: utf8 = ids⁅i⁆
            if id.length() > 0 && first.lookup(id) < 0 { first = first.insert(id, i as i64) }
            i = i + 1
        }
        let mut outgoing: ValkyrieNameTable = ValkyrieNameTable::new(edges.length())
        let mut next_edge: ArrayList<i64> = ArrayList::new(edges.length())
        i = 0
        while i < edges.length() {
            let source: utf8 = edges⁅i⁆.from_id
            next_edge.push(outgoing.lookup(source))
            if source.length() > 0 { outgoing = outgoing.insert(source, i as i64) }
            i = i + 1
        }
        return ValkyriePackageScope { active: ids.length() > 0, first_unit: first, outgoing: outgoing, edges: edges, next_edge: next_edge.to_array() }
    }

    micro allows(self, from_id: utf8, to_id: utf8) -> bool {
        if from_id.length() == 0 || to_id.length() == 0 { return false }
        if from_id == to_id { return true }
        let mut cursor: i64 = self.outgoing.lookup(from_id)
        while cursor >= 0 {
            if self.edges⁅cursor as usize⁆.to_id == to_id { return true }
            cursor = self.next_edge⁅cursor as usize⁆
        }
        return false
    }
}

micro reference_prefix(parts: [utf8], prefix: [utf8], limit: usize) -> bool {
    if prefix.length() > limit { return false }
    let mut i: usize = 0
    while i < prefix.length() {
        if parts⁅i⁆ != prefix⁅i⁆ { return false }
        i = i + 1
    }
    return true
}

structure ReferenceScope {
    package_id: utf8
    consumed: usize
    ambiguous: bool
}

imply ValkyrieAnalyzer {
    micro reference_scope(self, scope: usize, parts: [utf8], limit: usize) -> ReferenceScope {
        let mut selected: ReferenceScope = ReferenceScope { package_id: "", consumed: 0, ambiguous: false }
        if scope >= self._unit_package_ids.length() || !self._package_scope.active { return selected }
        let source: utf8 = self._unit_package_ids⁅scope⁆
        let own: [utf8] = self._units⁅scope⁆.package_name.split(".")
        if reference_prefix(parts, own, limit) {
            selected = ReferenceScope { package_id: source, consumed: own.length(), ambiguous: false }
        }
        let mut cursor: i64 = self._package_scope.outgoing.lookup(source)
        while cursor >= 0 {
            let edge: ValkyriePackageEdge = self._package_scope.edges⁅cursor as usize⁆
            cursor = self._package_scope.next_edge⁅cursor as usize⁆
            let alias: [utf8] = edge.local_name.split(".")
            if edge.local_name.length() == 0 || !reference_prefix(parts, alias, limit) { continue }
            if alias.length() > selected.consumed {
                selected = ReferenceScope { package_id: edge.to_id, consumed: alias.length(), ambiguous: false }
            }
            else if alias.length() == selected.consumed && edge.to_id != selected.package_id {
                selected = ReferenceScope { package_id: selected.package_id, consumed: selected.consumed, ambiguous: true }
            }
        }
        return selected
    }
}

imply ValkyrieAnalyzer {
    micro configure_package_graph(mut self, ids: [utf8], edges: [ValkyriePackageEdge]) -> unit {
        if ids.length() == 0 && edges.length() == 0 { return }
        if ids.length() != self._units.length() || ids.length() == 0 {
            self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_package_identity", "", [], self._units.length(), ValkyrieSpan { start: 0, stop: 0 })
            return
        }
        self._unit_package_ids = ids
        self._package_scope = ValkyriePackageScope::new(ids, edges)
        let mut index: usize = 0
        while index < ids.length() {
            let id: utf8 = ids⁅index⁆
            let first: i64 = self._package_scope.first_unit.lookup(id)
            if first < 0 || self._units⁅first as usize⁆.package_name != self._units⁅index⁆.package_name {
                self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_package_identity", "", [], index, ValkyrieSpan { start: 0, stop: 0 })
                return
            }
            index = index + 1
        }
    }

    micro same_package(self, a: usize, b: usize) -> bool {
        if a >= self._units.length() || b >= self._units.length() { return false }
        if !self._package_scope.active { return self._units⁅a⁆.package_name == self._units⁅b⁆.package_name }
        if a >= self._unit_package_ids.length() || b >= self._unit_package_ids.length() { return false }
        let identity: utf8 = self._unit_package_ids⁅a⁆
        return identity.length() > 0 && identity == self._unit_package_ids⁅b⁆
    }

    # Resolve the longest local dependency name in the importing package only.
    # The name is syntax; the edge endpoint pins the selected package instance.
    micro import_target(self, scope: usize, path: utf8) -> ImportTarget {
        if !self._package_scope.active { return ImportTarget { package_id: "", path: path, ambiguous: false } }
        let parts: [utf8] = path.split(".")
        let selected: ReferenceScope = self.reference_scope(scope, parts, parts.length())
        if selected.consumed == 0 { return ImportTarget { package_id: "", path: path, ambiguous: false } }
        let index: i64 = self._package_scope.first_unit.lookup(selected.package_id)
        if index < 0 { return ImportTarget { package_id: selected.package_id, path: path, ambiguous: true } }
        let mut name: utf8 = self._units⁅index as usize⁆.package_name
        let mut i: usize = selected.consumed
        while i < parts.length() {
            name = name ++ "." ++ parts⁅i⁆
            i = i + 1
        }
        return ImportTarget { package_id: selected.package_id, path: name, ambiguous: selected.ambiguous }
    }

    micro import_selects(self, scope: usize, target: ImportTarget, owner: usize) -> bool {
        if target.ambiguous || !self.package_target_allowed(scope, owner) { return false }
        return target.package_id.length() == 0 || target.package_id == self._unit_package_ids⁅owner⁆
    }

    micro primary_in_package(self, scope: usize, head: i64) -> i64 {
        let mut cursor: i64 = head
        while cursor >= 0 {
            if self.same_package(scope, cursor as usize) { return cursor }
            cursor = self._primary_next⁅cursor as usize⁆
        }
        return -1
    }

    micro in_type_prelude(self, scope: usize, target: usize) -> bool {
        if !self.package_target_allowed(scope, target) { return false }
        if self._units⁅target⁆.package_name != "std" { return false }
        let path: utf8 = valkyrie_normalize_separators(self.module_namespace(target))
        return path == "std.primitive" || path == "std.text"
    }

    # The declaration slot, not the spelling, is the HIR identity. A candidate
    # from another package with the same namespace cannot overwrite it.
    micro value_declaration_slot(self, ty: utf8) -> i64 {
        match self.body_type_argument(ty) {
            case Some(id):
                let record: TypeRecord = self._hir_types.records⁅id.value as usize⁆
                match record.kind {
                    case Nominal: return record.declaration.value as i64
                    else: return -1
                }
            case None: return self.declaration_slot(ty, self._current_module)
        }
    }

    # File declarations cannot see a caller's type parameters.
    micro declaration_slot(self, ty: utf8, scope: usize) -> i64 {
        return self.lookup_type_declaration(ty, scope).slot
    }

    micro lookup_type_declaration(self, ty: utf8, scope: usize) -> TypeDeclarationLookup {
        let key: utf8 = valkyrie_normalize_separators(valkyrie_type_base_without_whitespace(ty))
        let name: utf8 = valkyrie_type_last_segment(key)
        let mut cursor: i64 = self._type_index.lookup(name)
        let mut local: i64 = -1
        let mut found: i64 = -1
        let mut ambiguous: bool = false
        let mut prelude: i64 = -1
        let mut duplicate: bool = false
        while cursor >= 0 {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
            let mut ns: utf8 = self.module_namespace(entry.module_index)
            if type_declaration_is_structure(entry.kind) {
                let item: ValkyrieStructure = self._modules⁅entry.module_index⁆.structures⁅entry.decl_index⁆
                if item.is_private && !self.same_package(entry.module_index, scope) {
                    cursor = self._type_next⁅cursor as usize⁆
                    continue
                }
                if item.namespace_path.length() > 0 { ns = item.namespace_path }
            }
            if self.type_scope_allowed_in(ns, key, entry.module_index, scope) {
                if self.same_file_scope(scope, entry.module_index) {
                    if local >= 0 { return TypeDeclarationLookup { slot: -1, ambiguous: true } }
                    local = cursor
                } else {
                    if found >= 0 { ambiguous = true }
                    found = cursor
                }
            }
            else if key == name && self.in_type_prelude(scope, entry.module_index) {
                if prelude >= 0 { duplicate = true }
                prelude = cursor
            }
            cursor = self._type_next⁅cursor as usize⁆
        }
        if local >= 0 { return TypeDeclarationLookup { slot: local, ambiguous: false } }
        if ambiguous || (found < 0 && duplicate) { return TypeDeclarationLookup { slot: -1, ambiguous: true } }
        if found >= 0 { return TypeDeclarationLookup { slot: found, ambiguous: false } }
        return TypeDeclarationLookup { slot: prelude, ambiguous: false }
    }
}
