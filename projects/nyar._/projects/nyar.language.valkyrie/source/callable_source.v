namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.hir;
using std.data.text.valkyrie;
using std.types.{Option, Some, None};

imply ValkyrieAnalyzer {
    # Signature collection owns this decision, including for unused templates.
    micro bind_callable_source(mut self, origin: usize, decl: ValkyrieFunction) -> Option<CallableSource> {
        let module: ValkyrieModule = self._modules⁅origin⁆
        let mut source: Option<CallableSource> = None
        if decl.has_body { source = Some(SourceBody) }
        let mut i: usize = 0
        while i < decl.attributes.length() {
            let attr: ValkyrieAttribute = decl.attributes⁅i⁆
            if attr.name == "host_contract" {
                if source.is_some() || attr.arguments.length() != 0 {
                    self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_contract", "", [], origin, attr.span)
                    return None
                }
                source = Some(ContractSource)
            }
            else if attr.name == "c" {
                if source.is_some() || attr.arguments.length() != 2
                    || attr.arguments⁅0⁆.label.length() != 0 || attr.arguments⁅1⁆.label.length() != 0 {
                    self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_c_import", "", [], origin, attr.span)
                    return None
                }
                let library: utf8 = attribute_string(module, attr.arguments⁅0⁆)
                let symbol: utf8 = attribute_string(module, attr.arguments⁅1⁆)
                if library.length() == 0 || symbol.length() == 0 {
                    self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_c_import", "", [], origin, attr.span)
                    return None
                }
                source = Some(ImportedC { binding: ForeignCImport { library: library, symbol: symbol, span: attr.span } })
            }
            i = i + 1
        }
        return source
    }

    micro provider_has_implementation(self, provider: ValkyrieFunctionSymbol) -> bool {
        let source: CallableSource = match provider.implementation {
            case None: return false
            case Some(bound): bound
        }
        if source.is_contract() { return false }
        if !source.has_body() { return source.c_import().is_some() }
        let module: ValkyrieModule = self._modules⁅provider.module_index⁆
        let index: i32 = module.functions⁅provider.function_index⁆.body_block
        if index < 0 || index as usize >= module.blocks.length() { return false }
        let block: ValkyrieBlock = module.blocks⁅index as usize⁆
        return block.statements.length() > 0 || block.has_tail
    }
}
