namespace nyar.emitter.native.link;

using nyar.emitter.native.link;
using std.data.binary.pe.{PeResourceEntry};

# 目标制品资源节装配：locale 资源包按固定资源 id 1 进入 PE `.rsrc`。
# 资源字节由调用方生成，链接层不解释资源内容。

micro emitter_locale_resource_entries(locale_bundle: [u8]) -> [PeResourceEntry] {
    if locale_bundle.length() > 0 {
        return [PeResourceEntry { id: 1 as u32, data: locale_bundle }]
    }
    return []
}