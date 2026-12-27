namespace nyar.emitter.native.x64;

using nyar.emitter.native.x64.program.{X64FunctionId, X64ImportId, X64ImportRequest};
using nyar.emitter.native.x64.assembly.{
    X64AssemblyItem, X64EncodedModule, X64TargetReference, X64TargetReferenceKind,
    Text, RData, Data, x64_assemble,
    Instruction, Label, LeaReference, JumpReference, BranchReference, CallReference, CallImport
};
using std.data.binary.{LabelId, DataLabel, data_define_label, data_set_label};
using std.data.binary.x64.{X64Instruction, Reg64, ConditionCode};
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail};

# x86-64 机器发射的容器中立产物。
# 本层只产出编码后的机器码、数据段字节与标签、重定位材料、结构化导入请求和入口/导出标签；
# 不描述容器头、节名或导入地址表布局；容器装配由 link 层消费本产物完成。

structure NativeX64Export {
    name: utf8
    label: LabelId
}

structure X64TextPointerFixup {
    offset: u32
    label: LabelId
}

class NativeX64ModuleEmitter {
    items: ArrayList<X64AssemblyItem>
    rdata: ArrayList<u8>
    rdata_labels: ArrayList<DataLabel>
    data: ArrayList<u8>
    data_labels: ArrayList<DataLabel>
    text_ptr_fixups: ArrayList<X64TextPointerFixup>
    imports: ArrayList<X64ImportRequest>
}

structure NativeX64Artifact {
    encoded: X64EncodedModule
    rdata: [u8]
    data: [u8]
    rdata_labels: [DataLabel]
    data_labels: [DataLabel]
    text_ptr_fixups: [X64TextPointerFixup]
    imports: [X64ImportRequest]
    entry_label: LabelId
    exports: [NativeX64Export]
}

micro native_x64_module_emitter() -> NativeX64ModuleEmitter {
    return NativeX64ModuleEmitter {
        items: ArrayList::new(0),
        rdata: ArrayList::new(0),
        rdata_labels: ArrayList::new(0),
        data: ArrayList::new(0),
        data_labels: ArrayList::new(0),
        text_ptr_fixups: ArrayList::new(0),
        imports: ArrayList::new(0)
    }
}

imply NativeX64ModuleEmitter {
    micro push(mut self, instruction: X64Instruction) -> unit {
        self.items.push(Instruction { instruction: instruction })
    }

    micro label(mut self, id: LabelId) -> unit {
        self.items.push(Label { id: id })
    }

    micro lea_text(mut self, dst: Reg64, label: LabelId) -> unit {
        self.items.push(LeaReference {
            dst: dst,
            reference: X64TargetReference { kind: Text, label: label }
        })
    }

    micro lea_rdata(mut self, dst: Reg64, label: LabelId) -> unit {
        self.items.push(LeaReference {
            dst: dst,
            reference: X64TargetReference { kind: RData, label: label }
        })
    }

    micro lea_data(mut self, dst: Reg64, label: LabelId) -> unit {
        self.items.push(LeaReference {
            dst: dst,
            reference: X64TargetReference { kind: Data, label: label }
        })
    }

    micro jump(mut self, label: LabelId) -> unit {
        self.items.push(JumpReference {
            reference: X64TargetReference { kind: Text, label: label }
        })
    }

    micro branch(mut self, cc: ConditionCode, label: LabelId) -> unit {
        self.items.push(BranchReference {
            cc: cc,
            reference: X64TargetReference { kind: Text, label: label }
        })
    }

    micro call_label(mut self, label: LabelId) -> unit {
        self.items.push(CallReference {
            reference: X64TargetReference { kind: Text, label: label }
        })
    }

    micro call_import(mut self, import_id: X64ImportId) -> unit {
        self.items.push(CallImport { import_id: import_id })
    }

    # 登记结构化导入请求并返回其在本产物导入表中的槽序。
    micro import_request(mut self, request: X64ImportRequest) -> usize {
        let mut index: usize = 0
        while index < self.imports.length() {
            if self.imports⁅index⁆.id.value == request.id.value {
                return index
            }
            index = index + 1
        }
        self.imports.push(request)
        return self.imports.length() - 1
    }

    # 按结构化导入身份取槽序；身份未登记时显式失败。
    micro import_slot(self, import_id: X64ImportId) -> Result<usize, utf8> {
        let mut index: usize = 0
        while index < self.imports.length() {
            if self.imports⁅index⁆.id.value == import_id.value {
                return Fine(index)
            }
            index = index + 1
        }
        return Fail("x64 发射缺少导入登记：{import_id.value}")
    }

    micro add_data(mut self, label: LabelId, data: [u8]) -> u32 {
        let offset: u32 = self.data.length() as u32
        match data_define_label(self.data_labels, label, offset) {
            case Fine(_): ()
            case Fail(_): data_set_label(self.data_labels, label, offset)
        }
        let mut index: usize = 0
        while index < data.length() {
            self.data.push(data⁅index⁆)
            index = index + 1
        }
        return offset
    }

    # 向只读数据段追加数据并返回标签偏移；尾部补 NUL 分隔。
    micro add_rdata(mut self, label: LabelId, data: [u8]) -> u32 {
        let offset: u32 = self.rdata.length() as u32
        match data_define_label(self.rdata_labels, label, offset) {
            case Fine(_): ()
            case Fail(_): data_set_label(self.rdata_labels, label, offset)
        }
        let mut index: usize = 0
        while index < data.length() {
            self.rdata.push(data⁅index⁆)
            index = index + 1
        }
        self.rdata.push(0 as u8)
        return offset
    }

    # 在只读数据段追加指向机器码标签的 8 字节指针槽。
    micro add_rdata_text_ptr(mut self, slot_label: LabelId, text_label: LabelId) -> u32 {
        let offset: u32 = self.rdata.length() as u32
        match data_define_label(self.rdata_labels, slot_label, offset) {
            case Fine(_): ()
            case Fail(_): data_set_label(self.rdata_labels, slot_label, offset)
        }
        let mut index: usize = 0
        while index < 8 {
            self.rdata.push(0 as u8)
            index = index + 1
        }
        self.text_ptr_fixups.push(X64TextPointerFixup { offset: offset, label: text_label })
        return offset
    }

    # 结束编码并冻结为容器中立产物。
    micro finish(self, entry_label: LabelId, exports: [NativeX64Export]) -> Result<NativeX64Artifact, utf8> {
        let encoded: X64EncodedModule = match x64_assemble(self.items.to_array()) {
            case Fine(module):
                module
            case Fail(error):
                return Fail(error)
        }
        return Fine(NativeX64Artifact {
            encoded: encoded,
            rdata: self.rdata.to_array(),
            data: self.data.to_array(),
            rdata_labels: self.rdata_labels.to_array(),
            data_labels: self.data_labels.to_array(),
            text_ptr_fixups: self.text_ptr_fixups.to_array(),
            imports: self.imports.to_array(),
            entry_label: entry_label,
            exports: exports
        })
    }
}
