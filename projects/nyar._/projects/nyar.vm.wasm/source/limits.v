namespace nyar.vm.wasm;

using nyar.vm.wasm;
using std.types.{Option, Some, None};

# 已由模块验证器校验过的页数限制。无上限和最大值为零是两种不同的声明。
# 缺导入或 limits 不匹配必须在运行 start 前失败；start 失败不发布半初始化实例，trap 不是正常返回。
structure WasmLimits {
    minimum: u64
    maximum: Option<u64>
}

# 导入匹配只检查 limits；地址宽度、shared、页大小和特性由实例化器另行核对。
# 提供方保证的最小值不能更小，允许的最大值不能更大。
micro wasm_limits_match(required: WasmLimits, provided: WasmLimits) -> bool {
    if provided.minimum < required.minimum { return false }
    match required.maximum {
        case None: true
        case Some(limit):
            match provided.maximum {
                case None: false
                case Some(bound): bound <= limit
            }
    }
}

# 线性内存不是受管引用图。先做减法检查，避免地址加长度回绕；增长后必须重新取得视图。
micro wasm_memory_range(size: u64, offset: u64, count: u64) -> bool {
    if offset > size { return false }
    return count <= size - offset
}

# Wasm 一页固定 64 KiB。页大小是平台布局事实，由本包按 Wasm 规范给出，不参与身份判定。
micro wasm_page_size() -> u64 {
    return 65536
}

# u64 上限字面量。增长检查先比较再减法，避免地址或页数加法回绕后通过范围判定。
micro wasm_u64_max() -> u64 {
    return 18446744073709551615 as u64
}

# limits 自身合法性：有上限时最小值不能超过最大值；None 表示无上限，与 Some(0) 是两种声明。
micro wasm_limits_valid(limits: WasmLimits) -> bool {
    match limits.maximum {
        case None: true
        case Some(bound): limits.minimum <= bound
    }
}

# 增长检查：增量为零视为无需增长；先判 u64 回绕，再核对是否超过声明上限。
# 调用方保证 current 本身已在 limits 范围内；本函数不读取宿主特性，只做页数/字节数边界判定。
micro wasm_grows(current: u64, extra: u64, limits: WasmLimits) -> bool {
    if extra == 0 { return true }
    if current > wasm_u64_max() - extra { return false }
    let next: u64 = current + extra
    match limits.maximum {
        case None: true
        case Some(bound): next <= bound
    }
}
