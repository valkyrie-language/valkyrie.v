namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.{SessionFileId};
using std.collection.{ArrayList, HashMap};
using nyar.language.valkyrie.hir.{DeclarationId};
using std.data.text.valkyrie.{ValkyrieModule, ValkyrieSpan};

# Retain source coordinates, not syntax trees or analysis arena handles.
structure DeclarationSite {
    source: usize
    span: ValkyrieSpan
}

structure DeclarationOrigins {
    files: [SessionFileId]
    functions: [DeclarationSite]
    types: [DeclarationSite]
    implementations: [[ValkyrieSpan]]
    enclosing_instances: HashMap<usize, DeclarationId>
}

micro empty_declaration_origins() -> DeclarationOrigins {
    return DeclarationOrigins { files: [], functions: [], types: [], implementations: [], enclosing_instances: HashMap::new(0) }
}

imply ValkyrieAnalyzer {
    micro declaration_origins(self) -> DeclarationOrigins {
        let mut files: ArrayList<SessionFileId> = ArrayList::new(self._units.length())
        let mut implementations: ArrayList<[ValkyrieSpan]> = ArrayList::new(self._units.length())
        let mut i: usize = 0
        while i < self._units.length() {
            files.push(SessionFileId { package_id: self._unit_package_ids⁅i⁆, path: self._units⁅i⁆.path })
            let module: ValkyrieModule = self._modules⁅i⁆
            let mut sites: ArrayList<ValkyrieSpan> = ArrayList::new(module.trait_impls.length())
            let mut j: usize = 0
            while j < module.trait_impls.length() {
                sites.push(module.trait_impls⁅j⁆.span)
                j = j + 1
            }
            implementations.push(sites.to_array())
            i = i + 1
        }
        let mut functions: ArrayList<DeclarationSite> = ArrayList::new(self._symbols.length())
        i = 0
        while i < self._symbols.length() {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅i⁆
            let module: ValkyrieModule = self._modules⁅symbol.module_index⁆
            functions.push(DeclarationSite { source: symbol.module_index, span: module.functions⁅symbol.function_index⁆.span })
            i = i + 1
        }
        let mut types: ArrayList<DeclarationSite> = ArrayList::new(self._type_entries.length())
        i = 0
        while i < self._type_entries.length() {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅i⁆
            let module: ValkyrieModule = self._modules⁅entry.module_index⁆
            let span: ValkyrieSpan = match entry.kind {
                case Structure: module.structures⁅entry.decl_index⁆.span
                case Unite: module.unites⁅entry.decl_index⁆.span
                case Enum: module.enum_declarations⁅entry.decl_index⁆.span
                case Flag: module.flag_declarations⁅entry.decl_index⁆.span
                case Trait: module.traits⁅entry.decl_index⁆.span
            }
            types.push(DeclarationSite { source: entry.module_index, span: span })
            i = i + 1
        }
        # A cloned local function shares its source site across specializations.
        let mut owners: HashMap<usize, DeclarationId> = HashMap::new(0)
        i = 0
        while i < self._instance_bodies.checked.length() {
            let body: CheckedInstanceBody = self._instance_bodies.checked⁅i⁆
            let owner: DeclarationId = self._instances.records⁅body.instance.index⁆.body
            let mut j: usize = 1
            while j < body.syntax.symbols.length() {
                owners.insert(body.syntax.symbols⁅j⁆ as usize, owner)
                j = j + 1
            }
            i = i + 1
        }
        return DeclarationOrigins { files: files.to_array(), functions: functions.to_array(), types: types.to_array(),
            implementations: implementations.to_array(), enclosing_instances: owners }
    }
}
