namespace nyar.emitter.native.x64.assembly;

using std.data.binary;
using std.data.binary.x64;
using nyar.emitter.native.x64.program;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

# x86-64 目标私有汇编流。
# 这里才允许出现标签、文本/只读数据引用、相对分支与导入调用槽；
# 每条具体指令的机器字节仍由 std.data.binary.x64 的纯单指令编码器产生。

enums X64TargetReferenceKind {
    Text
    RData
    Data
}

structure X64TargetReference {
    kind: X64TargetReferenceKind
    label: LabelId
}

enums X64FixupKind {
    RipRelative
    TextRelative
    ImportSlot
}

unite X64FixupSubject {
    Reference { reference: X64TargetReference }
    Import { import_id: X64ImportId }
}

structure X64Fixup {
    offset: u32
    kind: X64FixupKind
    subject: X64FixupSubject
}

unite X64AssemblyItem {
    [constructor]
    Instruction { instruction: X64Instruction }
    [constructor]
    Label { id: LabelId }
    [constructor]
    LeaReference { dst: Reg64, reference: X64TargetReference }
    [constructor]
    JumpReference { reference: X64TargetReference }
    [constructor]
    BranchReference { cc: ConditionCode, reference: X64TargetReference }
    [constructor]
    CallReference { reference: X64TargetReference }
    [constructor]
    CallImport { import_id: X64ImportId }
}

structure X64EncodedModule {
    text: [u8]
    fixups: [X64Fixup]
    labels: [DataLabel]
}

# 将纯单指令编码结果原样追加；含相对位移字段的单指令必须经结构化引用条目提交，
# 防止无绑定的 rel32/disp32 进入产物。
micro x64_append_encoded(mut buffer: DataByteBuffer, instruction: X64Instruction, allow_relative: bool) -> Result<Option<usize>, utf8> {
    match x64_encode_instruction(instruction) {
        case Fail(error):
            return Fail(x64_encoding_error_text(error))
        case Fine(encoded):
            let base: usize = buffer.position()
            let mut relative: Option<usize> = None
            match encoded.relative_displacement_offset {
                case Some(offset):
                    if !allow_relative {
                        return Fail("相对位移指令缺少结构化引用")
                    }
                    relative = Some(base + offset)
                case None:
                    relative = None
            }
            buffer.push_bytes(encoded.bytes)
            return Fine(relative)
    }
}

micro x64_assemble(items: [X64AssemblyItem]) -> Result<X64EncodedModule, utf8> {
    let mut buffer: DataByteBuffer = data_byte_buffer()
    let mut labels: ArrayList<DataLabel> = ArrayList::new(0)
    let mut fixups: ArrayList<X64Fixup> = ArrayList::new(0)
    let mut index: usize = 0
    while index < items.length() {
        match items⁅index⁆ {
            case Instruction { instruction }:
                match x64_append_encoded(buffer, instruction, false) {
                    case Fine(_): ()
                    case Fail(error): return Fail(error)
                }
            case Label { id }:
                if buffer.position() > 4294967295 as usize {
                    return Fail("x86-64 文本段超过 32 位布局范围")
                }
                match data_define_label(labels, id, buffer.position() as u32) {
                    case Fine(_): ()
                    case Fail(error): return Fail(error)
                }
            case LeaReference { dst, reference }:
                match x64_append_encoded(buffer, LeaRipRelative { dst: dst }, true) {
                    case Fail(error): return Fail(error)
                    case Fine(relative):
                        match relative {
                            case Some(offset):
                                if offset > 4294967295 as usize {
                                    return Fail("x86-64 修复位置超过 32 位范围")
                                }
                                fixups.push(X64Fixup {
                                    offset: offset as u32,
                                    kind: RipRelative,
                                    subject: Reference { reference: reference }
                                })
                            case None:
                                return Fail("LEA 缺少 RIP 相对位移字段")
                        }
                }
            case JumpReference { reference }:
                match x64_append_encoded(buffer, JmpRel32, true) {
                    case Fail(error): return Fail(error)
                    case Fine(relative):
                        match relative {
                            case Some(offset):
                                fixups.push(X64Fixup {
                                    offset: offset as u32,
                                    kind: TextRelative,
                                    subject: Reference { reference: reference }
                                })
                            case None:
                                return Fail("JMP 缺少 rel32 字段")
                        }
                }
            case BranchReference { cc, reference }:
                match x64_append_encoded(buffer, JccRel32 { cc: cc }, true) {
                    case Fail(error): return Fail(error)
                    case Fine(relative):
                        match relative {
                            case Some(offset):
                                fixups.push(X64Fixup {
                                    offset: offset as u32,
                                    kind: TextRelative,
                                    subject: Reference { reference: reference }
                                })
                            case None:
                                return Fail("Jcc 缺少 rel32 字段")
                        }
                }
            case CallReference { reference }:
                match x64_append_encoded(buffer, CallRel32, true) {
                    case Fail(error): return Fail(error)
                    case Fine(relative):
                        match relative {
                            case Some(offset):
                                fixups.push(X64Fixup {
                                    offset: offset as u32,
                                    kind: TextRelative,
                                    subject: Reference { reference: reference }
                                })
                            case None:
                                return Fail("CALL 缺少 rel32 字段")
                        }
                }
            case CallImport { import_id }:
                match x64_append_encoded(buffer, CallRipRelativeMem, true) {
                    case Fail(error): return Fail(error)
                    case Fine(relative):
                        match relative {
                            case Some(offset):
                                fixups.push(X64Fixup {
                                    offset: offset as u32,
                                    kind: ImportSlot,
                                    subject: Import { import_id: import_id }
                                })
                            case None:
                                return Fail("导入调用缺少 RIP 相对位移字段")
                        }
                }
        }
        index = index + 1
    }
    return Fine(X64EncodedModule {
        text: buffer.finish(),
        fixups: fixups.to_array(),
        labels: labels.to_array()
    })
}
