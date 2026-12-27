namespace nyar.emitter.native.link;

using nyar.emitter.native.link;
using nyar.emitter.native.x64.program.{X64ImportId, X64ImportRequest, x64_import_request};

using std.collection.{ArrayList};
using std.types.{Result};

# 导入身份绑定表：把外部库名与符号名登记为结构化 `X64ImportId`。
# 同一 `(library, symbol)` 复用首个身份；身份只由本表产生，
# 发射端以身份查询编码槽位，容器装配按 `requests()` 的槽序写出导入目录。

class EmitterImportBinder {
    requests: ArrayList<X64ImportRequest>
}

micro emitter_import_binder() -> EmitterImportBinder {
    return EmitterImportBinder {
        requests: ArrayList::new(0)
    }
}

imply EmitterImportBinder {
    # 登记外部导入并返回结构化身份；同一 `(library, symbol)` 复用已有身份。
    micro ensure(mut self, library: utf8, symbol: utf8) -> Result<X64ImportId, utf8> {
        if library.length() == 0 || symbol.length() == 0 {
            return Fail("Native 外部导入缺少库名或符号名")
        }
        let mut index: usize = 0
        while index < self.requests.length() {
            let existing: X64ImportRequest = self.requests⁅index⁆
            if existing.library == library && existing.symbol == symbol {
                return Fine(existing.id)
            }
            index = index + 1
        }
        let id: X64ImportId = X64ImportId { value: self.requests.length() as u32 }
        self.requests.push(x64_import_request(id.value, library, symbol))
        return Fine(id)
    }

    # 按导入身份取回登记请求；身份不在本表时显式失败。
    micro lookup(self, import_id: X64ImportId) -> Result<X64ImportRequest, utf8> {
        let mut index: usize = 0
        while index < self.requests.length() {
            let existing: X64ImportRequest = self.requests⁅index⁆
            if existing.id.value == import_id.value {
                return Fine(existing)
            }
            index = index + 1
        }
        return Fail("Native 导入身份不在绑定表中：{import_id.value}")
    }

    # 导入身份在请求表中的槽序；槽位只服务 x64 固定宽度调用指令的编码回填，不作语义身份。
    micro slot_of(self, import_id: X64ImportId) -> Result<usize, utf8> {
        let mut index: usize = 0
        while index < self.requests.length() {
            if self.requests⁅index⁆.id.value == import_id.value {
                return Fine(index)
            }
            index = index + 1
        }
        return Fail("Native 导入身份不在绑定表中：{import_id.value}")
    }

    micro count(self) -> usize {
        return self.requests.length()
    }

    # 按身份产生顺序输出导入请求，供容器装配消费。
    micro requests(self) -> [X64ImportRequest] {
        return self.requests.to_array()
    }
}