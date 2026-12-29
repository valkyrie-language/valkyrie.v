namespace std.data.text;

using std.data.text;

using std.types::{Option, None};
using std.text.{utf8};

# Builder 阶段缓存。结构键由格式 owner 在本作用域内分配，必须绑定被读 CST 的
# 结构身份、被读叶内容与提取选项；不能依赖旧绝对位置。哈希只筛候选，命中判定
# 必须复核实际依赖；相对位置按当前快照重新定位，不可重定位的绝对结果只在原版使用。
trait BuilderCache<StructuralKey, Result> {
    micro lookup_builder_result(self, key: StructuralKey) -> Option<Result>
    micro store_builder_result(mut self, key: StructuralKey, result: Result) -> unit

    # 最近一次 lookup 是否命中；未命中必须给出可观测原因（选项变化、结构不可
    # 重定位、快照修订不符、缓存未启用等），不静默退化。
    micro last_lookup_hit(self) -> bool
    micro last_miss_reason(self) -> utf8
}

# 显式关闭 Builder 缓存：所有查询未命中、不写入条目，便于表达"仅提取、无缓存"
# 及其它阶段组合。
structure DisabledBuilderCache<StructuralKey, Result> {
}

imply DisabledBuilderCache<StructuralKey, Result>: BuilderCache<StructuralKey, Result> {
    micro lookup_builder_result(self, key: StructuralKey) -> Option<Result> {
        return None
    }

    micro store_builder_result(mut self, key: StructuralKey, result: Result) -> unit {
        return
    }

    micro last_lookup_hit(self) -> bool {
        return false
    }

    micro last_miss_reason(self) -> utf8 {
        return "builder cache disabled"
    }
}
