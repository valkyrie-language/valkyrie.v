# `std.adaptor.wasi`

Valkyrie `WASI` 平台 `SDK`，统一承接 `WASI Component Model` 下的宿主绑定能力。

## 目标

- 统一采用单一 `wasi` 目标口径（含 `wasip3` 包列车）
- 不再考虑已淘汰的 `WASI Preview 1`
- 所有新实现都以 `WASI Component Model` 为准

## 当前范围

- `std.io.monotonic` / `std.io.monotonic_ns` 使用 `wasi:clocks/monotonic-clock#now`。
- `wasi:cli/environment#get-arguments` 提供命令行参数绑定。
- 控制台写入需要流和异步结果支持；文件系统、网络和墙钟尚无提供者。

## 编译命令

```bash
vcc build --target wasi
vcc build --target wasip3
```

## 说明

- `host_provider` 从源码属性收集
- 字符串稳定 contract 继续优先使用 `utf8`
