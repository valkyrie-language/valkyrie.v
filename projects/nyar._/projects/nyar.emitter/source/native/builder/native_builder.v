namespace nyar.emitter.native.builder;

using nyar.emitter.native.machine;
using std.collection.{ArrayList};
using std.types.{Result};

class NativeBlockDraft {
    id: NativeBlockId
    instructions: ArrayList<NativeInstruction>
    terminator: NativeTerminator
}

class NativeFunctionDraft {
    id: NativeFunctionId
    signature: NativeSignature
    blocks: ArrayList<NativeBlockDraft>
}

class NativeModuleBuilder {
    functions: ArrayList<NativeFunctionDraft>
    imports: ArrayList<NativeImportRequest>
    data_sections: ArrayList<NativeDataSection>
    exports: ArrayList<NativeExport>
    next_function: u32
    next_import: u32
    next_data: u32
    next_export: u32
    next_block: u32
    next_value: u32
    has_entry: bool
    entry_function: NativeFunctionId
    error: utf8
}

micro native_builder() -> NativeModuleBuilder {
    return NativeModuleBuilder {
        functions: ArrayList::new(0),
        imports: ArrayList::new(0),
        data_sections: ArrayList::new(0),
        exports: ArrayList::new(0),
        next_function: 0 as u32,
        next_import: 0 as u32,
        next_data: 0 as u32,
        next_export: 0 as u32,
        next_block: 0 as u32,
        next_value: 0 as u32,
        has_entry: false,
        entry_function: NativeFunctionId { value: 0 as u32 },
        error: ""
    }
}

micro native_builder_function_index(builder: NativeModuleBuilder, function: NativeFunctionId) -> i32 {
    let mut index: usize = 0
    while index < builder.functions.length() {
        if builder.functions⁅index⁆.id.value == function.value {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro native_builder_block_index(function: NativeFunctionDraft, block: NativeBlockId) -> i32 {
    let mut index: usize = 0
    while index < function.blocks.length() {
        if function.blocks⁅index⁆.id.value == block.value {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro native_builder_allocate_value(mut builder: NativeModuleBuilder) -> NativeValueId {
    let id: NativeValueId = NativeValueId { value: builder.next_value }
    builder.next_value = builder.next_value + 1 as u32
    return id
}

imply NativeModuleBuilder {
    micro declare_import(mut self, library: utf8, symbol: utf8) -> Result<NativeImportId, utf8> {
        if library.length() == 0 || symbol.length() == 0 {
            return Fail("Native 外部导入缺少库名或符号名")
        }
        let mut index: usize = 0
        while index < self.imports.length() {
            let existing: NativeImportRequest = self.imports⁅index⁆
            if existing.library == library && existing.symbol == symbol {
                return Fine(existing.id)
            }
            index = index + 1
        }
        let id: NativeImportId = NativeImportId { value: self.next_import }
        self.next_import = self.next_import + 1 as u32
        self.imports.push(native_import_request(id.value, library, symbol))
        return Fine(id)
    }

    micro declare_data(mut self, bytes: [u8]) -> NativeDataId {
        return self.declare_data_with_writability(bytes, false)
    }

    micro declare_writable_data(mut self, bytes: [u8]) -> NativeDataId {
        return self.declare_data_with_writability(bytes, true)
    }

    micro declare_data_with_writability(mut self, bytes: [u8], writable: bool) -> NativeDataId {
        let id: NativeDataId = NativeDataId { value: self.next_data }
        self.next_data = self.next_data + 1 as u32
        self.data_sections.push(NativeDataSection { id: id, bytes: bytes, writable: writable })
        return id
    }

    micro declare_function(mut self, signature: NativeSignature) -> NativeFunctionId {
        let id: NativeFunctionId = NativeFunctionId { value: self.next_function }
        self.next_function = self.next_function + 1 as u32
        self.functions.push(NativeFunctionDraft {
            id: id,
            signature: signature,
            blocks: ArrayList::new(0)
        })
        return id
    }

    micro set_entry(mut self, function: NativeFunctionId) -> Result<bool, utf8> {
        let function_index: i32 = native_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("Native 入口引用不存在的函数身份")
        }
        if self.functions⁅function_index as usize⁆.blocks.length() == 0 {
            return Fail("Native 入口函数缺少基本块")
        }
        self.has_entry = true
        self.entry_function = function
        return Fine(true)
    }

    micro export_function(mut self, function: NativeFunctionId, name: utf8) -> Result<NativeExportId, utf8> {
        if name.length() == 0 {
            return Fail("Native 导出缺少公开名称")
        }
        if native_builder_function_index(self, function) < 0 {
            return Fail("Native 导出引用不存在的函数身份")
        }
        let mut index: usize = 0
        while index < self.exports.length() {
            if self.exports⁅index⁆.name == name {
                return Fail("Native 导出公开名称重复")
            }
            index = index + 1
        }
        let id: NativeExportId = NativeExportId { value: self.next_export }
        self.next_export = self.next_export + 1 as u32
        self.exports.push(NativeExport { id: id, function: function, name: name })
        return Fine(id)
    }

    micro create_block(mut self, function: NativeFunctionId) -> Result<NativeBlockId, utf8> {
        let function_index: i32 = native_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("基本块引用不存在的函数身份")
        }
        let id: NativeBlockId = NativeBlockId { value: self.next_block }
        self.next_block = self.next_block + 1 as u32
        self.functions⁅function_index as usize⁆.blocks.push(NativeBlockDraft {
            id: id,
            instructions: ArrayList::new(0),
            terminator: Unreachable
        })
        return Fine(id)
    }

    micro block_count(self, function: NativeFunctionId) -> usize {
        let function_index: i32 = native_builder_function_index(self, function)
        if function_index < 0 {
            return 0
        }
        return self.functions⁅function_index as usize⁆.blocks.length()
    }

    micro parameter(
        mut self,
        function: NativeFunctionId,
        block: NativeBlockId,
        index: u32,
        scalar: NativeScalar
    ) -> Result<NativeValueId, utf8> {
        let function_index: i32 = native_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("参数发布引用不存在的函数身份")
        }
        let draft: NativeFunctionDraft = self.functions⁅function_index as usize⁆
        if (index as usize) >= draft.signature.parameters.length() {
            return Fail("参数下标超出函数签名")
        }
        let block_index: i32 = native_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("参数发布引用不存在的基本块")
        }
        let result: NativeValueId = native_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(Parameter {
            index: index,
            scalar: scalar,
            result: result
        })
        return Fine(result)
    }

    micro integer_constant(
        mut self,
        function: NativeFunctionId,
        block: NativeBlockId,
        value: i64
    ) -> Result<NativeValueId, utf8> {
        let function_index: i32 = native_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("整数常量引用不存在的函数身份")
        }
        let draft: NativeFunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = native_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("整数常量引用不存在的基本块")
        }
        let result: NativeValueId = native_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(IntegerConstant {
            value: value,
            result: result
        })
        return Fine(result)
    }

    micro integer_unary(
        mut self,
        function: NativeFunctionId,
        block: NativeBlockId,
        operation: NativeUnaryOperation,
        scalar: NativeScalar,
        operand: NativeValueId
    ) -> Result<NativeValueId, utf8> {
        let function_index: i32 = native_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("整数一元运算引用不存在的函数身份")
        }
        let draft: NativeFunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = native_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("整数一元运算引用不存在的基本块")
        }
        let result: NativeValueId = native_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(IntegerUnary {
            operation: operation,
            scalar: scalar,
            operand: operand,
            result: result
        })
        return Fine(result)
    }

    micro integer_binary(
        mut self,
        function: NativeFunctionId,
        block: NativeBlockId,
        operation: NativeIntegerBinaryOperation,
        scalar: NativeScalar,
        lhs: NativeValueId,
        rhs: NativeValueId,
        overflow: NativeOverflowBehavior
    ) -> Result<NativeValueId, utf8> {
        let function_index: i32 = native_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("整数运算引用不存在的函数身份")
        }
        let draft: NativeFunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = native_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("整数运算引用不存在的基本块")
        }
        let result: NativeValueId = native_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(IntegerBinary {
            operation: operation,
            scalar: scalar,
            lhs: lhs,
            rhs: rhs,
            overflow: overflow,
            result: result
        })
        return Fine(result)
    }

    micro compare(
        mut self,
        function: NativeFunctionId,
        block: NativeBlockId,
        operation: NativeCompareOperation,
        scalar: NativeScalar,
        lhs: NativeValueId,
        rhs: NativeValueId
    ) -> Result<NativeValueId, utf8> {
        let function_index: i32 = native_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("比较运算引用不存在的函数身份")
        }
        let draft: NativeFunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = native_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("比较运算引用不存在的基本块")
        }
        let result: NativeValueId = native_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(Compare {
            operation: operation,
            scalar: scalar,
            lhs: lhs,
            rhs: rhs,
            result: result
        })
        return Fine(result)
    }

    micro call(
        mut self,
        function: NativeFunctionId,
        block: NativeBlockId,
        callee: NativeFunctionId,
        arguments: [NativeValueId]
    ) -> Result<NativeValueId, utf8> {
        let function_index: i32 = native_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("调用引用不存在的调用者函数身份")
        }
        let callee_index: i32 = native_builder_function_index(self, callee)
        if callee_index < 0 {
            return Fail("调用引用不存在的目标函数身份")
        }
        let draft: NativeFunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = native_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("调用引用不存在的基本块")
        }
        let callee_draft: NativeFunctionDraft = self.functions⁅callee_index as usize⁆
        if arguments.length() != callee_draft.signature.parameters.length() {
            return Fail("调用实参数量与目标函数签名不符")
        }
        let result: NativeValueId = native_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(Call {
            callee: callee,
            arguments: arguments,
            result: result
        })
        return Fine(result)
    }

    micro call_import(
        mut self,
        function: NativeFunctionId,
        block: NativeBlockId,
        import_id: NativeImportId,
        arguments: [NativeValueId]
    ) -> Result<NativeValueId, utf8> {
        let function_index: i32 = native_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("外部调用引用不存在的调用者函数身份")
        }
        let mut found: bool = false
        let mut import_index: usize = 0
        while import_index < self.imports.length() {
            if self.imports⁅import_index⁆.id.value == import_id.value {
                found = true
            }
            import_index = import_index + 1
        }
        if !found {
            return Fail("外部调用引用不存在的导入身份")
        }
        let draft: NativeFunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = native_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("外部调用引用不存在的基本块")
        }
        let result: NativeValueId = native_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(CallImport {
            import_id: import_id,
            arguments: arguments,
            result: result
        })
        return Fine(result)
    }

    micro address_of_data(
        mut self,
        function: NativeFunctionId,
        block: NativeBlockId,
        data: NativeDataId,
        offset: u32
    ) -> Result<NativeValueId, utf8> {
        let function_index: i32 = native_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("数据地址引用不存在的函数身份")
        }
        let mut found: bool = false
        let mut data_index: usize = 0
        while data_index < self.data_sections.length() {
            if self.data_sections⁅data_index⁆.id.value == data.value {
                found = true
            }
            data_index = data_index + 1
        }
        if !found {
            return Fail("数据地址引用不存在的数据区身份")
        }
        let draft: NativeFunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = native_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("数据地址引用不存在的基本块")
        }
        let result: NativeValueId = native_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(DataAddress {
            data: data,
            offset: offset,
            result: result
        })
        return Fine(result)
    }

    micro integer_cast(
        mut self,
        function: NativeFunctionId,
        block: NativeBlockId,
        value: NativeValueId,
        from: NativeScalar,
        to: NativeScalar,
        kind: NativeCastKind
    ) -> Result<NativeValueId, utf8> {
        let function_index: i32 = native_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("整数转换引用不存在的函数身份")
        }
        let draft: NativeFunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = native_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("整数转换引用不存在的基本块")
        }
        let result: NativeValueId = native_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(IntegerCast {
            value: value,
            from: from,
            to: to,
            kind: kind,
            result: result
        })
        return Fine(result)
    }

    micro load(
        mut self,
        function: NativeFunctionId,
        block: NativeBlockId,
        base: NativeValueId,
        offset: i32,
        scalar: NativeScalar
    ) -> Result<NativeValueId, utf8> {
        let function_index: i32 = native_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("访存读取引用不存在的函数身份")
        }
        let draft: NativeFunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = native_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("访存读取引用不存在的基本块")
        }
        let result: NativeValueId = native_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(Load {
            base: base,
            offset: offset,
            scalar: scalar,
            result: result
        })
        return Fine(result)
    }

    micro store(
        mut self,
        function: NativeFunctionId,
        block: NativeBlockId,
        base: NativeValueId,
        offset: i32,
        scalar: NativeScalar,
        value: NativeValueId
    ) -> Result<bool, utf8> {
        let function_index: i32 = native_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("访存写入引用不存在的函数身份")
        }
        let draft: NativeFunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = native_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("访存写入引用不存在的基本块")
        }
        draft.blocks⁅block_index as usize⁆.instructions.push(Store {
            base: base,
            offset: offset,
            scalar: scalar,
            value: value
        })
        return Fine(true)
    }

    micro terminate(mut self, function: NativeFunctionId, block: NativeBlockId, terminator: NativeTerminator) -> Result<bool, utf8> {
        let function_index: i32 = native_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("终结符引用不存在的函数身份")
        }
        let draft: NativeFunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = native_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("终结符引用不存在的基本块")
        }
        match draft.blocks⁅block_index as usize⁆.terminator {
            case Unreachable:
                ()
            else:
                return Fail("基本块已有终结符，禁止覆盖")
        }
        match terminator {
            case BranchIfZero { then_block, else_block }:
                if native_builder_block_index(draft, then_block) < 0 {
                    return Fail("Native 分支 then 目标不属于当前函数")
                }
                if native_builder_block_index(draft, else_block) < 0 {
                    return Fail("Native 分支 else 目标不属于当前函数")
                }
            case Jump { target }:
                if native_builder_block_index(draft, target) < 0 {
                    return Fail("Native 跳转目标不属于当前函数")
                }
            else:
                ()
        }
        draft.blocks⁅block_index as usize⁆.terminator = terminator
        return Fine(true)
    }

    micro finish(self) -> Result<NativeModule, utf8> {
        if !self.has_entry {
            return Fail("Native 模块缺少入口函数")
        }
        let mut functions: ArrayList<NativeFunction> = ArrayList::new(self.functions.length())
        let mut function_index: usize = 0
        while function_index < self.functions.length() {
            let draft: NativeFunctionDraft = self.functions⁅function_index⁆
            let mut blocks: ArrayList<NativeBlock> = ArrayList::new(draft.blocks.length())
            let mut block_index: usize = 0
            while block_index < draft.blocks.length() {
                let block_draft: NativeBlockDraft = draft.blocks⁅block_index⁆
                match block_draft.terminator {
                    case Unreachable:
                        return Fail("Native 基本块缺少终结符")
                    else:
                        ()
                }
                blocks.push(NativeBlock {
                    id: block_draft.id,
                    instructions: block_draft.instructions.to_array(),
                    terminator: block_draft.terminator
                })
                block_index = block_index + 1
            }
            functions.push(NativeFunction {
                id: draft.id,
                signature: draft.signature,
                blocks: blocks.to_array()
            })
            function_index = function_index + 1
        }
        return Fine(NativeModule {
            functions: functions.to_array(),
            imports: self.imports.to_array(),
            data_sections: self.data_sections.to_array(),
            exports: self.exports.to_array(),
            entry: self.entry_function
        })
    }
}
