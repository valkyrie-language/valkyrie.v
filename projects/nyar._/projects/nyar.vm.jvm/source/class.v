namespace nyar.vm.jvm;

using nyar.vm.jvm;
using std.types.{Result, Fine, Fail, Option, Some, None};

# 方法/字段在类内的身份与签名。名称与描述符都是已解析的身份号，不携带待解释的文本。
structure JvmMethodNameId { value: u64 }
structure JvmDescriptorId { value: u64 }
structure JvmMethodId { value: u64 }
structure JvmFieldId { value: u64 }

# 访问标志按结构化布尔位表达，不用整数掩码；目标平台的标志映射由 emitter 负责。
structure JvmAccessFlags {
    is_public: bool
    is_final: bool
    is_static: bool
    is_abstract: bool
    is_synthetic: bool
}

structure JvmMethodSignature {
    name: JvmMethodNameId
    descriptor: JvmDescriptorId
}

structure JvmFieldSignature {
    name: JvmMethodNameId
    descriptor: JvmDescriptorId
}

micro jvm_same_method_signature(left: JvmMethodSignature, right: JvmMethodSignature) -> bool {
    return left.name.value == right.name.value && left.descriptor.value == right.descriptor.value
}

micro jvm_same_field_signature(left: JvmFieldSignature, right: JvmFieldSignature) -> bool {
    return left.name.value == right.name.value && left.descriptor.value == right.descriptor.value
}

structure JvmMethodDef {
    id: JvmMethodId
    owner: JvmClassKey
    signature: JvmMethodSignature
    flags: JvmAccessFlags
    declared_interface: bool
    max_locals: usize
    max_stack: usize
}

structure JvmFieldDef {
    id: JvmFieldId
    owner: JvmClassKey
    signature: JvmFieldSignature
    flags: JvmAccessFlags
    static_slot: usize
}

# 类定义：父类、接口、方法表、字段表。方法表与字段表只收录已通过验证的成员；
# 本结构不解释 class 字节格式，格式库解码后填入这些描述。
structure JvmClassDef {
    key: JvmClassKey
    superclass: Option<JvmClassKey>
    interfaces: [JvmClassKey]
    flags: JvmAccessFlags
    methods: [JvmMethodDef]
    fields: [JvmFieldDef]
}

micro jvm_find_method(def: JvmClassDef, signature: JvmMethodSignature) -> Option<JvmMethodDef> {
    let mut index: usize = 0
    while index < def.methods.length() {
        let candidate: JvmMethodDef = def.methods⁅index⁆
        if jvm_same_method_signature(candidate.signature, signature) { return Some(candidate) }
        index = index + 1
    }
    return None
}

micro jvm_find_field(def: JvmClassDef, signature: JvmFieldSignature) -> Option<JvmFieldDef> {
    let mut index: usize = 0
    while index < def.fields.length() {
        let candidate: JvmFieldDef = def.fields⁅index⁆
        if jvm_same_field_signature(candidate.signature, signature) { return Some(candidate) }
        index = index + 1
    }
    return None
}

# 验证错误分类：方法体缺失、局部槽位越界、操作数栈槽位越界、签名不匹配、父类环、非法访问标志。
enums JvmVerifyErrorKind {
    MethodBodyMissing
    LocalSlotOutOfRange
    StackSlotOutOfRange
    SignatureMismatch
    SuperclassCycle
    InvalidAccessFlag
}

structure JvmVerifyError {
    kind: JvmVerifyErrorKind
    member: Option<JvmMethodId>
    detail: u64
}

# 验证证据：方法/字段计数与逐条错误。证据只陈述验证阶段的事实，不附带修复建议。
structure JvmVerifyProof {
    method_count: usize
    field_count: usize
    errors: [JvmVerifyError]
}

micro jvm_verify_proof_ok(proof: JvmVerifyProof) -> bool {
    return proof.errors.length() == 0
}

# 方法体范围核对：方法体必须存在；实际使用的局部槽位数与栈槽位数不得超过声明上限。
micro jvm_verify_method_body(def: JvmMethodDef, body_present: bool, local_slots: usize, stack_slots: usize) -> Result<unit, JvmVerifyError> {
    if !body_present {
        return Fail(JvmVerifyError { kind: MethodBodyMissing, member: Some(def.id), detail: 0 })
    }
    if local_slots > def.max_locals {
        return Fail(JvmVerifyError { kind: LocalSlotOutOfRange, member: Some(def.id), detail: local_slots as u64 })
    }
    if stack_slots > def.max_stack {
        return Fail(JvmVerifyError { kind: StackSlotOutOfRange, member: Some(def.id), detail: stack_slots as u64 })
    }
    return Fine(())
}

# 父类链核对：本类必须有父类（除语言根外），且父类键不等于自身。
micro jvm_verify_superclass(def: JvmClassDef) -> Result<unit, JvmVerifyError> {
    match def.superclass {
        case None: Fine(())
        case Some(parent):
            if jvm_same_class(parent, def.key) {
                return Fail(JvmVerifyError { kind: SuperclassCycle, member: None, detail: 0 })
            }
            Fine(())
    }
}
