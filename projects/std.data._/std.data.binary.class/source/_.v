namespace std.data.binary.`class`;

using std.collection.{ArrayList};
using std.data.{DataOutcome, data_outcome_failed, data_outcome_of};
using std.diagnostic.{Diagnostic, new_span};
using std.text.{Utf8Builder};

# ClassFile 真实编码/读取：常量池、方法表与 Code 属性；不再返回空数组占位。

structure JvmEncodedMethod {
    name: utf8
    descriptor: utf8
    max_stack: u16
    max_locals: u16
    code_bytes: [i32]
}

structure JvmClassSummary {
    major_version: u16
    this_class_name: utf8
    super_class_name: utf8
    method_names: [utf8]
}

[tag(ClassBinaryResultKind)]
unite ClassBinaryResult<T> {
    [tag(0)]
    Fine { value: T }
    [tag(1)]
    Fail { error: Diagnostic }
}

micro class_binary_diagnostic(message: utf8, offset: usize) -> Diagnostic {
    return class_diagnostic(ClassDefect { detail: message }, new_span(offset, offset))
}

class ClassPoolBuilder {
    data: ArrayList<i32>
    count: i32
    utf8_texts: ArrayList<utf8>
    utf8_indices: ArrayList<u16>
}

imply ClassPoolBuilder {
    micro new() -> Self {
        return ClassPoolBuilder {
            data: ArrayList::new(64),
            count: 0,
            utf8_texts: ArrayList::new(0),
            utf8_indices: ArrayList::new(0)
        }
    }

    micro append_u16(mut self, value: u16) -> unit {
        self.data.push(((value >> 8) & 0xFF) as i32)
        self.data.push((value & 0xFF) as i32)
    }

    micro utf8(mut self, text: utf8) -> u16 {
        let mut index: usize = 0
        while index < self.utf8_texts.length() {
            if self.utf8_texts⁅index⁆ == text {
                return self.utf8_indices⁅index⁆
            }
            index = index + 1
        }
        let cp_index: u16 = (self.count + 1) as u16
        self.count = self.count + 1
        self.data.push(1)
        self.append_u16(text.byte_length() as u16)
        let mut byte_index: usize = 0
        while byte_index < text.byte_length() {
            self.data.push(text.byte_at(byte_index) as i32)
            byte_index = byte_index + 1
        }
        self.utf8_texts.push(text)
        self.utf8_indices.push(cp_index)
        return cp_index
    }

    micro class_ref(mut self, name: utf8) -> u16 {
        let name_index: u16 = self.utf8(name)
        let cp_index: u16 = (self.count + 1) as u16
        self.count = self.count + 1
        self.data.push(7)
        self.append_u16(name_index)
        return cp_index
    }

    micro name_and_type(mut self, name: utf8, descriptor: utf8) -> u16 {
        let name_index: u16 = self.utf8(name)
        let descriptor_index: u16 = self.utf8(descriptor)
        let cp_index: u16 = (self.count + 1) as u16
        self.count = self.count + 1
        self.data.push(12)
        self.append_u16(name_index)
        self.append_u16(descriptor_index)
        return cp_index
    }

    micro method_ref(mut self, owner: utf8, name: utf8, descriptor: utf8) -> u16 {
        let class_index: u16 = self.class_ref(owner)
        let nat_index: u16 = self.name_and_type(name, descriptor)
        let cp_index: u16 = (self.count + 1) as u16
        self.count = self.count + 1
        self.data.push(10)
        self.append_u16(class_index)
        self.append_u16(nat_index)
        return cp_index
    }
}

micro class_append_u16(out: ArrayList<i32>, value: u16) -> unit {
    out.push(((value >> 8) & 0xFF) as i32)
    out.push((value & 0xFF) as i32)
}

micro class_append_u32(out: ArrayList<i32>, value: u32) -> unit {
    out.push(((value >> 24) & 0xFF) as i32)
    out.push(((value >> 16) & 0xFF) as i32)
    out.push(((value >> 8) & 0xFF) as i32)
    out.push((value & 0xFF) as i32)
}

micro class_append_method(
    out: ArrayList<i32>,
    access_flags: u16,
    name_index: u16,
    descriptor_index: u16,
    code_name_index: u16,
    max_stack: u16,
    max_locals: u16,
    code_bytes: [i32]
) -> unit {
    class_append_u16(out, access_flags)
    class_append_u16(out, name_index)
    class_append_u16(out, descriptor_index)
    class_append_u16(out, 1)
    class_append_u16(out, code_name_index)
    let code_length: u32 = code_bytes.length() as u32
    class_append_u32(out, 12 as u32 + code_length)
    class_append_u16(out, max_stack)
    class_append_u16(out, max_locals)
    class_append_u32(out, code_length)
    let mut index: usize = 0
    while index < code_bytes.length() {
        out.push(code_bytes⁅index⁆ & 0xFF)
        index = index + 1
    }
    class_append_u16(out, 0)
    class_append_u16(out, 0)
}

micro jvm_encode_classfile_with_methods(
    binary_name: utf8,
    methods: [JvmEncodedMethod],
    string_texts: [utf8],
    string_utf8_indices: [u16],
    class_names: [utf8],
    invoke_owners: [utf8],
    invoke_names: [utf8],
    invoke_descs: [utf8],
    invoke_owner_ords: [u16]
) -> [i32] {
    let mut pool: ClassPoolBuilder = ClassPoolBuilder::new()
    let this_class: u16 = pool.class_ref(binary_name)
    let super_class: u16 = pool.class_ref("java/lang/Object")
    let code_name_index: u16 = pool.utf8("Code")
    let init_ref: u16 = pool.method_ref("java/lang/Object", "<init>", "()V")
    let init_name_index: u16 = pool.utf8("<init>")
    let init_desc_index: u16 = pool.utf8("()V")
    let mut index: usize = 0
    while index < string_texts.length() {
        pool.utf8(string_texts⁅index⁆)
        index = index + 1
    }
    index = 0
    while index < class_names.length() {
        pool.class_ref(class_names⁅index⁆)
        index = index + 1
    }
    index = 0
    while index < invoke_owners.length() && index < invoke_names.length() && index < invoke_descs.length() {
        let owner_ord: u16 = if index < invoke_owner_ords.length() { invoke_owner_ords⁅index⁆ } else { 0 }
        let mut owner: utf8 = invoke_owners⁅index⁆
        if (owner_ord as usize) < class_names.length() {
            owner = class_names⁅owner_ord as usize⁆
        }
        pool.method_ref(owner, invoke_names⁅index⁆, invoke_descs⁅index⁆)
        index = index + 1
    }
    let mut name_indices: ArrayList<u16> = ArrayList::new(methods.length())
    let mut desc_indices: ArrayList<u16> = ArrayList::new(methods.length())
    index = 0
    while index < methods.length() {
        name_indices.push(pool.utf8(methods⁅index⁆.name))
        desc_indices.push(pool.utf8(methods⁅index⁆.descriptor))
        index = index + 1
    }
    let mut out: ArrayList<i32> = ArrayList::new(128)
    class_append_u32(out, 0xCAFEBABE)
    class_append_u16(out, 0)
    class_append_u16(out, 52)
    class_append_u16(out, (pool.count + 1) as u16)
    let mut cp_index: usize = 0
    while cp_index < pool.data.length() {
        out.push(pool.data⁅cp_index⁆)
        cp_index = cp_index + 1
    }
    class_append_u16(out, 0x0021)
    class_append_u16(out, this_class)
    class_append_u16(out, super_class)
    class_append_u16(out, 0)
    class_append_u16(out, 0)
    class_append_u16(out, (methods.length + 1) as u16)
    let mut ctor_code: [i32] = [42, 183, ((init_ref >> 8) & 0xFF) as i32, (init_ref & 0xFF) as i32, 177]
    class_append_method(out, 0x0001, init_name_index, init_desc_index, code_name_index, 1, 1, ctor_code)
    index = 0
    while index < methods.length() {
        class_append_method(
            out,
            0x0009,
            name_indices⁅index⁆,
            desc_indices⁅index⁆,
            code_name_index,
            methods⁅index⁆.max_stack,
            methods⁅index⁆.max_locals,
            methods⁅index⁆.code_bytes
        )
        index = index + 1
    }
    class_append_u16(out, 0)
    return out.to_array()
}

micro class_big_u16(bytes: [i32], offset: usize) -> u16 {
    if offset + 1 >= bytes.length() { return 0 }
    return (((bytes⁅offset⁆ & 0xFF) << 8) | (bytes⁅offset + 1⁆ & 0xFF)) as u16
}

micro class_big_u32(bytes: [i32], offset: usize) -> u32 {
    if offset + 3 >= bytes.length() { return 0 }
    return (((bytes⁅offset⁆ & 0xFF) << 24) | ((bytes⁅offset + 1⁆ & 0xFF) << 16)
        | ((bytes⁅offset + 2⁆ & 0xFF) << 8) | (bytes⁅offset + 3⁆ & 0xFF)) as u32
}

micro class_decode_utf8(bytes: [i32], offset: usize, length: usize) -> utf8 {
    let mut builder: Utf8Builder = Utf8Builder::new(length)
    let mut index: usize = 0
    while index < length && offset + index < bytes.length() {
        builder.append((bytes⁅offset + index⁆ & 0xFF) as u8 as char)
        index = index + 1
    }
    return builder.build()
}

micro jvm_read_class_summary(bytes: [i32]) -> DataOutcome<JvmClassSummary> {
    if bytes.length() < 10 || class_big_u32(bytes, 0) != 0xCAFEBABE {
        return data_outcome_failed::<JvmClassSummary>([class_binary_diagnostic("invalid ClassFile magic", 0)])
    }
    let major: u16 = class_big_u16(bytes, 6)
    let cp_count: u16 = class_big_u16(bytes, 8)
    let mut cursor: usize = 10
    let mut utf8_offsets: ArrayList<usize> = ArrayList::new(cp_count as usize)
    let mut utf8_lengths: ArrayList<usize> = ArrayList::new(cp_count as usize)
    let mut class_name_indices: ArrayList<u16> = ArrayList::new(cp_count as usize)
    let mut cp_index: u16 = 1
    while cp_index < cp_count {
        if cursor >= bytes.length() {
            return data_outcome_failed::<JvmClassSummary>([class_binary_diagnostic("truncated constant pool", cursor)])
        }
        let tag: i32 = bytes⁅cursor⁆ & 0xFF
        cursor = cursor + 1
        utf8_offsets.push(0)
        utf8_lengths.push(0)
        class_name_indices.push(0)
        if tag == 1 {
            let length: usize = class_big_u16(bytes, cursor) as usize
            cursor = cursor + 2
            utf8_offsets⁅utf8_offsets.length() - 1⁆ = cursor
            utf8_lengths⁅utf8_lengths.length() - 1⁆ = length
            cursor = cursor + length
        } else if tag == 3 || tag == 4 || tag == 9 || tag == 10 || tag == 11 || tag == 12 || tag == 17 || tag == 18 {
            cursor = cursor + 4
        } else if tag == 5 || tag == 6 {
            cursor = cursor + 8
            utf8_offsets.push(0)
            utf8_lengths.push(0)
            class_name_indices.push(0)
            cp_index = cp_index + 1
        } else if tag == 7 {
            class_name_indices⁅class_name_indices.length() - 1⁆ = class_big_u16(bytes, cursor)
            cursor = cursor + 2
        } else if tag == 8 || tag == 16 || tag == 19 || tag == 20 {
            cursor = cursor + 2
        } else if tag == 15 {
            cursor = cursor + 3
        } else {
            return data_outcome_failed::<JvmClassSummary>([class_binary_diagnostic("unknown constant pool tag", cursor - 1)])
        }
        cp_index = cp_index + 1
    }
    if cursor + 8 > bytes.length() {
        return data_outcome_failed::<JvmClassSummary>([class_binary_diagnostic("truncated class header", cursor)])
    }
    let this_class: u16 = class_big_u16(bytes, cursor + 2)
    let super_class: u16 = class_big_u16(bytes, cursor + 4)
    cursor = cursor + 6
    let interfaces_count: u16 = class_big_u16(bytes, cursor)
    cursor = cursor + 2 + interfaces_count as usize * 2
    let fields_count: u16 = class_big_u16(bytes, cursor)
    cursor = cursor + 2
    let mut field_index: u16 = 0
    while field_index < fields_count {
        cursor = cursor + 8
        let attrs: u16 = class_big_u16(bytes, cursor)
        cursor = cursor + 2
        let mut a: u16 = 0
        while a < attrs {
            let attr_len: u32 = class_big_u32(bytes, cursor + 2)
            cursor = cursor + 6 + attr_len as usize
            a = a + 1
        }
        field_index = field_index + 1
    }
    let method_count: u16 = class_big_u16(bytes, cursor)
    cursor = cursor + 2
    let mut method_names: ArrayList<utf8> = ArrayList::new(method_count as usize)
    let mut method_index: u16 = 0
    while method_index < method_count {
        let name_index: u16 = class_big_u16(bytes, cursor + 2)
        let mut method_name: utf8 = ""
        if name_index > 0 && name_index as usize <= utf8_offsets.length() {
            let slot: usize = (name_index - 1) as usize
            method_name = class_decode_utf8(bytes, utf8_offsets⁅slot⁆, utf8_lengths⁅slot⁆)
        }
        method_names.push(method_name)
        cursor = cursor + 8
        let attrs: u16 = class_big_u16(bytes, cursor)
        cursor = cursor + 2
        let mut a: u16 = 0
        while a < attrs {
            let attr_len: u32 = class_big_u32(bytes, cursor + 2)
            cursor = cursor + 6 + attr_len as usize
            a = a + 1
        }
        method_index = method_index + 1
    }
    let mut this_name: utf8 = ""
    let mut super_name: utf8 = ""
    if this_class > 0 && this_class as usize <= class_name_indices.length() {
        let name_index: u16 = class_name_indices⁅(this_class - 1) as usize⁆
        if name_index > 0 {
            let slot: usize = (name_index - 1) as usize
            this_name = class_decode_utf8(bytes, utf8_offsets⁅slot⁆, utf8_lengths⁅slot⁆)
        }
    }
    if super_class > 0 && super_class as usize <= class_name_indices.length() {
        let name_index: u16 = class_name_indices⁅(super_class - 1) as usize⁆
        if name_index > 0 {
            let slot: usize = (name_index - 1) as usize
            super_name = class_decode_utf8(bytes, utf8_offsets⁅slot⁆, utf8_lengths⁅slot⁆)
        }
    }
    return data_outcome_of::<JvmClassSummary>(JvmClassSummary {
        major_version: major,
        this_class_name: this_name,
        super_class_name: super_name,
        method_names: method_names.to_array()
    })
}