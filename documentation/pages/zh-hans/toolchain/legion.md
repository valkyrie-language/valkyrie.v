# Legion 包管理器

Legion 是 Nyar 组织面向 **Valkyrie** 的工作区入口与包管理器，提供依赖管理、版本控制、多目标编译、包发布、安全审计和脚本执行能力。

同形态的生态工具链（统一入口形态，避免过拟合 Legion）。分工见 [架构边界](architecture-boundaries.md)：

- [Noodle](noodle.md) — Node.js：自带 `fmt` / `lint` / `check` + 包管理
- [Panda](panda.md) — Python：自带 `fmt` / `lint` / `check` + 包管理

> 军团，为秩序而战。

## 自研边界（与 Noodle / Panda 并列）

Legion 是 **Valkyrie** 工作区入口；包管理核心走中性 `nyar-package-manager`（经 `LEGION_PROJECT_LAYOUT` 注入 `legion.von` 等产品文件名），**不**把 Legion 文件名写死进 PM。

- 保持统一入口形态，避免把 Legion 特化逻辑塞回 PM。
- 用户脚本经 ScriptRunner 执行；工具链本身不套壳 npm / uv / biome / ruff 等外部 CLI。
- 并列产品：[Noodle](noodle.md)（Node）、[Panda](panda.md)（Python）。

## 核心概念

Valkyrie 将多个语言 package/module 的声明、实现与分析结果发布到 `.nyar` 程序集，Legion 管理这些程序集的依赖关系、获取、校验与锁定。语言 package 与 npm 等运输包是不同概念。

| 概念 | 说明 |
|:---|:---|
| **语言 package/module** | 组织语言声明、实现和可见性；多个 package/module 可以发布到同一个程序集 |
| **`.nyar` 程序集** | 语义编译成果和分析结果的版本化分发单元，供名称解析、实例化、分析复用及目标编译消费 |
| **分析结果** | 所有类别均允许随程序集发布共享；按 owner、输入依赖、合同和适用条件验证后复用 |
| **运输包** | npm 等渠道的交付容器，可以承载程序集及资源，不改变语言 package/module 身份 |
| **目标执行制品** | `.dll`、`.wasm`、`.jar`、`.odin` 或 native 制品，来自所选目标的计划/目标表示 与编码链路 |
| **入口与导出** | 由已解析声明和语言合同确定，再由目标装配决定物理产物，不以每个 micro 固定对应一个二进制 |
| **注册表** | 程序集及运输元数据的来源；各渠道能力分别验收，渠道不决定编译目标 |
| **本地依赖视图** | Legion 提供的已解析、已校验依赖输入；本地目录是物化方式，不是编译器自行发现依赖的语义规则 |

共享分析成果不要求所有语言共享 MIR；结果必须携带可验证身份、输入依赖和适用条件，未知必需合同或缺失语义明确拒绝。正式程序集应支持消费者脱离发行方源码树；源码直编无需强制先生成 `.nyar`。这些是分发合同，不将现有目录或命令的存在视为全部实现。

## 三种工作模式

| 模式 | 说明 | 配置文件 |
|:---|:---|:---|
| **Workspace** | 多包工作区，统一管理相互依赖的多个子包 | `asgard.workspace.v` |
| **Package** | 单包开发，独立库或应用 | `legion.von` |
| **Script** | 一次性脚本执行，无需配置文件 | 无 |

```mermaid
flowchart LR
    Workspace[Workspace]
    Package[Package]
    Script[Script]

    WorkspaceConfig[asgard.workspace.v]
    PackageConfig[legion.von]
    NoConfig[无配置文件]

    Workspace --> WorkspaceConfig
    Package --> PackageConfig
    Script --> NoConfig

    classDef phase fill:#f6f9fc,stroke:#8a9aad,stroke-width:1.2px,color:#1f2937;
    classDef boundary fill:#fff8e8,stroke:#d6a93d,stroke-width:1.2px,color:#5c4400;
    classDef delivery fill:#f3fbf6,stroke:#7fb77e,stroke-width:1.2px,color:#1f5130;

    class Workspace,Package,Script boundary;
    class WorkspaceConfig,PackageConfig,NoConfig phase;
```

## 快速开始

```bash
legion init my_project
cd my_project
legion add some-package
legion build
legion run hello
```

## 配置文件格式

Legion 使用 `.von` 格式（Valkyrie Object Notation），一种 JSON 兼容的结构化文本格式：

```
name = "my-package"
version = "0.0.0"

[dependencies]
some-package = "^1.0"

[scripts]
build = "vcc compile source/main.v"
test = "vcc test source/"
```

## 清单文件（legion.von）

### 完整字段

```
name = "my-package"
version = "2025.1.0.0"
description = "我的包"
license = "MIT"
author = "作者名"
homepage = "https://example.com"
repository = "https://github.com/user/repo"

# 编译单元由 `source/`（或项目根 `.v`）与源码特性 `[main]` / `[export]` 决定，manifest 不声明入口路径。

# 构建目标列表，每个元素指定一个 canonical triple
[build]
{target: "wasm32-unknown-browser-wasm"}
{target: "wasm32-unknown-wasi-wasip3"}

[dependencies]
some-package = "^1.0"

[devDependencies]
test-framework = "latest"

[scripts]
build = "vcc compile source/main.v"
test = "vcc test source/"

# 生命周期钩子
[hooks]
[hooks.preBuild]
command = "echo 开始构建"
failOnError = false

[hooks.postBuild]
command = "legion verify"
shell = "pwsh"

# 发布配置
[publishConfig]
registry = "valhalla"
access = "public"
tag = "latest"
```

### 构建目标（build 字段）

`legion.von` 的 `build` 字段定义了**多目标编译**的 canonical triple 列表。运行 `legion build` 时，Legion 自动读取此列表，为每个目标独立编译。

目标使用**目标三元组**（Target Triple）格式：`arch-vendor-os[-abi]`，完整定义见[目标三元组规范](../developer/target-triples.md)。

同时也支持短别名，VCC 会自动展开为对应的三元组：

| 短别名 | 展开为 | 说明 |
|:---|:---|:---|
| `ovm` | `ovm-unknown-unknown` | OVM 字节码（默认） |
| `gnosis` | `gnosis-unknown-native` | GnosisVM 字节码 |
| `wasm` | `wasm32-unknown-unknown-wasm` | 中性 WASM（不选任何宿主 provider） |
| `browser` | `wasm32-unknown-browser-wasm` | WebAssembly（浏览器宿主） |
| `wechat` | `wasm32-wechat-unknown-wasm` | WebAssembly（微信宿主） |
| `node` | 原生 Node-API 动态库 | 由目标平台与 Node-API ABI 确定 |
| `deno` | `wasm32-deno-unknown-wasm` | WebAssembly（Deno） |
| `bun` | `wasm32-bun-unknown-wasm` | WebAssembly（Bun） |
| `wasi` | `wasm32-unknown-wasi-wasip3` | WASI Preview 3 组件（`.wasi`，无 JS 胶水） |
| `clr` | `clr-microsoft-unknown-managed` | CLR 托管程序集 |
| `jvm` | `jvm-openjdk-unknown-managed` | JVM 类文件 |
| `native` | 宿主平台对应的 canonical triple | 原生二进制 |

未指定 `build` 字段时默认编译目标为 `ovm`。

示例——使用完整三元组：

```von
[build]
{target: "wasm32-unknown-browser-wasm"}
{target: "x86_64-pc-windows-msvc", host_abi: "node-api"}
{target: "wasm32-unknown-wasi-wasip3"}
{target: "clr-unity-windows-il2cpp"}
```

示例——使用短别名：

```von
[build]
{target: "ovm"}
{target: "wasm"}
```

### 入口函数（micro + [main]）

源代码中标记 `[main]` 的 `micro` 函数被视为入口函数，每个函数编译为独立二进制：

```v
⍝ ./hello_world.exe
[main]
micro hello_world() {
    print("Hello, World!")
}

⍝ ./hello_world_utf8.exe
[main]
micro hello_world_utf8() {
    print("你好，世界！")
}
```

`#?` 注释指令指定输出文件名。无 `#?` 指令时以函数名作为输出文件名。

### 四种依赖类型

| 类型 | 字段 | 说明 |
|:---|:---|:---|
| 运行时依赖 | `dependencies` | 生产环境必需的依赖 |
| 开发依赖 | `devDependencies` | 仅开发时需要 |
| 对等依赖 | `peerDependencies` | 宿主项目提供的依赖 |
| 可选依赖 | `optionalDependencies` | 可选功能依赖 |

### 诊断输出配置

`legion check` 与 `legion lint` 共用同一套诊断渲染配置。项目模式从 `legion.von.diagnostics` 读取，workspace 模式从 `legions.von.workspace.diagnostics` 读取。

```von
diagnostics: {
    format: "pretty",
    level: "warning",
    color: "auto",
    symbol: "unicode",
    show_code: true,
    show_help: true,
    show_note: true,
    show_target: true
}
```

| 字段 | 可选值 | 说明 |
|:---|:---|:---|
| `format` | `pretty` / `short` / `detail` / `json` | 输出格式。`short`、`detail`、`json` 都保持单行，只有 `pretty` 输出完整多行片段 |
| `level` | `error` / `warning` / `info` / `hint` | 最小诊断级别 |
| `color` | `auto` / `always` / `never` | 控制终端颜色，`auto` 会在重定向或设置 `NO_COLOR` 时自动关闭 |
| `symbol` | `unicode` / `ascii` | 控制诊断符号字符集，仅支持通过清单配置 |
| `show_code` | `true` / `false` | 是否显示诊断代码，仅支持通过清单配置 |
| `show_help` | `true` / `false` | 是否显示帮助信息，仅支持通过清单配置 |
| `show_note` | `true` / `false` | 是否显示备注信息，仅支持通过清单配置 |
| `show_target` | `true` / `false` | 是否显示目标三元组，仅支持通过清单配置 |

只有 `format`、`level`、`color` 可以通过命令行参数覆盖，其他诊断项都只能在 `diagnostics` 配置中设置。

命令行可以覆盖这些配置，例如：

```bash
legion check --format short --level error --color never
legion lint --format pretty --color always
```

## 命令参考

> **状态说明**：当前实现为渐进式。新版 CLI（`tools/legion/`）已实现 `build`、`clean`。旧版 CLI（`projects/Legion/Program.cs`）额外支持 `run`、`smoke`、`install`、`add`、`search`。以下各子章节中的命令为完整规划，标记 ✅ 的为已实现。

| 命令 | 状态 | 入口 |
|:---|:---|:---|
| `build` | ✅ 已实现 | 新版 + 旧版 |
| `clean` | ✅ 已实现 | 新版 |
| `run` | ✅ 已实现 | 新版 + 旧版 |
| `test` | ✅ 已实现 | 新版 |
| `benchmark` | ✅ 已实现 | 新版 |
| `coverage` / `cov` | ✅ 已实现 | 新版 |
| `check` | ✅ 已实现 | 新版 |
| `lint` | ✅ 已实现 | 新版 |
| `fmt` | ✅ 已实现 | 新版 |
| `smoke` | ✅ 已实现 | 旧版 |
| `install` | ✅ 已实现 | 旧版 |
| `add` | ✅ 已实现 | 旧版 |
| `search` | ✅ 已实现 | 旧版 |
| 其余命令 | 📋 规划中 | — |

### 构建

| 命令 | 说明 |
|:---|:---|
| `legion build` | 从 `legion.von` 读取 `build` 字段，执行多目标编译 |
| `legion build <path>` | 编译指定项目 |
| `legion build <path> --target wasm` | 编译指定目标 |
| `legion build --incremental` | 增量编译（仅编译变更文件） |
| `legion build --verbose` | 详细输出 |

`legion build`（无参数）的行为：
1. 查找当前目录的 `legion.von`
2. 读取 `build` 字段中的目标列表
3. 为每个目标调用编译器，输出到 `dist/<target>/` 目录
4. 产物包含所有 `[main] micro` 函数的编译结果

### 运行

| 命令 | 说明 |
|:---|:---|
| `legion run <script>` | 执行清单中定义的脚本 |
| `legion run <micro>` | 编译并运行 `[main] micro` 入口函数 |
| `legion run --list` | 列出所有可用脚本和入口函数 |
| `legion run --hook <name>` | 执行生命周期钩子 |
| `legion run --env KEY1=VALUE1,KEY2=VALUE2` | 带环境变量执行 |

**执行优先级**：脚本 > micro 入口函数。当名称同时匹配脚本和 micro 函数时，优先执行脚本。

### 脚本快捷方式

```bash
# 定义在 script/ 目录或 legion.von scripts 字段的脚本可直接调用
legion hello          # 执行 script/hello.v 或 scripts.hello
legion build          # 与内置命令同名时，脚本优先
legion test           # 执行 scripts.test
```

**`legion <script>` 优先级高于内置命令**。如果定义了名为 `build` 的脚本，`legion build` 将执行脚本而非内置构建命令。此时需使用 `legion build .` 显式调用内置构建。

### 脚本自动发现

`script/` 目录下的 `.v` 文件自动注册为脚本，文件名（不含扩展名）即为脚本名：

```mermaid
flowchart TD
    Package[my-package/]
    Manifest[legion.von]
    ScriptDir[script/]
    Hello[hello.v -> legion hello]
    Deploy[deploy.v -> legion deploy]
    CiDir[ci/]
    Lint[lint.v -> 不会自动发现]
    Source[source/main.v]

    Package --> Manifest
    Package --> ScriptDir
    ScriptDir --> Hello
    ScriptDir --> Deploy
    ScriptDir --> CiDir
    CiDir --> Lint
    Package --> Source

    classDef phase fill:#f6f9fc,stroke:#8a9aad,stroke-width:1.2px,color:#1f2937;
    classDef boundary fill:#fff8e8,stroke:#d6a93d,stroke-width:1.2px,color:#5c4400;
    classDef delivery fill:#f3fbf6,stroke:#7fb77e,stroke-width:1.2px,color:#1f5130;

    class Package,Manifest,Source phase;
    class ScriptDir,CiDir boundary;
    class Hello,Deploy,Lint delivery;
```

手动在 `legion.von` 的 `scripts` 字段定义的脚本优先级高于自动发现。

### 依赖管理

| 命令 | 说明 |
|:---|:---|
| `legion install` | 安装所有依赖 |
| `legion install <pkg>` | 安装指定包并添加到 `legion.von` |
| `legion install <pkg> --dev` | 安装为开发依赖 |
| `legion install --frozen-lockfile` | 严格按锁文件安装（CI 模式） |
| `legion remove <pkg>` | 移除依赖 |
| `legion update` | 更新依赖到最新兼容版本 |
| `legion update <pkg>` | 更新指定包 |
| `legion update --interactive` | 交互式选择更新 |
| `legion outdated` | 检查过期依赖 |
| `legion info <pkg>` | 查看包详细信息 |

### 工作区

| 命令 | 说明 |
|:---|:---|
| `legion workspace list` | 列出所有成员 |
| `legion workspace info` | 查看工作区详细信息 |
| `legion workspace add <path>` | 添加成员 |
| `legion workspace remove <path>` | 移除成员 |
| `legion workspace graph` | 显示依赖拓扑图 |

工作区内部依赖使用 `workspace:*` 协议，通过符号链接而非下载安装。

### 安全与完整性

| 命令 | 说明 |
|:---|:---|
| `legion verify` | 验证已安装包的完整性（SHA256 校验） |
| `legion verify --fix` | 验证并自动修复缺失/损坏的包 |
| `legion audit` | 审计所有依赖的安全性（漏洞 + 许可证） |
| `legion audit --fix` | 自动修复可修复的漏洞 |
| `legion audit --json` | JSON 格式输出审计报告 |

### 包发布

| 命令 | 说明 |
|:---|:---|
| `legion publish` | 发布包到默认注册表 |
| `legion publish --registry <name>` | 发布到指定注册表 |
| `legion publish --dry-run` | 模拟发布 |
| `legion publish --bump patch` | 发布时自动递增版本号（patch / minor / major） |

### 配置管理

| 命令 | 说明 |
|:---|:---|
| `legion config list` | 列出所有配置项 |
| `legion config get <key>` | 获取配置项 |
| `legion config set <key> <value>` | 设置配置项 |
| `legion config delete <key>` | 删除配置项 |

### Vendor 认证

| 命令 | 说明 |
|:---|:---|
| `legion vendor login <name>` | 登录到指定 Vendor |
| `legion vendor logout <name>` | 退出登录 |
| `legion vendor list` | 列出所有已配置 Vendor |
| `legion vendor whoami <name>` | 查看当前登录用户 |

### 注册表管理

| 命令 | 说明 |
|:---|:---|
| `legion registry list` | 列出注册表 |
| `legion registry add <type> <url>` | 添加注册表 |
| `legion registry remove <type>` | 移除注册表 |
| `legion registry info <type>` | 查看注册表详情 |

### 缓存管理

| 命令 | 说明 |
|:---|:---|
| `legion cache list` | 列出缓存包 |
| `legion cache clean` | 清理过期缓存 |
| `legion cache verify` | 验证缓存完整性 |
| `legion cache size` | 查看缓存占用空间 |
| `legion cache path` | 显示缓存路径 |

### 代码质量

| 命令 | 说明 |
|:---|:---|
| `legion fmt` | 格式化代码 |
| `legion fmt --check` | 仅检查格式 |
| `legion check` | 执行与 `build` 一致的完整检查链路 |
| `legion lint` | 代码 lint 检查 |
| `legion lint --check` | 只读 lint 模式，不修改任何文件，直接输出警告或错误 |

`legion check` 的语义：
1. 读取与 `legion build` 相同的项目配置、目标矩阵和源文件集合
2. 执行解析、元语言展开、类型检查、语义分析、HIR、MIR、目标表示 与目标校验
3. 单次执行尽量汇总并输出多个诊断，不以“修复文件”为目标
4. 不落盘构建产物，但要求同一输入在同一环境下满足“`check` 能通过则 `build` 必然能通过”

`legion check` 与 `legion lint --check` 的区别：
1. `legion check` 负责编译正确性，关注能否通过完整编译链路
2. `legion lint --check` 负责代码风格和静态规则检查
3. `lint --check` 中的 `--check` 只表示“不要修改任何文件”，不表示执行编译检查

### 测试

| 命令 | 说明 |
|:---|:---|
| `legion test` | 扫描 `test/` 目录，识别 `[test]` 函数并在默认测试目标上执行 |
| `legion test <project>` | 运行指定项目的测试 |
| `legion test --filter <name>` | 按名称过滤测试用例 |
| `legion test --target ovm,clr,jvm,node` | 在多 target 上执行测试 |
| `legion test --target all` | 在所有 target 上执行（nyar, clr, jvm, node） |
| `legion test --verbose` | 详细输出 |
| `legion bench` | 扫描 `test/` 目录，对 `[benchmark]` 函数执行基准测试 |
| `legion bench --runs <N>` | 指定运行次数（默认 3） |
| `legion bench --target clr` | 在指定 target 上执行基准 |
| `legion coverage` | 检查语法特性覆盖矩阵和覆盖率 |
| `legion cov` | `legion coverage` 的别名 |

`legion test` 的行为：
1. 查找项目的 `test/` 目录
2. 扫描所有 `.v` 文件，识别 `[test]` attribute 和 `test` modifier 标注的函数
3. 编译为指定 target（默认 nyar），通过对应 Runner 执行
4. 输出 `N passed, M failed, K skipped` 汇总

测试函数示例：

```v
# attribute 形式
[test]
micro add_two() -> unit {
    assert(1 + 1 == 2)
}

# modifier 形式
test micro sub_two() -> unit {
    assert(3 - 1 == 2)
}

# 基准测试
[benchmark]
micro fib_30() -> unit {
    let result = fib(30)
}
```

多 target 测试产出示例：

```mermaid
flowchart TD
    Cache[.cache/test/]
    Nyar[nyar/test.if_expression/test_if_expression.odin]
    Clr[clr/test.if_expression/test_if_expression.dll]
    JVM[jvm/test.if_expression/test_if_expression.class]

    Cache --> Nyar
    Cache --> Clr
    Cache --> JVM

    classDef phase fill:#f6f9fc,stroke:#8a9aad,stroke-width:1.2px,color:#1f2937;
    classDef boundary fill:#fff8e8,stroke:#d6a93d,stroke-width:1.2px,color:#5c4400;
    classDef delivery fill:#f3fbf6,stroke:#7fb77e,stroke-width:1.2px,color:#1f5130;

    class Cache boundary;
    class Nyar,Clr,JVM delivery;
```

### 外部 Runner 管理

`legion test` 和 `legion bench` 通过 Runner 抽象支持多种执行目标。每个后端家族有对应的 Runner：

| 后端家族 | Runner 类型 | 执行方式 | 外部依赖 |
|:---|:---|:---|:---|
| OVM | VM Runner | 加载 `.odin` 产物并执行 | 无 |
| CLR | CLR Runner | 调用宿主命令执行托管产物 | CLR 宿主环境 |
| JVM | JVM Runner | 调用宿主命令执行 JVM 产物 | JVM 宿主环境 |
| WASM (Node) | Node Runner | 调用 `node` 执行宿主入口 | Node.js |

Runner 命令路径的配置优先级（由高到低）：

1. 命令行 `--runner` 参数
2. `legion.von` 的 `[runner]` 段
3. `LEGION_RUNNER_<TARGET>` 环境变量
4. PATH 自动检测

**`[runner]` 段配置**：

在 `legions.von` 中声明各 target 的外部 runner：

```von
[runner]
{target: "clr", command: "dotnet", args: ["exec", "{artifact}"]}
{target: "jvm", command: "java", args: ["-cp", "{classpath}", "{entry}"]}
{target: "node", command: "C:\\Program Files\\nodejs\\node.exe", args: ["{artifact}"]}
```

每个条目包含：
- `target` — 目标标签（clr/jvm/node）
- `command` — 执行命令（可执行文件名或绝对路径）
- `args` — 参数模板数组，支持 `{artifact}`（产物路径）、`{classpath}`（JVM 类路径）、`{entry}`（入口名称）

## 生命周期钩子

`legions.von` 的 `hooks` 字段定义在特定事件前后执行的命令：

| 钩子 | 触发时机 |
|:---|:---|
| `pre_build` / `post_build` | `legion build` 前后 |
| `pre_publish` / `post_publish` | `legion publish` 前后 |
| `pre_install` / `post_install` | `legion install` 前后 |
| `pre_pack` / `post_pack` | `legion pack` 前后 |
| `pre_test` / `post_test` | 测试前后 |

钩子定义格式：

```von
[hooks.pre_publish] 
command = "legion test"
failOnError = true          # 失败时中断流程
shell = "pwsh"              # 使用的 Shell（默认系统 Shell）
condition = "!linux"        # 平台条件：仅非 Linux 执行
description = "发布前运行测试"
```

## 支持注册表

| 注册表 | 协议 |
|:---|:---|
| npm | `npm@registry.npmjs.org` |
| jsr | `jsr@jsr.io` |
| conda | `conda@repo.anaconda.com` |
| NuGet | `nuget@api.nuget.org` |
| Maven Central | `maven@search.maven.org` |
| Valhalla | `valhalla@valhalla.nyar.dev` |

## 锁文件（legion-lock.von）

锁文件记录精确的依赖关系和完整性哈希：

```von
[pkg.some-package@2.1.0]
name = "some-package"
version = "2.1.0"
registry = "npm"
resolved = "https://registry.npmjs.org/some-package/-/some-package-2.1.0.tgz"
integrity = "sha512-..."
dependencies = {dep-a = "^1.0"}

[pkg.workspace-pkg@0.0.0]
name = "workspace-pkg"
version = "0.0.0"
registry = "workspace"
resolved = "packages/my-lib"
isWorkspace = true
installPath = "workspace-pkg"
```

锁文件功能：
- `legion verify` — 验证所有包的 SHA256 完整性
- `legion install --frozen-lockfile` — CI 模式下锁文件不匹配时报错
- 版本漂移检测 — 检测 `legion.von` 约束与锁文件不一致

## 配置（~/.valkyrie/config.von）

全局配置项：

| 配置 | 说明 | 默认值 |
|:---|:---|:---|
| `registry` | 默认注册表 | `npm` |
| `proxy` | HTTP 代理 | 无 |
| `offline` | 离线模式 | `false` |
| `timeout` | 请求超时（秒） | `30` |
| `maxRetries` | 最大重试次数 | `3` |
| `strictSsl` | 严格 SSL 验证 | `true` |
| `verifyIntegrity` | 安装后验证完整性 | `true` |
| `maxParallelDownloads` | 最大并行下载数 | `8` |
| `cacheDirectory` | 自定义缓存目录 | `~/.valkyrie/cache` |

镜像源配置（`config.von` 中的 `mirrors` 字段）：
```von
[mirrors]
"registry.npmjs.org" = "https://registry.npmmirror.com"
```

## 与 VCC 的关系

Legion 编排 Valkyrie 编译器（VCC）的正式输入与产物，编译器不依赖 Legion 的工程配置和注册表机制。Legion 解析、获取、验证并锁定 `.nyar` 依赖，由 resolver 提供不可变依赖视图；编译器通过正式入口消费已验证程序集中的语言事实和可复用分析结果。

1. Legion 解析依赖声明，获取并校验确切程序集与依赖身份。
2. resolver 提供已解析依赖视图，语言加载入口验证语言/dialect 与分析结果适用条件。
3. 编译器完成本次需求的绑定、实例化、分析/优化和目标适配，再提交目标产物。

编译器可以独立接受正式输入，不自行解析 npm 元数据、扫描任意 `vendors` 或把目录存在当作依赖闭合。包管理、语言验证与目标编码保持各自职责。

```mermaid
flowchart LR
    Registry[注册表]
    Legion[Legion]
    Vendors[已解析依赖视图]
    VCC[VCC]
    ArtifactSet[ArtifactSet]

    Registry -->|提供程序集与元数据| Legion
    Legion -->|解析并落成本地依赖视图| Vendors
    Vendors -->|只暴露稳定依赖结果| VCC
    VCC -->|编译与打包| ArtifactSet

    classDef phase fill:#f6f9fc,stroke:#8a9aad,stroke-width:1.2px,color:#1f2937;
    classDef boundary fill:#fff8e8,stroke:#d6a93d,stroke-width:1.2px,color:#5c4400;
    classDef delivery fill:#f3fbf6,stroke:#7fb77e,stroke-width:1.2px,color:#1f5130;

    class Registry,Legion,VCC phase;
    class Vendors boundary;
    class ArtifactSet delivery;
```

## 环境变量

| 变量 | 说明 | 默认值 |
|:---|:---|:---|
| `VALKYRIE_HOME` | Legion 全局目录 | `~/.valkyrie` |
| `VALKYRIE_REGISTRY` | 默认注册表 | `npm` |
| `VALKYRIE_CACHE` | 缓存目录 | `$VALKYRIE_HOME/cache` |
| `LEGION_HOOK_NAME` | 钩子执行时注入的钩子名称 | 当前执行的钩子名 |
| `LEGION_HOOK_SHELL` | 钩子执行时注入的 Shell 配置 | 钩子定义的 Shell |
