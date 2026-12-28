namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;
using std.collection.{ArrayList, HashMap};
using std.data.text.valkyrie;
using std.types.{Fine, Fail, Option, Some, None};

structure FlagFacts {
    members: [HirFlagMember]
}

imply ValkyrieAnalyzer {
    micro flag_declaration(mut self, type_name: utf8) -> Option<TypeDeclId> {
        let slot: i64 = self.value_declaration_slot(self.resolve_transparent_alias(type_name))
        if slot < 0 || !type_declaration_is_flag(self._type_entries⁅slot as usize⁆.kind) { return None }
        return Some(TypeDeclId { value: slot as u32 })
    }

    micro bind_flag_read(mut self, expression: i32, owner: TypeDeclId, name: utf8) -> utf8 {
        let entry: ValkyrieTypeIndexEntry = self._type_entries⁅owner.value as usize⁆
        let item: ValkyrieFlags = self._modules⁅entry.module_index⁆.flag_declarations⁅entry.decl_index⁆
        let mut i: usize = 0
        while i < item.members.length() {
            if item.members⁅i⁆.name == name {
                let mut reads: HashMap<i32, FlagMemberId> = match self._flag_reads {
                    case Some(existing): existing
                    case None: HashMap::new(0)
                }
                let previous: Option<FlagMemberId> = reads.insert(expression, FlagMemberId { declaration: owner, index: i as u32 })
                self._flag_reads = Some(reads)
                let ty: utf8 = self.module_namespace(entry.module_index) ++ "." ++ entry.name
                self.set_expr_type(expression, ty)
                return ty
            }
            i = i + 1
        }
        self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.flags_member", "", [
            DiagnosticArgument { name: "flags", value: entry.name },
            DiagnosticArgument { name: "member", value: name }
        ], self._current_module, self.span_of_expr(expression))
        return ""
    }

    micro check_flags(self, module_index: usize, module: ValkyrieModule) -> [FlagFacts] {
        let mut facts: ArrayList<FlagFacts> = ArrayList::new(module.flag_declarations.length())
        let mut i: usize = 0
        while i < module.flag_declarations.length() {
            let item: ValkyrieFlags = module.flag_declarations⁅i⁆
            match flag_values(module, item) {
                case Fail(error):
                    let member: ValkyrieFlagMember = item.members⁅error.member⁆
                    self.fail_at_with_arguments(Typecheck, error.code, "", [
                        DiagnosticArgument { name: "flags", value: item.name.name },
                        DiagnosticArgument { name: "member", value: member.name }
                    ], module_index, member.span)
                    return []
                case Fine(values):
                    let mut members: ArrayList<HirFlagMember> = ArrayList::new(item.members.length())
                    let mut j: usize = 0
                    while j < item.members.length() {
                        members.push(HirFlagMember { name: item.members⁅j⁆.name, value: values⁅j⁆ })
                        j = j + 1
                    }
                    facts.push(FlagFacts { members: members.to_array() })
            }
            i = i + 1
        }
        return facts.to_array()
    }
}
