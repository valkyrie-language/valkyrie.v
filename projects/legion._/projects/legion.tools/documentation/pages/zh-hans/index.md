# legion.tools 文档

`legion.tools` 是 Valkyrie 源码版 Legion CLI。当前入口用已安装的 Rust 种子编译完整工作区：

```bash
node scripts/bootstrap-node.mjs --legion /absolute/path/to/installed/@nyar/valkyrie/bin/legion.mjs
```

探针解析 workspace 的依赖与目标配置，要求编译器相关包均实际进入构建，再让种子尝试发射 G1。每次运行保留独立目录、种子身份、结构化构建计划和失败诊断。目标为 `wasm-node`（`wasm32-node-unknown-wasm`）；`node` 是原生 Node-API 扩展的宿主占位符。

G1 构建、G1 执行及独立生成 G2 分别验收。见[编译器自举证明合同](./bootstrap-contract.md)。
