# `unicode.types`

Unicode 码点属性**数据**底包（纯数据，无宿主绑定，locale 无关）。

## 版本

- 包版本：`0.1.0`
- UCD 版本：`16.0.0`
- `unicode.types` 依赖 `std` 的数组与字符声明。升级 UCD 时升级本包版本。

## 当前能力

| 属性             | UCD 来源                 | 数据 |
|:-----------------|:-------------------------|:-----|
| `White_Space`    | `PropList.txt`           | `unicode_white_space_ranges()`：10 段 / 25 个码点 |
| `Cased`          | `DerivedCoreProperties.txt` | `unicode_cased_ranges()`：117 段 |
| `Case_Ignorable` | `DerivedCoreProperties.txt` | `unicode_case_ignorable_ranges()`：335 段 |

后两项供 `unicode.case` 的 Final_Sigma 上下文判定使用；本包只提供数据，不做判定。

## 边界

- 上层包显式使用属性表。`std` 的裁剪和切分采用固定集合，升级本包不会改变它们。
- 表只覆盖 BMP，这是当前生成器的限制。此版本的 `White_Space` 全部位于 BMP。
- 不做语言/区域相关判定，只做 UCD 属性数据。
- 表由脚本生成，不手改。

## 再生成

```powershell
node scripts/gen-unicode-types.mjs    # White_Space
node scripts/gen-unicode-case.mjs     # Cased / Case_Ignorable（与 unicode.case 同一次生成）
```

脚本默认从 `https://www.unicode.org/Public/16.0.0/ucd/` 下载数据到
`.cache/unicode/16.0.0`（已存在则复用），并把输入 SHA-256 写入生成文件头。
