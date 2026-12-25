namespace nyar.vm.jvm;

using nyar.vm.jvm;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

# 常量池索引按 JVM 惯例 1 基；0 与超出长度都属于越界。
structure JvmCpIndex { value: u32 }

# 常量池条目模型。只保存已解码的身份号；名称字符串与描述符文本由格式库在解码阶段归约。
unite JvmCpEntry {
    ClassEntry { name: JvmBinaryNameId, defining_loader: JvmDefiningLoaderId }
    FieldEntry { owner: JvmClassKey, name: JvmMethodNameId, descriptor: JvmDescriptorId }
    MethodEntry { owner: JvmClassKey, name: JvmMethodNameId, descriptor: JvmDescriptorId, declared_interface: bool }
}

# 解析错误分类：越界、条目种类不符、定义加载器不符、成员缺失、名称/描述符不匹配、
# 不可访问、目标类未初始化、接口方法引用种类不符。
enums JvmResolveError {
    CpIndexOutOfRange
    CpEntryNotReference
    ClassOwnerLoaderMismatch
    MemberNotFound
    NameDescriptorMismatch
    MemberNotAccessible
    ClassNotInitialized
    InterfaceMethodMismatch
}

# 解析成功后建立的已检查引用。解析阶段只核对身份与前置条件，不授予调用权限。
structure JvmResolvedField {
    owner: JvmClassKey
    field: JvmFieldId
    signature: JvmFieldSignature
}

structure JvmResolvedMethod {
    owner: JvmClassKey
    method: JvmMethodId
    signature: JvmMethodSignature
}

class JvmConstantPool {
    _entries: ArrayList<JvmCpEntry>
}

imply JvmConstantPool {
    micro new() -> Self {
        return JvmConstantPool { _entries: ArrayList::new(0) }
    }

    micro length(self) -> usize {
        return self._entries.length()
    }

    micro push(mut self, entry: JvmCpEntry) -> unit {
        self._entries.push(entry)
    }

    # 边界核对后取条目；越界返回 CpIndexOutOfRange，不做隐式回退到第 0 项。
    micro entry_at(self, index: JvmCpIndex) -> Result<JvmCpEntry, JvmResolveError> {
        if index.value == 0 || index.value as usize > self._entries.length() {
            return Fail(CpIndexOutOfRange)
        }
        return Fine(self._entries⁅(index.value - 1) as usize)
    }
}

# 类引用解析：核对定义加载器与条目种类；返回的类键已加载器身份核对。
micro jvm_resolve_class_ref(pool: JvmConstantPool, index: JvmCpIndex, expected_loader: JvmDefiningLoaderId) -> Result<JvmClassKey, JvmResolveError> {
    let entry: JvmCpEntry = match pool.entry_at(index) {
        case Fine(value): value
        case Fail(reason): return Fail(reason)
    }
    match entry {
        case ClassEntry { name, defining_loader }:
            if defining_loader.value != expected_loader.value { return Fail(ClassOwnerLoaderMismatch) }
            return Fine(JvmClassKey { loader: defining_loader, name: name })
        else: Fail(CpEntryNotReference)
    }
}

# 字段引用解析：目标类必须已初始化；成员必须存在、属主类一致、名称与描述符匹配且可访问。
micro jvm_resolve_field_ref(pool: JvmConstantPool, index: JvmCpIndex, candidate: Option<JvmFieldDef>, target_initialized: bool) -> Result<JvmResolvedField, JvmResolveError> {
    let entry: JvmCpEntry = match pool.entry_at(index) {
        case Fine(value): value
        case Fail(reason): return Fail(reason)
    }
    match entry {
        case FieldEntry { owner, name, descriptor }:
            if !target_initialized { return Fail(ClassNotInitialized) }
            let found: JvmFieldDef = match candidate {
                case Some(value): value
                case None: return Fail(MemberNotFound)
            }
            if !jvm_same_class(found.owner, owner) { return Fail(MemberNotFound) }
            let signature: JvmFieldSignature = JvmFieldSignature { name: name, descriptor: descriptor }
            if !jvm_same_field_signature(found.signature, signature) { return Fail(NameDescriptorMismatch) }
            if !found.flags.is_public { return Fail(MemberNotAccessible) }
            return Fine(JvmResolvedField { owner: owner, field: found.id, signature: signature })
        else: Fail(CpEntryNotReference)
    }
}

# 方法引用解析：除字段核对项外，还核对方法引用种类（类方法/接口方法）与声明一致。
micro jvm_resolve_method_ref(pool: JvmConstantPool, index: JvmCpIndex, candidate: Option<JvmMethodDef>, target_initialized: bool) -> Result<JvmResolvedMethod, JvmResolveError> {
    let entry: JvmCpEntry = match pool.entry_at(index) {
        case Fine(value): value
        case Fail(reason): return Fail(reason)
    }
    match entry {
        case MethodEntry { owner, name, descriptor, declared_interface }:
            if !target_initialized { return Fail(ClassNotInitialized) }
            let found: JvmMethodDef = match candidate {
                case Some(value): value
                case None: return Fail(MemberNotFound)
            }
            if !jvm_same_class(found.owner, owner) { return Fail(MemberNotFound) }
            let signature: JvmMethodSignature = JvmMethodSignature { name: name, descriptor: descriptor }
            if !jvm_same_method_signature(found.signature, signature) { return Fail(NameDescriptorMismatch) }
            if found.declared_interface != declared_interface { return Fail(InterfaceMethodMismatch) }
            if !found.flags.is_public { return Fail(MemberNotAccessible) }
            return Fine(JvmResolvedMethod { owner: owner, method: found.id, signature: signature })
        else: Fail(CpEntryNotReference)
    }
}
