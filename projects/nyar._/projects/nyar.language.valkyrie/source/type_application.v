namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.analysis.dependencies.{dependency_cycle};
using nyar.language.valkyrie.type_table;
using std.collection.{ArrayList};
using std.data.text.valkyrie;
using std.types.{Option, Some, None};

# The declaration and arguments describe a use. Proofs never participate in TypeId equality.
structure TypeApplicationEvidence {
    declaration: TypeDeclId
    arguments: [TypeId]
    scope: usize
    proofs: [ValkyrieConstraintEvidence]
}

structure TypeRequirement {
    parameter: usize
    protocol: TypeDeclId
    syntax: ValkyrieTypeBound
    positions: [usize]
}

structure TypeParameters {
    names: [utf8]
    requirements: [TypeRequirement]
}

structure TypeApplicationWork {
    # Diagnostics follow the syntax; proof lookup follows the use environment.
    site: DeclarationSite
    declaration: TypeDeclId
    arguments: [TypeId]
    scope: usize
}

class TypeApplications {
    limit: usize
    projections: ArrayList<ProjectionObligation>
    solving: Option<usize>
    dependencies: ArrayList<ArrayList<usize>>
    work: ArrayList<TypeApplicationWork>
    declarations: ArrayList<TypeParameters>
    resolved: ArrayList<TypeApplicationEvidence>
    constrained: bool
}

micro type_applications() -> TypeApplications {
    return TypeApplications { limit: valkyrie_default_application_budget(), projections: ArrayList::new(0), solving: None, dependencies: ArrayList::new(0), declarations: ArrayList::new(0), work: ArrayList::new(0), resolved: ArrayList::new(0), constrained: false }
}

imply ValkyrieAnalyzer {
    micro bind_type_requirements(mut self) -> unit {
        let mut i: usize = 0
        while i < self._type_entries.length() {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅i⁆
            let module: ValkyrieModule = self._modules⁅entry.module_index⁆
            let mut names: [utf8] = []
            let mut bounds: [ValkyrieTypeBound] = []
            if type_declaration_is_structure(entry.kind) {
                let item: ValkyrieStructure = module.structures⁅entry.decl_index⁆
                names = item.type_parameters
                bounds = item.bounds
            } else if type_declaration_is_unite(entry.kind) {
                let item: ValkyrieUnite = module.unites⁅entry.decl_index⁆
                names = item.type_parameters
                bounds = item.bounds
            } else if type_declaration_is_trait(entry.kind) {
                let item: ValkyrieTrait = module.traits⁅entry.decl_index⁆
                names = item.type_parameters
                bounds = item.bounds
            }
            let mut requirements: ArrayList<TypeRequirement> = ArrayList::new(bounds.length())
            let mut j: usize = 0
            while j < bounds.length() {
                let bound: ValkyrieTypeBound = bounds⁅j⁆
                let subject: i32 = valkan_string_list_index(names, bound.parameter)
                let protocol: i64 = self.trait_slot(bound.trait_name, entry.module_index, names)
                if subject < 0 || protocol < 0 {
                    self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_type_requirement", "", [], entry.module_index, bound.span)
                    return
                }
                let head: ValkyrieTypeIndexEntry = self._type_entries⁅protocol as usize⁆
                let trait_decl: ValkyrieTrait = self._modules⁅head.module_index⁆.traits⁅head.decl_index⁆
                let positions: [usize] = match self.trait_argument_positions(bound.arguments, trait_decl) {
                    case Some(indices): indices
                    case None:
                        self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_type_requirement", "", [], entry.module_index, bound.span)
                        return
                }
                requirements.push(TypeRequirement { parameter: subject as usize, protocol: TypeDeclId { value: protocol as u32 }, syntax: bound, positions: positions })
                self._applications.constrained = true
                j = j + 1
            }
            self._applications.declarations.push(TypeParameters { names: names, requirements: requirements.to_array() })
            i = i + 1
        }
    }

    micro record_application_dependency(mut self, target: usize) -> unit {
        match self._applications.solving {
            case Some(source):
                let mut edges: ArrayList<usize> = self._applications.dependencies⁅source⁆
                edges.push(target)
                self._applications.dependencies⁅source⁆ = edges
            case None: ()
        }
    }

    micro verify_application_dependencies(mut self) -> unit {
        let mut graph: ArrayList<[usize]> = ArrayList::new(self._applications.dependencies.length())
        let mut i: usize = 0
        while i < self._applications.dependencies.length() {
            graph.push(self._applications.dependencies⁅i⁆.to_array())
            i = i + 1
        }
        let cycle: [usize] = dependency_cycle(graph.to_array())
        if cycle.length() == 0 { return }
        let start: TypeApplicationWork = self._applications.work⁅cycle⁅0⁆⁆
        let mut path: utf8 = ""
        i = 0
        while i < cycle.length() {
            let step: TypeApplicationWork = self._applications.work⁅cycle⁅i⁆⁆
            if i > 0 { path = path ++ " -> " }
            path = path ++ self._type_entries⁅step.declaration.value as usize⁆.name
            i = i + 1
        }
        self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.constraint_cycle", "",
            [DiagnosticArgument { name: "path", value: path }], start.site.source, start.site.span)
    }

    micro export_type_applications(mut self, mut mapping: TypeRemap) -> [TypeApplicationEvidence] {
        let mut published: ArrayList<TypeApplicationEvidence> = ArrayList::new(self._applications.resolved.length())
        let mut i: usize = 0
        while i < self._applications.resolved.length() {
            let item: TypeApplicationEvidence = self._applications.resolved⁅i⁆
            let mut ids: ArrayList<TypeId> = ArrayList::new(item.arguments.length())
            let mut j: usize = 0
            while j < item.arguments.length() {
                match mapping.transfer(item.arguments⁅j⁆) {
                    case Some(mapped): ids.push(mapped)
                    case None:
                        self.fail_at_with_arguments(Hir, "valkyrie.hir.invalid_instance_type", "", [], item.scope, ValkyrieSpan { start: 0, stop: 0 })
                        return []
                }
                j = j + 1
            }
            published.push(TypeApplicationEvidence { declaration: item.declaration, arguments: ids.to_array(), scope: item.scope, proofs: item.proofs })
            i = i + 1
        }
        return published.to_array()
    }
}
