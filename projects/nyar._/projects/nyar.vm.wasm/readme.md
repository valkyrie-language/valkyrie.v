# nyar.vm.wasm

`nyar.vm.wasm` owns Wasm module validation, import matching, instantiation, `start`, traps, and memory boundaries. It does not own language semantics or route artifacts through `.odin`.

完整职责、成功链与失败边界见 [documentation/readme.md](documentation/readme.md)。