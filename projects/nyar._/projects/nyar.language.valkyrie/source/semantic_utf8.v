namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;
using std.data.text.valkyrie;

imply ValkyrieAnalyzer {
    private micro text_source(self, owner: usize, name: utf8) -> i64 {
        let mut cursor: i64 = self._symbol_index.lookup(name)
        let mut selected: i64 = -1
        while cursor >= 0 {
            let index: usize = cursor as usize
            cursor = self._symbol_next⁅index⁆
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅index⁆
            if symbol.name != name || symbol.has_self || symbol.owner_type.length() != 0 || symbol.type_parameters.length() != 0 { continue }
            if !self.same_package(owner, symbol.module_index) || self.module_namespace(symbol.module_index) != self.module_namespace(owner) { continue }
            let decl: ValkyrieFunction = self._modules⁅symbol.module_index⁆.functions⁅symbol.function_index⁆
            if !decl.has_body || decl.is_lambda || symbol.declaration_id < 0 || selected >= 0 { return -1 }
            selected = symbol.declaration_id as i64
        }
        return selected
    }

    micro request_utf8_boundary(mut self, scope: usize, outgoing: bool) -> unit {
        let slot: i64 = self.standard_declaration_slot("std.text.Utf8Text", scope)
        if slot < 0 { return }
        let mut i: usize = 0
        while i < self._hir_types.utf8_boundaries.length() {
            if self._hir_types.utf8_boundaries⁅i⁆.owner.value == slot as u32 { break }
            i = i + 1
        }
        if i == self._hir_types.utf8_boundaries.length() {
            let owner: usize = self._type_entries⁅slot as usize⁆.module_index
            let byte_slot: i64 = self.standard_declaration_slot("std.primitive.u8", owner)
            let construct: i64 = self.text_source(owner, "utf8_from_span")
            let data: i64 = self.text_source(owner, "utf8_data")
            let size: i64 = self.text_source(owner, "utf8_size")
            if byte_slot < 0 || construct < 0 || data < 0 || size < 0 { return }
            self._hir_types.utf8_boundaries.push(Utf8Boundary {
                owner: TypeDeclId {value: slot as u32}, byte_type: TypeDeclId {value: byte_slot as u32},
                construct: construct as usize, data: data as usize, size: size as usize
            })
        }
        let binding: Utf8Boundary = self._hir_types.utf8_boundaries⁅i⁆
        if outgoing {
            self._demand.request(DeclarationId {index: binding.data})
            self._demand.request(DeclarationId {index: binding.size})
        }
        else { self._demand.request(DeclarationId {index: binding.construct}) }
    }
}
