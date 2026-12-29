namespace legion.resources;

# legion.resources — Legion 交付资源包（locale bundle）的记录、排序、校验与读写。
#
# 归属：本包是产品资源记录的 owner；通用字节/位视图、受界帧、字段组合子、计量、
# 布局、回填与诊断全部来自 std.data.binary，本包只描述该资源包自身的字段顺序、
# 排序键、校验覆盖范围与编码。本包不认识语言类型、工程会话或符号决议。
#
# 线格式（小端）：
#   8 字节 bundle 标识
#   u32 格式版本
#   u32 条目数
#   u32 校验和（FNV-1a 截断，覆盖除校验和槽自身外的全部字节）
#   条目：u32 长度 + UTF-8 语言；u32 长度 + UTF-8 产出包；u32 长度 + UTF-8 键；
#         u32 长度 + UTF-8 模板
# 条目按语言、产出包、键的字节序确定性排序；解码端拒绝截断、越界、版本不符、
# 校验和不符与未解析尾部。

# 资源包条目：归属产出包、语言、键与本地化模板。
structure LocaleBundleEntry {
    package_name: utf8
    language: utf8
    key: utf8
    template: utf8
}
