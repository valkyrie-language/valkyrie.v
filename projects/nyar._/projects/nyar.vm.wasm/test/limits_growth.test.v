namespace nyar.vm.wasm;

using nyar.vm.wasm;
using std.types.{Option, Some, None};

# Some(0) 与 None 是两种不同声明：前者有零上限，后者无上限。
[test]
micro some_zero_is_distinct_from_none() {
    let bounded: WasmLimits = WasmLimits { minimum: 0, maximum: Some(0 as u64) }
    let open: WasmLimits = WasmLimits { minimum: 0, maximum: None }
    if !wasm_limits_valid(bounded) { panic("Some(0) should be a valid limits") }
    if !wasm_limits_valid(open) { panic("None should be a valid limits") }
    if bounded.maximum.is_some() == open.maximum.is_some() { panic("Some(0) treated equal to None") }
}

# 有上限时 min 不能大于 max。
[test]
micro limits_reject_min_greater_than_max() {
    let invalid: WasmLimits = WasmLimits { minimum: 5, maximum: Some(3 as u64) }
    if wasm_limits_valid(invalid) { panic("min greater than max accepted") }
}

# 增长：未超上限允许，超过上限拒绝；增量为零视为无需增长。
[test]
micro growth_respects_maximum() {
    let limits: WasmLimits = WasmLimits { minimum: 1, maximum: Some(10 as u64) }
    if !wasm_grows(1, 5, limits) { panic("growth within maximum rejected") }
    if wasm_grows(1, 10, limits) { panic("growth reaching past maximum accepted") }
    if !wasm_grows(1, 0, limits) { panic("zero extra rejected") }
}

# 无上限 limits 允许接近 u64 上限，但加法回绕后仍必须拒绝。
[test]
micro growth_rejects_u64_wrap() {
    let open_limits: WasmLimits = WasmLimits { minimum: 1, maximum: None }
    if !wasm_grows(1, 18446744073709551614 as u64, open_limits) { panic("near-max unlimited growth rejected") }
    if wasm_grows(1, 18446744073709551615 as u64, open_limits) { panic("wrapped unlimited growth accepted") }
    let bounded: WasmLimits = WasmLimits { minimum: 1, maximum: Some(10 as u64) }
    if wasm_grows(1, 18446744073709551615 as u64, bounded) { panic("wrapped bounded growth accepted") }
}

# 范围判定先比较再减法：偏移等于尺寸、长度为零是合法尾边界；超长与回绕必须拒绝。
[test]
micro memory_range_boundaries() {
    if !wasm_memory_range(32, 32, 0) { panic("end offset with zero length rejected") }
    if wasm_memory_range(32, 32, 1) { panic("one past end accepted") }
    if wasm_memory_range(32, 31, 18446744073709551615 as u64) { panic("wrapped range accepted") }
    if !wasm_memory_range(32, 0, 32) { panic("full range rejected") }
}
