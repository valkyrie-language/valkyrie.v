# leetcode_miniprogram_wasm

微信小程序 Wasm 题解样板：编译目标为 `wasm32-wechat-unknown-wasm`（`vendor = wechat`），publish `mini-program`。

与 `leetcode_browser_wasm` 相同，应用依赖 `std` 契约。`std.adaptor.wasm` 的 `fetch.wechat.v` 使用 `[when(vendor = "wechat")]` 声明目标条件。
