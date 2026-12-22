namespace nyar.emitter.native.link;

using nyar.emitter.native.link;

using std.collection::{ArrayList};
using std.data.binary.pe::{PeNativeImportRequest};

# 导入符号绑定表：把外部 `(dll, function)` 事实登记为链接期导入槽。
# 同一 `(dll, function)` 复用首个槽；符号别名到槽号的映射由本表持有，
# 发射末端按槽号生成调用引用，容器装配按 `requests()` 写出导入目录。

class EmitterImportBinder {
    symbols: ArrayList<utf8>
    slots: ArrayList<usize>
    dlls: ArrayList<utf8>
    functions: ArrayList<utf8>
}

micro emitter_import_binder() -> EmitterImportBinder {
    return EmitterImportBinder {
        symbols: ArrayList::new(0),
        slots: ArrayList::new(0),
        dlls: ArrayList::new(0),
        functions: ArrayList::new(0)
    }
}

imply EmitterImportBinder {
    # 登记符号的外部导入并返回槽号；同一符号或同一 `(dll, function)` 复用已有槽。
    micro ensure(mut self, symbol: utf8, dll: utf8, function: utf8) -> usize {
        let known: i32 = self.slot(symbol)
        if known >= 0 {
            return known as usize
        }
        let mut slot: usize = 0
        while slot < self.dlls.length() {
            if self.dlls⁅slot⁆ == dll && self.functions⁅slot⁆ == function {
                break
            }
            slot = slot + 1
        }
        if slot == self.dlls.length() {
            self.dlls.push(dll)
            self.functions.push(function)
        }
        self.symbols.push(symbol)
        self.slots.push(slot)
        return slot
    }

    # 符号已绑定的导入槽号；未登记返回 -1。
    micro slot(self, symbol: utf8) -> i32 {
        let mut index: usize = 0
        while index < self.symbols.length() {
            if self.symbols⁅index⁆ == symbol {
                return self.slots⁅index⁆ as i32
            }
            index = index + 1
        }
        return -1
    }

    micro count(self) -> usize {
        return self.dlls.length()
    }

    # 按槽序输出导入请求，供容器装配消费。
    micro requests(self) -> [PeNativeImportRequest] {
        let mut out: ArrayList<PeNativeImportRequest> = ArrayList::new(self.dlls.length())
        let mut index: usize = 0
        while index < self.dlls.length() {
            out.push(PeNativeImportRequest { dll: self.dlls⁅index⁆, function: self.functions⁅index⁆ })
            index = index + 1
        }
        return out.to_array()
    }
}
