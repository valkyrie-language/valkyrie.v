namespace std.data;

using std.primitive.{usize};

using std.types.{Result};

# ── 对象投影（Project）──────────────────────────────────────────────
#
# 单次完成是简便形态：显式绑定选择（用途、方向、源/目标合同、映射与配置）由
# identity.v 的 DataMappingBinding 给出；流式、批量、借用与可暂停推进见
# execution.v，按需实现，不污染普通单值投影。投影方向独立于恢复，不引入具体
# 格式、统一值树、全局注册表或按类型名/字段形状猜测；无编号局部映射合法。

structure DataProjectionRequest {
    binding: DataMappingBinding
}

micro new_data_projection_request(binding: DataMappingBinding) -> DataProjectionRequest {
    return DataProjectionRequest {
        binding: binding
    }
}

# 单次投影：只交付请求绑定的字段集合（只能缩小已允许集合）；失败沿用结构化
# 映射错误（direction 标识 Projection），不靠 message 反解。
trait DataProjector<Projected> {
    micro project(self, request: DataProjectionRequest) -> Result<Projected, DataRestoreError>
}