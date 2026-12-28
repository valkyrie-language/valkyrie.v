namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.hir.{DeclarationId};
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using std.collection.{HashMap};
using std.types.{Result, Fine, Fail, Option, Some, None};

class SemanticIdentities {
    origins: DeclarationOrigins
    files: [utf8]
    members: TypeMemberTypes
    instances: HashMap<usize, SpecializationInstanceKey>
    declarations: MirGlobalTypeSlots
    types: HashMap<u32, Option<utf8>>
    type_references: HashMap<u32, Option<utf8>>
    functions: HashMap<usize, utf8>
}

micro semantic_identities(checked: ValkyrieVerifiedModules, files: [utf8]) -> Result<SemanticIdentities, utf8> {
    if checked.mir_modules.length() == 0 || files.length() != checked.origins.files.length() { return Fail("missing verified declaration origins") }
    let mut instances: HashMap<usize, SpecializationInstanceKey> = HashMap::new(checked.instances.length())
    let mut i: usize = 0
    while i < checked.instances.length() {
        let item: ValkyrieSpecializationRecord = checked.instances⁅i⁆
        if instances.insert(item.body.index, item.key).is_some() { return Fail("ambiguous specialization") }
        i = i + 1
    }
    let declarations: MirGlobalTypeSlots = match mir_collect_global_type_slots(checked.mir_modules, checked.origins.types.length()) {
        case Fine(slots): slots
        case Fail(_): return Fail("invalid linked declarations")
    }
    let members: TypeMemberTypes = TypeMemberTypes::new(checked.mir_modules⁅0⁆.type_table)
    return Fine(SemanticIdentities { origins: checked.origins, files: files, members: members,
        instances: instances, declarations: declarations, types: HashMap::new(0),
        type_references: HashMap::new(0), functions: HashMap::new(0) })
}

imply SemanticIdentities {
    micro site(self, mut out: SemanticEncoding, origin: DeclarationSite) -> unit {
        if origin.source >= self.files.length() || origin.span.stop <= origin.span.start {
            out.valid = false
            return
        }
        out.atom(self.files⁅origin.source⁆)
        out.number(origin.span.start)
        out.number(origin.span.stop)
    }

    micro nominal(self, mut out: SemanticEncoding, id: TypeDeclId) -> unit {
        if id.value as usize >= self.origins.types.length() {
            out.valid = false
            return
        }
        self.site(out, self.origins.types⁅id.value as usize⁆)
    }

    micro encode_type(mut self, mut out: SemanticEncoding, id: TypeId) -> unit {
        self.encode_type_form(out, id, true, true)
    }

    private micro encode_type_form(mut self, mut out: SemanticEncoding, id: TypeId, inline_shape: bool,
        root: bool) -> unit {
        let table: TypeTable = self.members.table
        if id.value as usize >= table.records.length() {
            out.valid = false
            return
        }
        let record: TypeRecord = table.records⁅id.value as usize⁆
        let mut expand: bool = inline_shape
        if !root && inline_shape && type_table_kind_is_nominal(table, id) {
            let slot: usize = record.declaration.value as usize
            if slot < table.products.length() {
                match table.products⁅slot⁆ {
                    case Some(product): if product.is_class { expand = false }
                    case None: ()
                }
            }
        }
        let mut cache: HashMap<u32, Option<utf8>> = self.type_references
        if expand { cache = self.types }
        match cache.get(id.value) {
            case Some(key):
                match key {
                    case Some(completed): out.atom(completed)
                    case None: out.valid = false
                }
                return
            case None: ()
        }
        # A recursive inline value has no finite shape. An indirect type
        # records its referent by language identity without expanding fields.
        cache.insert(id.value, None)
        let mut shape: SemanticEncoding = SemanticEncoding::new()
        let mut inline_children: bool = expand
        match record.kind {
            case Unit: shape.atom("unit")
            case ArraySyntax:
                shape.atom("array")
                inline_children = false
            case Reference:
                shape.atom("reference")
                shape.flag(record.mutable)
                inline_children = false
            case Pointer:
                shape.atom("pointer")
                shape.flag(record.mutable)
                inline_children = false
            case Optional: shape.atom("optional")
            case Function:
                shape.atom("function")
                shape.number(record.writable_params.length())
                let mut p: usize = 0
                while p < record.writable_params.length() {
                    shape.number(record.writable_params⁅p⁆ as usize)
                    p = p + 1
                }
                inline_children = false
            case Tuple:
                shape.atom("tuple")
                shape.number(record.tuple_labels.length())
                let mut label: usize = 0
                while label < record.tuple_labels.length() {
                    let slot: usize = record.tuple_labels⁅label⁆ as usize
                    if slot > table.tuple_label_names.length() {
                        out.valid = false
                        return
                    }
                    if slot == 0 { shape.atom("") } else { shape.atom(table.tuple_label_names⁅slot - 1⁆) }
                    label = label + 1
                }
            case Nominal:
                shape.atom("nominal")
                self.nominal(shape, record.declaration)
                if expand && record.declaration.value as usize >= table.products.length() {
                    out.valid = false
                    return
                }
                if expand { match table.products⁅record.declaration.value as usize⁆ {
                    case Some(product):
                        shape.atom("product")
                        shape.flag(product.is_class)
                        shape.number(product.field_count)
                        if product.field_count != 0 {
                            let slot: usize = record.declaration.value as usize
                            if slot >= self.declarations.types.length() || !self.declarations.type_present⁅slot⁆ {
                                out.valid = false
                                return
                            }
                            let fields: [MirField] = self.declarations.types⁅slot⁆.fields
                            if fields.length() != product.field_count {
                                out.valid = false
                                return
                            }
                            let mut f: usize = 0
                            while f < fields.length() {
                                shape.flag(fields⁅f⁆.is_mutable)
                                match self.members.field(record.declaration, record.child_ids, fields⁅f⁆.ty) {
                                    case Some(ty): self.encode_type_form(shape, ty, true, false)
                                    case None:
                                        out.valid = false
                                        return
                                }
                                f = f + 1
                            }
                        }
                    case None:
                        self.encode_nonproduct_shape(shape, record)
                } }
                match table.integers.lookup(type_model(table, id)) {
                    case Some(integer):
                        shape.atom("integer")
                        shape.flag(integer.signed)
                        shape.number(integer.width)
                    case None: ()
                }
                match table.floating.lookup(type_model(table, id)) {
                    case Some(domain):
                        shape.atom("floating")
                        shape.number(domain.exponent_bits)
                        shape.number(domain.precision)
                    case None: ()
                }
                shape.flag(type_table_is_bool(table, id))
                shape.flag(type_table_is_utf8(table, id))
            else:
                out.valid = false
                return
        }
        shape.number(record.child_ids.length())
        let mut i: usize = 0
        while i < record.child_ids.length() {
            let child: u32 = record.child_ids⁅i⁆
            self.encode_type_form(shape, TypeId { value: child }, inline_children, false)
            i = i + 1
        }
        match shape.digest() {
            case Fine(digest):
                cache.insert(id.value, Some(digest))
                out.atom(digest)
            case Fail(_): out.valid = false
        }
    }

    private micro encode_nonproduct_shape(mut self, mut out: SemanticEncoding, record: TypeRecord) -> unit {
        let slot: usize = record.declaration.value as usize
        if slot < self.declarations.types.length() && self.declarations.type_present⁅slot⁆ {
            let item: MirTypeDecl = self.declarations.types⁅slot⁆
            match item.kind {
                case Unite:
                    out.atom("sum")
                    out.number(item.variant_decls.length())
                    let mut v: usize = 0
                    while v < item.variant_decls.length() {
                        let member: MirVariantDecl = item.variant_decls⁅v⁆
                        out.atom(member.name)
                        out.number(member.field_types.length())
                        let mut f: usize = 0
                        while f < member.field_types.length() {
                            out.atom(member.fields⁅f⁆)
                            match self.members.field(record.declaration, record.child_ids, member.field_types⁅f⁆) {
                                case Some(closed): self.encode_type_form(out, closed, true, false)
                                case None: out.valid = false; return
                            }
                            f = f + 1
                        }
                        v = v + 1
                    }
                    return
                else: ()
            }
        }
        out.atom("other")
    }

    micro substitution(mut self, mut out: SemanticEncoding, key: SpecializationInstanceKey) -> unit {
        match key.receiver_type {
            case None: out.atom("free")
            case Some(receiver):
                out.atom("receiver")
                self.encode_type(out, receiver)
        }
        out.number(key.argument_types.length())
        let mut i: usize = 0
        while i < key.argument_types.length() {
            self.encode_type(out, key.argument_types⁅i⁆)
            i = i + 1
        }
        out.number(key.evidence.length())
        i = 0
        while i < key.evidence.length() {
            let proof: ValkyrieConstraintEvidence = key.evidence⁅i⁆
            let module: usize = proof.implementation.module_index
            let slot: usize = proof.implementation.impl_index
            if module >= self.origins.implementations.length() || slot >= self.origins.implementations⁅module⁆.length() {
                out.valid = false
                return
            }
            out.atom("{proof.parameter_index}")
            self.nominal(out, proof.trait_declaration)
            self.site(out, DeclarationSite { source: module, span: self.origins.implementations⁅module⁆⁅slot⁆ })
            i = i + 1
        }
    }

    micro callable(mut self, id: DeclarationId) -> Result<utf8, utf8> {
        match self.functions.get(id.index) {
            case Some(value): return Fine(value)
            case None: ()
        }
        let mut out: SemanticEncoding = SemanticEncoding::new()
        if id.index >= self.origins.functions.length() { return Fail("missing callable origin") }
        self.site(out, self.origins.functions⁅id.index⁆)
        match self.instances.get(id.index) {
            case Some(key):
                if key.declaration.index >= self.origins.functions.length() { return Fail("missing template origin") }
                out.atom("instance")
                self.site(out, self.origins.functions⁅key.declaration.index⁆)
                self.substitution(out, key)
            case None:
                match self.origins.enclosing_instances.get(id.index) {
                    case Some(owner):
                        if self.instances.get(owner.index).is_none() { return Fail("missing enclosing specialization") }
                        out.atom("local")
                        match self.callable(owner) {
                            case Fine(parent): out.atom(parent)
                            case Fail(error): return Fail(error)
                        }
                    case None: out.atom("declaration")
                }
        }
        let digest: utf8 = match out.digest() {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        self.functions.insert(id.index, digest)
        return Fine(digest)
    }
}
