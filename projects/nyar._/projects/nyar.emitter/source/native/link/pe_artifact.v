namespace nyar.emitter.native.link;

using nyar.emitter.native.link;
using std.data.binary.pe;

# 目标制品格式校验：调用宿主只询问结果是否可交付，不自行检查容器魔数。

micro native_pe_artifact_valid(bytes: [u8]) -> bool {
    return pe_image_signature_valid(bytes)
}