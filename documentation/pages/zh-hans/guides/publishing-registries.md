# npm 与 JSR 发布策略

Legion 的当前 npm 包为 `@nyar/valkyrie`，提供 `legion` 命令并按宿主加载同版本的原生平台包。平台包是 Rust 种子的配送方式。种子编译 Valkyrie 源码时，`wasm-node` 生成 Wasm 和 Node 胶水，`node` 则解析为具体宿主平台上的 Node-API 目标。

```bash
legion build . --target wasm-node --output dist/wasm-node
```

Rust 种子的 0.0.x 发布从四平台已安装验收的 tarball 提升。正式 npm 发布须通过 GitHub Actions Trusted Publishing；`0.1.0` 以[自举证明](../../../../projects/legion._/projects/legion.tools/documentation/pages/zh-hans/bootstrap-contract.md)为前置。JSR、NuGet 等平台的配送单独验收。

`legion.tools` 的源码自举探针必须从当前工作区加载核心依赖。安装到工作区外的种子只负责 G0 → G1；证明 G1 → G2 时必须在不可访问种子的环境运行 Valkyrie 自己产出的编译器。
