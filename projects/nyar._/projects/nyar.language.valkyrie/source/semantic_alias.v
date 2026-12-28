namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.analysis.dependencies.{dependency_cycle};
using nyar.language.valkyrie.type_table.{TypeDeclId};
using std.collection::{ArrayList};
using std.data.text.valkyrie;

structure AliasDefinition {
    identity: TypeDeclId
    module_index: usize
    declaration: ValkyrieStructure
    target: utf8
    previous: i64
}

class AliasEnvironment {
    definitions: ArrayList<AliasDefinition>
    names: ValkyrieNameTable
    cache: ArrayList<ValkyrieAliasResolutionEntry>
}

micro empty_alias_environment() -> AliasEnvironment {
    return AliasEnvironment { definitions: ArrayList::new(0), names: ValkyrieNameTable::new(0), cache: ArrayList::new(0) }
}

imply ValkyrieAnalyzer {
    micro collect_alias_targets(mut self) -> unit {
        let mut aliases: AliasEnvironment = empty_alias_environment()
        let mut entry_index: usize = 0
        while entry_index < self._type_entries.length() {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅entry_index⁆
            if type_declaration_is_structure(entry.kind) {
                let item: ValkyrieStructure = self._modules⁅entry.module_index⁆.structures⁅entry.decl_index⁆
                if item.is_alias && item.fields.length() == 1 {
                    let target: utf8 = self.qualify_type_identity(item.fields⁅0⁆.ty, entry.module_index, item.type_parameters)
                    let slot: usize = aliases.definitions.length()
                    aliases.definitions.push(AliasDefinition { module_index: entry.module_index, declaration: item,
                        identity: TypeDeclId { value: entry_index as u32 },
                        target: target, previous: aliases.names.lookup(entry.name) })
                    aliases.names = aliases.names.insert(entry.name, slot as i64)
                }
            }
            entry_index = entry_index + 1
        }
        self._aliases = aliases
        self.validate_alias_graph()
        if !self._failed { self._aliases.cache = valkyrie_new_alias_resolution_cache() }
    }

    micro alias_slot(self, ty: utf8, scope: usize) -> i64 {
        let path: utf8 = valkyrie_normalize_separators(valkyrie_type_base_without_whitespace(ty))
        let name: utf8 = valkyrie_type_last_segment(path)
        let mut cursor: i64 = self._aliases.names.lookup(name)
        let mut found: i64 = -1
        let mut prelude: i64 = -1
        while cursor >= 0 {
            let def: AliasDefinition = self._aliases.definitions⁅cursor as usize⁆
            if def.declaration.is_private && !self.same_package(def.module_index, scope) {
                cursor = def.previous
                continue
            }
            let ns: utf8 = valkyrie_normalize_separators(self.module_namespace(def.module_index))
            if self.type_scope_allowed_in(ns, path, def.module_index, scope) {
                if self.same_file_scope(def.module_index, scope) { return cursor }
                if found >= 0 { return -1 }
                found = cursor
            }
            else if path == name && self.in_type_prelude(scope, def.module_index) {
                if prelude >= 0 { return -1 }
                prelude = cursor
            }
            cursor = def.previous
        }
        if found >= 0 { return found }
        return prelude
    }

    # Inspect declaration dependencies before substitution. Growing applications
    # such as A<T> = A<[T]> revisit a declaration even though their texts differ.
    micro alias_dependencies(mut self, def: AliasDefinition) -> [usize] {
        let mut pending: ArrayList<utf8> = ArrayList::new(0)
        let mut edges: ArrayList<usize> = ArrayList::new(0)
        pending.push(def.target)
        let mut index: usize = 0
        while index < pending.length() {
            let ty: utf8 = pending⁅index⁆
            let id: i32 = self.type_id_of(ty)
            let count: usize = valkyrie_type_store_child_count(self._type_store, id)
            if !valkan_string_list_contains(def.declaration.type_parameters, ty)
                && !self.type_shape_is_reference(ty) && !self.type_shape_is_pointer(ty)
                && !self.type_shape_is_optional(ty) && !self.type_shape_is_array(ty)
                && !self.type_shape_is_tuple(ty) && !self.type_shape_is_function(ty) {
                let edge: i64 = self.alias_slot(ty, def.module_index)
                if edge >= 0 { edges.push(edge as usize) }
            }
            let mut child: usize = 0
            while child < count {
                pending.push(valkyrie_type_element_type(valkyrie_type_store_child_text(self._type_store, id, child)))
                child = child + 1
            }
            index = index + 1
        }
        return edges.to_array()
    }

    micro validate_alias_graph(mut self) -> unit {
        let count: usize = self._aliases.definitions.length()
        let mut dependencies: ArrayList<[usize]> = ArrayList::new(count)
        let mut i: usize = 0
        while i < count {
            dependencies.push(self.alias_dependencies(self._aliases.definitions⁅i⁆))
            i = i + 1
        }
        let cycle: [usize] = dependency_cycle(dependencies.to_array())
        if cycle.length() > 0 {
            let def: AliasDefinition = self._aliases.definitions⁅cycle⁅0⁆⁆
            self.fail_at_with_arguments(Bind, "valkyrie.bind.alias_cycle", "",
                [DiagnosticArgument { name: "name", value: def.declaration.name.name }],
                def.module_index, def.declaration.span)
        }
    }

    micro resolve_transparent_alias(mut self, raw_type: utf8) -> utf8 {
        if valkan_string_list_contains(self._current_type_parameters, raw_type) { return raw_type }
        if self.body_type_argument(raw_type).is_some() { return raw_type }
        return self.resolve_alias_in(raw_type, self._current_module)
    }

    micro resolve_alias_in(mut self, raw_type: utf8, module_index: usize) -> utf8 {
        let mut cache: ArrayList<ValkyrieAliasResolutionEntry> = self._aliases.cache
        if cache.length() == 0 || raw_type.byte_length() == 0 {
            return self.resolve_transparent_alias_uncached(raw_type, module_index)
        }
        # Spelling only indexes the lookup in this analyzer's current module scope.
        # A collision replaces a cached answer; it never establishes type identity.
        let slot: usize = (ValkyrieNameTable::hash_key(raw_type) + module_index) % cache.length()
        let entry: ValkyrieAliasResolutionEntry = cache.get_cardinal(slot)
        if entry.occupied && entry.module_index == module_index && entry.spelling == raw_type {
            return entry.resolved
        }
        let resolved: utf8 = self.resolve_transparent_alias_uncached(raw_type, module_index)
        cache.set_cardinal(slot, ValkyrieAliasResolutionEntry {
            occupied: true,
            module_index: module_index,
            spelling: raw_type,
            resolved: resolved
        })
        return resolved
    }

    micro resolve_transparent_alias_uncached(mut self, raw_type: utf8, module_index: usize) -> utf8 {
        let mut resolved: utf8 = valkyrie_trim_type_text(raw_type)
        let mut scope: usize = module_index
        let mut slot: i64 = self.alias_slot(resolved, scope)
        while slot >= 0 {
            let def: AliasDefinition = self._aliases.definitions⁅slot as usize⁆
            let params: [utf8] = def.declaration.type_parameters
            let args: [utf8] = valkyrie_type_arguments(resolved)
            if params.length() != args.length() { return resolved }
            if params.length() == 0 {
                resolved = def.target
                scope = def.module_index
            }
            else {
                let mut qualified: ArrayList<utf8> = ArrayList::new(args.length())
                let mut i: usize = 0
                while i < args.length() {
                    qualified.push(self.qualify_type_identity(args⁅i⁆, scope, self._current_type_parameters))
                    i = i + 1
                }
                resolved = self.valkyrie_substitute_type(def.target, params, qualified.to_array())
                scope = def.module_index
            }
            slot = self.alias_slot(resolved, scope)
        }
        return resolved
    }
}

structure ValkyrieAliasResolutionEntry {
    occupied: bool
    module_index: usize
    spelling: utf8
    resolved: utf8
}

private micro valkyrie_alias_resolution_cache_capacity() -> usize { return 4096 }

private micro valkyrie_new_alias_resolution_cache() -> ArrayList<ValkyrieAliasResolutionEntry> {
    let capacity: usize = valkyrie_alias_resolution_cache_capacity()
    let mut cache: ArrayList<ValkyrieAliasResolutionEntry> = ArrayList::new(capacity)
    let empty: ValkyrieAliasResolutionEntry = ValkyrieAliasResolutionEntry { occupied: false, module_index: 0, spelling: "", resolved: "" }
    let mut slot: usize = 0
    while slot < capacity {
        cache.push(empty)
        slot = slot + 1
    }
    return cache
}
