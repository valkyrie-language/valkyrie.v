namespace nyar.vm.clr;

using nyar.vm.clr;
using std.types.{Option, Some, None};

# 表种类：token 只编码表种类 + 行号；跨上下文身份在解析阶段结合上下文与模块装配，
# 成员描述本身不携带上下文归属，也不按名字绑定。
enums ClrTableKind {
    Assembly
    Module
    TypeDef
    Field
    MethodDef
}

# token = 表种类 + 行号。行号 1 起；0 与越界行号在任何表种类上都拒绝。
structure ClrToken {
    table: ClrTableKind
    row: u32
}

micro clr_token_valid(token: ClrToken) -> bool {
    return token.row >= 1
}

# 签名身份由格式层给出。本包只消费签名描述与身份，不解析元数据字节，也不按名字反查。
structure ClrSignatureId { value: u64 }

structure ClrTypeDefRow {
    token: ClrToken
    arity: u32
    signature: ClrSignatureId
}

structure ClrFieldRow {
    token: ClrToken
    signature: ClrSignatureId
}

structure ClrMethodDefRow {
    token: ClrToken
    arity: u32
    signature: ClrSignatureId
    declaring_type: ClrToken
}

# 程序集/模块描述：只携带格式层给出的身份、签名与成员计数；模块不拥有跨上下文身份。
structure ClrAssemblyDescription {
    identity: ClrSignatureId
}

structure ClrModuleDescription {
    token: ClrToken
    assembly: ClrSignatureId
    type_count: u32
    method_count: u32
    field_count: u32
}

# 成员表：按表种类 + 行号定位，不按名字。行号越界或表种类不符返回 None，不发布半条目。
class ClrMemberTable {
    types: [ClrTypeDefRow]
    methods: [ClrMethodDefRow]
    fields: [ClrFieldRow]
}

imply ClrMemberTable {
    micro method(self, token: ClrToken) -> Option<ClrMethodDefRow> {
        match token.table {
            case MethodDef: ()
            else: return None
        }
        let rows: [ClrMethodDefRow] = self.methods
        if token.row < 1 || token.row > rows.length() as u32 { return None }
        let index: usize = (token.row - 1) as usize
        return Some(rows⁅index⁆)
    }

    micro type(self, token: ClrToken) -> Option<ClrTypeDefRow> {
        match token.table {
            case TypeDef: ()
            else: return None
        }
        let rows: [ClrTypeDefRow] = self.types
        if token.row < 1 || token.row > rows.length() as u32 { return None }
        let index: usize = (token.row - 1) as usize
        return Some(rows⁅index⁆)
    }

    micro field(self, token: ClrToken) -> Option<ClrFieldRow> {
        match token.table {
            case Field: ()
            else: return None
        }
        let rows: [ClrFieldRow] = self.fields
        if token.row < 1 || token.row > rows.length() as u32 { return None }
        let index: usize = (token.row - 1) as usize
        return Some(rows⁅index⁆)
    }

    micro type_count(self) -> u32 {
        return self.types.length() as u32
    }

    micro method_count(self) -> u32 {
        return self.methods.length() as u32
    }

    micro field_count(self) -> u32 {
        return self.fields.length() as u32
    }
}
