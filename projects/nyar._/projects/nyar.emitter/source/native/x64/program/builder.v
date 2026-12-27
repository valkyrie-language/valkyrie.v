namespace nyar.emitter.native.x64.program;

using nyar.emitter.native.x64.program;
using std.collection.{ArrayList, HashMap};
using std.types.{Result, Option, Some, None};

class X64BlockDraft {
    id: X64BlockId
    instructions: ArrayList<X64Operation>
    terminator: X64Terminator
}

class X64FunctionDraft {
    id: X64FunctionId
    signature: X64Signature
    blocks: ArrayList<X64BlockDraft>
    block_positions: HashMap<u64, i32>
}

class X64ModuleBuilder {
    functions: ArrayList<X64FunctionDraft>
    imports: ArrayList<X64ImportRequest>
    data_sections: ArrayList<X64DataSection>
    exports: ArrayList<X64Export>
    next_function: u32
    next_import: u32
    next_data: u32
    next_export: u32
    next_block: u32
    next_value: u32
    has_entry: bool
    entry_function: X64FunctionId
    error: utf8
}

micro x64_builder() -> X64ModuleBuilder {
    return X64ModuleBuilder {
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
        entry_function: X64FunctionId { value: 0 as u32 },
        error: ""
    }
}

micro x64_builder_function_index(builder: X64ModuleBuilder, function: X64FunctionId) -> i32 {
    # Builder function identities are allocated in insertion order, never removed.
    let position: usize = function.value as usize
    if position >= builder.functions.length() || builder.functions⁅position⁆.id.value != function.value { return -1 }
    return position as i32
}

micro x64_builder_block_index(function: X64FunctionDraft, block: X64BlockId) -> i32 {
    match function.block_positions.get(block.value as u64) {
        case Some(position): return position
        case None: return -1
    }
}

micro x64_builder_allocate_value(mut builder: X64ModuleBuilder) -> X64ValueId {
    let id: X64ValueId = X64ValueId { value: builder.next_value }
    builder.next_value = builder.next_value + 1 as u32
    return id
}

imply X64ModuleBuilder {
    micro declare_import(mut self, library: utf8, symbol: utf8) -> Result<X64ImportId, utf8> {
        if library.length() == 0 || symbol.length() == 0 {
            return Fail("Native 外部导入缺少库名或符号名")
        }
        let mut index: usize = 0
        while index < self.imports.length() {
            let existing: X64ImportRequest = self.imports⁅index⁆
            if existing.library == library && existing.symbol == symbol {
                return Fine(existing.id)
            }
            index = index + 1
        }
        let id: X64ImportId = X64ImportId { value: self.next_import }
        self.next_import = self.next_import + 1 as u32
        self.imports.push(x64_import_request(id.value, library, symbol))
        return Fine(id)
    }

    micro declare_data(mut self, bytes: [u8]) -> X64DataId {
        return self.declare_data_with_writability(bytes, false)
    }

    micro declare_writable_data(mut self, bytes: [u8]) -> X64DataId {
        return self.declare_data_with_writability(bytes, true)
    }

    micro declare_data_with_writability(mut self, bytes: [u8], writable: bool) -> X64DataId {
        let id: X64DataId = X64DataId { value: self.next_data }
        self.next_data = self.next_data + 1 as u32
        self.data_sections.push(X64DataSection { id: id, bytes: bytes, writable: writable })
        return id
    }

    micro declare_function(mut self, signature: X64Signature) -> X64FunctionId {
        let id: X64FunctionId = X64FunctionId { value: self.next_function }
        self.next_function = self.next_function + 1 as u32
        self.functions.push(X64FunctionDraft {
            id: id,
            signature: signature,
            blocks: ArrayList::new(0),
            block_positions: HashMap::new(0)
        })
        return id
    }

    micro set_entry(mut self, function: X64FunctionId) -> Result<bool, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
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

    micro export_function(mut self, function: X64FunctionId, name: utf8) -> Result<X64ExportId, utf8> {
        if name.length() == 0 {
            return Fail("Native 导出缺少公开名称")
        }
        if x64_builder_function_index(self, function) < 0 {
            return Fail("Native 导出引用不存在的函数身份")
        }
        let mut index: usize = 0
        while index < self.exports.length() {
            if self.exports⁅index⁆.name == name {
                return Fail("Native 导出公开名称重复")
            }
            index = index + 1
        }
        let id: X64ExportId = X64ExportId { value: self.next_export }
        self.next_export = self.next_export + 1 as u32
        self.exports.push(X64Export { id: id, function: function, name: name })
        return Fine(id)
    }

    micro create_block(mut self, function: X64FunctionId) -> Result<X64BlockId, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("基本块引用不存在的函数身份")
        }
        let id: X64BlockId = X64BlockId { value: self.next_block }
        self.next_block = self.next_block + 1 as u32
        let draft: X64FunctionDraft = self.functions⁅function_index as usize⁆
        let old: Option<i32> = draft.block_positions.insert(id.value as u64, draft.blocks.length() as i32)
        draft.blocks.push(X64BlockDraft {
            id: id,
            instructions: ArrayList::new(0),
            terminator: Unreachable
        })
        return Fine(id)
    }

    micro block_count(self, function: X64FunctionId) -> usize {
        let function_index: i32 = x64_builder_function_index(self, function)
        if function_index < 0 {
            return 0
        }
        return self.functions⁅function_index as usize⁆.blocks.length()
    }

    micro parameter(
        mut self,
        function: X64FunctionId,
        block: X64BlockId,
        index: u32,
        scalar: X64Scalar
    ) -> Result<X64ValueId, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("参数发布引用不存在的函数身份")
        }
        let draft: X64FunctionDraft = self.functions⁅function_index as usize⁆
        if (index as usize) >= draft.signature.parameters.length() {
            return Fail("参数下标超出函数签名")
        }
        let block_index: i32 = x64_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("参数发布引用不存在的基本块")
        }
        let result: X64ValueId = x64_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(Parameter {
            index: index,
            scalar: scalar,
            result: result
        })
        return Fine(result)
    }

    micro integer_constant(
        mut self,
        function: X64FunctionId,
        block: X64BlockId,
        value: i64
    ) -> Result<X64ValueId, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("整数常量引用不存在的函数身份")
        }
        let draft: X64FunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = x64_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("整数常量引用不存在的基本块")
        }
        let result: X64ValueId = x64_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(IntegerConstant {
            value: value,
            result: result
        })
        return Fine(result)
    }

    micro integer_unary(
        mut self,
        function: X64FunctionId,
        block: X64BlockId,
        operation: NativeUnaryOperation,
        scalar: X64Scalar,
        operand: X64ValueId
    ) -> Result<X64ValueId, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("整数一元运算引用不存在的函数身份")
        }
        let draft: X64FunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = x64_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("整数一元运算引用不存在的基本块")
        }
        let result: X64ValueId = x64_builder_allocate_value(self)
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
        function: X64FunctionId,
        block: X64BlockId,
        operation: NativeIntegerBinaryOperation,
        scalar: X64Scalar,
        lhs: X64ValueId,
        rhs: X64ValueId,
        overflow: NativeOverflowBehavior
    ) -> Result<X64ValueId, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("整数运算引用不存在的函数身份")
        }
        let draft: X64FunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = x64_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("整数运算引用不存在的基本块")
        }
        let result: X64ValueId = x64_builder_allocate_value(self)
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

    # Add two machine words modulo 2^width. A narrow result is zero-extended;
    # interpretation as a signed quantity is a separate projection decision.
    micro wrapping_add(
        mut self,
        function: X64FunctionId,
        block: X64BlockId,
        lhs: X64ValueId,
        rhs: X64ValueId,
        width: usize
    ) -> Result<X64ValueId, utf8> {
        if width == 0 || width > 64 { return Fail("invalid x64 modular addition width") }
        if lhs.value >= self.next_value || rhs.value >= self.next_value {
            return Fail("unknown x64 addition operand")
        }
        let sum: X64ValueId = match self.integer_binary(function, block, Add, I64, lhs, rhs, Wrap) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        return self.low_bits(function, block, sum, width)
    }

    private micro low_bits(mut self, function: X64FunctionId, block: X64BlockId, word: X64ValueId, width: usize) -> Result<X64ValueId, utf8> {
        if width == 64 { return Fine(word) }
        let bits: u64 = ((1 as u64) << (width as u64)) - 1
        let mask: X64ValueId = match self.integer_constant(function, block, bits as i64) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        return self.integer_binary(function, block, BitAnd, I64, word, mask, Wrap)
    }

    # Interpret only the source bits, even when a foreign caller left the high
    # bits undefined. The result is always a zero-padded destination pattern.
    micro resize_word(mut self, function: X64FunctionId, block: X64BlockId, word: X64ValueId,
        source_bits: usize, destination_bits: usize, sign_extend: bool
    ) -> Result<X64ValueId, utf8> {
        if source_bits == 0 || source_bits > 64 || destination_bits == 0 || destination_bits > 64 {
            return Fail("invalid x64 word width")
        }
        if word.value >= self.next_value { return Fail("unknown x64 value") }
        if destination_bits <= source_bits { return self.low_bits(function, block, word, destination_bits) }
        if !sign_extend { return self.low_bits(function, block, word, source_bits) }
        let shift: X64ValueId = match self.integer_constant(function, block, (64 - source_bits) as i64) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let high: X64ValueId = match self.integer_binary(function, block, ShiftLeft, I64, word, shift, Wrap) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let extended: X64ValueId = match self.integer_binary(function, block, ShiftRightSigned, I64, high, shift, Wrap) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        return self.low_bits(function, block, extended, destination_bits)
    }

    micro compare(
        mut self,
        function: X64FunctionId,
        block: X64BlockId,
        operation: NativeCompareOperation,
        scalar: X64Scalar,
        lhs: X64ValueId,
        rhs: X64ValueId
    ) -> Result<X64ValueId, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("比较运算引用不存在的函数身份")
        }
        let draft: X64FunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = x64_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("比较运算引用不存在的基本块")
        }
        let result: X64ValueId = x64_builder_allocate_value(self)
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
        function: X64FunctionId,
        block: X64BlockId,
        callee: X64FunctionId,
        arguments: [X64ValueId]
    ) -> Result<X64ValueId, utf8> {
        let position: i32 = x64_builder_function_index(self, callee)
        if position < 0 || self.functions⁅position as usize⁆.signature.returns.is_none() {
            return Fail("local call does not produce a value")
        }
        match self.call_local(function, block, callee, arguments) {
            case Fine(result): return Fine(result.unwrap())
            case Fail(error): return Fail(error)
        }
    }

    micro call_local(
        mut self,
        function: X64FunctionId,
        block: X64BlockId,
        callee: X64FunctionId,
        arguments: [X64ValueId]
    ) -> Result<Option<X64ValueId>, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("调用引用不存在的调用者函数身份")
        }
        let callee_index: i32 = x64_builder_function_index(self, callee)
        if callee_index < 0 {
            return Fail("调用引用不存在的目标函数身份")
        }
        let draft: X64FunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = x64_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("调用引用不存在的基本块")
        }
        let callee_draft: X64FunctionDraft = self.functions⁅callee_index as usize⁆
        if arguments.length() != callee_draft.signature.parameters.length() {
            return Fail("调用实参数量与目标函数签名不符")
        }
        let mut result: Option<X64ValueId> = None
        if callee_draft.signature.returns.is_some() { result = Some(x64_builder_allocate_value(self)) }
        draft.blocks⁅block_index as usize⁆.instructions.push(Call {
            callee: callee,
            arguments: arguments,
            result: result
        })
        return Fine(result)
    }

    micro call_indirect(
        mut self,
        function: X64FunctionId,
        block: X64BlockId,
        address: X64ValueId,
        arguments: [X64ValueId],
        returns: Option<X64Scalar>
    ) -> Result<Option<X64ValueId>, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
        if function_index < 0 || address.value >= self.next_value { return Fail("invalid indirect call") }
        let draft: X64FunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = x64_builder_block_index(draft, block)
        if block_index < 0 { return Fail("missing indirect call block") }
        let mut result: Option<X64ValueId> = None
        if returns.is_some() { result = Some(x64_builder_allocate_value(self)) }
        draft.blocks⁅block_index as usize⁆.instructions.push(CallIndirect {
            address: address, arguments: arguments, result: result
        })
        return Fine(result)
    }

    micro call_import(
        mut self,
        function: X64FunctionId,
        block: X64BlockId,
        import_id: X64ImportId,
        arguments: [X64ValueId]
    ) -> Result<X64ValueId, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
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
        let draft: X64FunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = x64_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("外部调用引用不存在的基本块")
        }
        let result: X64ValueId = x64_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(CallImport {
            import_id: import_id,
            arguments: arguments,
            result: result
        })
        return Fine(result)
    }

    micro address_of_function(mut self, function: X64FunctionId, block: X64BlockId, callee: X64FunctionId) -> Result<X64ValueId, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
        if function_index < 0 || x64_builder_function_index(self, callee) < 0 {
            return Fail("invalid address_of_function request")
        }
        let draft: X64FunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = x64_builder_block_index(draft, block)
        if block_index < 0 { return Fail("unknown block") }
        let result: X64ValueId = x64_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(FunctionAddress { callee: callee, result: result })
        return Fine(result)
    }

    micro stack_area(mut self, function: X64FunctionId, block: X64BlockId, slots: u32) -> Result<X64ValueId, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
        if function_index < 0 || slots == 0 {
            return Fail("invalid stack_area request")
        }
        let draft: X64FunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = x64_builder_block_index(draft, block)
        if block_index < 0 { return Fail("unknown block") }
        let result: X64ValueId = x64_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(StackArea { slot_count: slots, result: result })
        return Fine(result)
    }

    micro address_of_data(
        mut self,
        function: X64FunctionId,
        block: X64BlockId,
        data: X64DataId,
        offset: u32
    ) -> Result<X64ValueId, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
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
        let draft: X64FunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = x64_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("数据地址引用不存在的基本块")
        }
        let result: X64ValueId = x64_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(DataAddress {
            data: data,
            offset: offset,
            result: result
        })
        return Fine(result)
    }

    micro integer_cast(
        mut self,
        function: X64FunctionId,
        block: X64BlockId,
        value: X64ValueId,
        from: X64Scalar,
        to: X64Scalar,
        kind: NativeCastKind
    ) -> Result<X64ValueId, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("整数转换引用不存在的函数身份")
        }
        let draft: X64FunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = x64_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("整数转换引用不存在的基本块")
        }
        let result: X64ValueId = x64_builder_allocate_value(self)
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
        function: X64FunctionId,
        block: X64BlockId,
        base: X64ValueId,
        offset: i32,
        width: X64MemoryWidth
    ) -> Result<X64ValueId, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("访存读取引用不存在的函数身份")
        }
        let draft: X64FunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = x64_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("访存读取引用不存在的基本块")
        }
        let result: X64ValueId = x64_builder_allocate_value(self)
        draft.blocks⁅block_index as usize⁆.instructions.push(Load {
            base: base,
            offset: offset,
            width: width,
            result: result
        })
        return Fine(result)
    }

    micro store(
        mut self,
        function: X64FunctionId,
        block: X64BlockId,
        base: X64ValueId,
        offset: i32,
        width: X64MemoryWidth,
        value: X64ValueId
    ) -> Result<bool, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("访存写入引用不存在的函数身份")
        }
        let draft: X64FunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = x64_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("访存写入引用不存在的基本块")
        }
        draft.blocks⁅block_index as usize⁆.instructions.push(Store {
            base: base,
            offset: offset,
            width: width,
            value: value
        })
        return Fine(true)
    }

    micro terminate(mut self, function: X64FunctionId, block: X64BlockId, terminator: X64Terminator) -> Result<bool, utf8> {
        let function_index: i32 = x64_builder_function_index(self, function)
        if function_index < 0 {
            return Fail("终结符引用不存在的函数身份")
        }
        let draft: X64FunctionDraft = self.functions⁅function_index as usize⁆
        let block_index: i32 = x64_builder_block_index(draft, block)
        if block_index < 0 {
            return Fail("终结符引用不存在的基本块")
        }
        let mut block_draft: X64BlockDraft = draft.blocks⁅block_index as usize⁆
        match block_draft.terminator {
            case Unreachable:
                ()
            else:
                return Fail("基本块已有终结符，禁止覆盖")
        }
        match terminator {
            case ReturnVoid:
                if draft.signature.returns.is_some() { return Fail("missing return value") }
            case ReturnValue { value }:
                if draft.signature.returns.is_none() || value.value >= self.next_value { return Fail("invalid return value") }
            case BranchIfZero { then_block, else_block }:
                if x64_builder_block_index(draft, then_block) < 0 {
                    return Fail("Native 分支 then 目标不属于当前函数")
                }
                if x64_builder_block_index(draft, else_block) < 0 {
                    return Fail("Native 分支 else 目标不属于当前函数")
                }
            case Jump { target }:
                if x64_builder_block_index(draft, target) < 0 {
                    return Fail("Native 跳转目标不属于当前函数")
                }
            else:
                ()
        }
        block_draft.terminator = terminator
        return Fine(true)
    }

    micro finish(self) -> Result<X64Module, utf8> {
        if !self.has_entry {
            return Fail("Native 模块缺少入口函数")
        }
        let mut functions: ArrayList<X64Function> = ArrayList::new(self.functions.length())
        let mut function_index: usize = 0
        while function_index < self.functions.length() {
            let draft: X64FunctionDraft = self.functions⁅function_index⁆
            let mut blocks: ArrayList<X64Block> = ArrayList::new(draft.blocks.length())
            let mut block_index: usize = 0
            while block_index < draft.blocks.length() {
                let block_draft: X64BlockDraft = draft.blocks⁅block_index⁆
                match block_draft.terminator {
                    case Unreachable:
                        return Fail("Native 基本块缺少终结符")
                    else:
                        ()
                }
                blocks.push(X64Block {
                    id: block_draft.id,
                    instructions: block_draft.instructions.to_array(),
                    terminator: block_draft.terminator
                })
                block_index = block_index + 1
            }
            functions.push(X64Function {
                id: draft.id,
                signature: draft.signature,
                blocks: blocks.to_array()
            })
            function_index = function_index + 1
        }
        return Fine(X64Module {
            functions: functions.to_array(),
            imports: self.imports.to_array(),
            data_sections: self.data_sections.to_array(),
            exports: self.exports.to_array(),
            entry: self.entry_function
        })
    }
}
