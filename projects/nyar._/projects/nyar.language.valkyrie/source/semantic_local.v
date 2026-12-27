namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.hir;
using std.data.text.valkyrie;
using std.collection.{ArrayList};
using std.types.{Option, Some, None};

structure ValkyrieBoundCapture {
    source: LocalId
    field: CaptureFieldId
    local: LocalId
    ty: ValkyrieCheckedType
    shared: bool
}

class ValkyrieLocalFrame {
    owner: DeclarationId
    next: usize
    captures: ArrayList<ValkyrieBoundCapture>
}

imply ValkyrieLocalFrame {
    micro allocate(mut self) -> LocalId {
        let local: LocalId = LocalId { owner: self.owner, index: self.next }
        self.next = self.next + 1
        return local
    }

    # Forward through every intervening lambda. A writable source denotes one
    # shared cell even for a child that only reads it.
    micro capture(mut self, source: LocalId, ty: ValkyrieCheckedType, shared: bool) -> ValkyrieBoundCapture {
        let mut index: usize = 0
        while index < self.captures.length() {
            let item: ValkyrieBoundCapture = self.captures⁅index⁆
            if source.owner.index == item.source.owner.index && source.index == item.source.index {
                return item
            }
            index = index + 1
        }
        let local: LocalId = self.allocate()
        let item: ValkyrieBoundCapture = ValkyrieBoundCapture {
            source: source, field: CaptureFieldId { owner: self.owner, index: index },
            local: local, ty: ty, shared: shared
        }
        self.captures.push(item)
        return item
    }
}

structure ValkyrieLocalUse {
    local: LocalId
    capture: Option<CaptureFieldId>
}

class ValkyrieLocalBindings {
    expressions: [Option<ValkyrieLocalUse>]
    statements: [Option<LocalId>]
    functions: [Option<ValkyrieLocalFrame>]
}

micro valkyrie_local_bindings(expressions: usize, statements: usize, functions: usize) -> ValkyrieLocalBindings {
    let mut uses: ArrayList<Option<ValkyrieLocalUse>> = ArrayList::new(expressions)
    let mut lets: ArrayList<Option<LocalId>> = ArrayList::new(statements)
    let mut frames: ArrayList<Option<ValkyrieLocalFrame>> = ArrayList::new(functions)
    while uses.length() < expressions { uses.push(None) }
    while lets.length() < statements { lets.push(None) }
    while frames.length() < functions { frames.push(None) }
    return ValkyrieLocalBindings {
        expressions: uses.to_array(), statements: lets.to_array(), functions: frames.to_array()
    }
}

imply ValkyrieAnalyzer {
    micro enter_local_frame(mut self, function_index: usize) -> bool {
        let symbol: i32 = self._body.symbols⁅function_index⁆
        if symbol < 0 {
            self.fail_at_with_arguments(Typecheck, "valkyrie.hir.function_declaration_missing", "", [], self._current_module,
                self._body.functions⁅function_index⁆.span)
            return false
        }
        let frame: ValkyrieLocalFrame = ValkyrieLocalFrame {
            owner: DeclarationId { index: symbol as usize }, next: 0, captures: ArrayList::new(0)
        }
        self._local_frames.push(frame)
        self._local_bindings.functions⁅function_index⁆ = Some(frame)
        return true
    }

    micro declare_local(mut self, name: utf8, ty: utf8, is_mutable: bool, span: ValkyrieSpan) -> Option<LocalId> {
        return self.declare_checked_local(name, valkyrie_type_syntax(ty), is_mutable, span)
    }

    micro declare_checked_local(mut self, name: utf8, ty: ValkyrieCheckedType, is_mutable: bool, span: ValkyrieSpan) -> Option<LocalId> {
        self.check_value_application(ty, span)
        if self._failed { return None }
        if self._local_frames.length() == 0 {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.local_owner_missing", "",
                [DiagnosticArgument { name: "name", value: name }], self._current_module, span)
            return None
        }
        let depth: usize = self._local_frames.length() - 1
        let mut frame: ValkyrieLocalFrame = self._local_frames⁅depth⁆
        let local: LocalId = frame.allocate()
        self._current_locals.push(ValkyrieLocal {
            local: local, depth: depth, name: name, ty: ty, is_mutable: is_mutable
        })
        return Some(local)
    }

    micro bind_statement_local(mut self, stmt_id: i32, name: utf8, ty: ValkyrieCheckedType, is_mutable: bool) -> unit {
        let span: ValkyrieSpan = self._body.statements⁅stmt_id as usize⁆.span
        let local: Option<LocalId> = self.declare_checked_local(name, ty, is_mutable, span)
        self._local_bindings.statements⁅stmt_id as usize⁆ = local
    }

    micro bind_local_use(mut self, expr_id: i32, index: usize) -> unit {
        let binding: ValkyrieLocal = self._current_locals⁅index⁆
        let mut local: LocalId = binding.local
        let mut field: Option<CaptureFieldId> = None
        let mut depth: usize = binding.depth + 1
        while depth < self._local_frames.length() {
            let mut frame: ValkyrieLocalFrame = self._local_frames⁅depth⁆
            let capture: ValkyrieBoundCapture = frame.capture(local, binding.ty, binding.is_mutable)
            local = capture.local
            field = Some(capture.field)
            depth = depth + 1
        }
        self._local_bindings.expressions⁅expr_id as usize⁆ = Some(ValkyrieLocalUse { local: local, capture: field })
    }
}
