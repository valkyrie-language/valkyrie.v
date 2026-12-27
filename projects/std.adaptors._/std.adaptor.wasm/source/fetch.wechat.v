[when(vendor = "wechat")]
namespace std.adaptor.wasm.fetch;

[js_builtin("wx.request")]
micro wx_request(url: utf16, options: i32): i32
