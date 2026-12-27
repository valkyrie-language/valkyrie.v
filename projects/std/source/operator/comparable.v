namespace std.operator;

using std.operator;

# Comparable: 三态全序合同 —— 类型自带唯一、可观察、规范的三态序。
#
# 语义基线（合同的一部分，实现必须遵守）：
#
# - 判据是「能否定义」而不是「是否已经声明 `<`」：只要类型的 API 表面能给出
#   0..length 的可观察元素序列（如 `⁅ ⁆`），其字典序就是规范的，与容量无关。
#   因此序列容器（Array / ArrayList / ArrayView / LinkedList / Deque /
#   RingBuffer / Stack / Queue）与 BitSet（位序）都可以实现本合同。
# - 不可实现的典型：HashMap / HashSet / HashMultiSet / MultiSet / SwissTable /
#   SwissSet（哈希种子与插入历史影响布局）；OrderedMap / OrderedSet（迭代序
#   = 插入历史）；BinaryHeap / PriorityQueue（数组布局是插入历史产物，且等键
#   tie-break 未定义）；f32 / f64（IEEE NaN 与 ±0 与三态序冲突）。
# - `compare` 是唯一必实现成员。实现方契约：对任意 `(a, b)` 必须返回
#   `Less` / `Equal` / `Greater` 之一。偏序的不可比状态不属于本类型。
# - `<=>` 与四个布尔算子 `<` / `<=` / `>` / `>=` 全部是默认体，由同一个三态
#   结果派生；实现方一律不重复声明这五个成员。
# - 稳定性不属于本合同：稳定性是排序入口（`sort` / `sorted`）的属性，
#   `Comparable` 只描述序，不描述并列键的相对顺序。
# - 本合同与容器约束正交：`Comparable` 只决定「元素能不能比」，不决定
#   「容器能不能排序」。`Stack` / `Queue` / `RingBuffer` 可 `Comparable`，
#   但不满足 `Cardinal + Countable`，因此进不了 `sort`。
# - `Comparable: Equal`：`compare` 的契约要求 `a == b ⟺ compare(a, b) == Equal`，
#   所以 `==` 必须是本合同的前置能力，不是可选项。
#
# 三态全序。
enums Ordering {
    Less
    Equal
    Greater
}

imply Ordering {
    # 本方法是全库唯一产生 -1 / 0 / 1 的位置，内部一律 Ordering。
    micro to_code(self): i32 {
        match self {
            case Less:
                -1
            case Equal:
                0
            case Greater:
                1
        }
    }
}

# `Ordering` 的相等比较手写，不走 derive：
# derive 是给用户结构体生成代码的机制，钥匙是 `Eq`，与本合同 `Equal` 名字
# 不对齐；std 核心类型不依赖未完成的代码生成设施。
imply Ordering: std::operator::Equal {
    infix `==`(self, other: Self): bool {
        match self {
            case Less:
                match other {
                    case Less:
                        true
                    case Equal:
                        false
                    case Greater:
                        false
                }
            case Equal:
                match other {
                    case Less:
                        false
                    case Equal:
                        true
                    case Greater:
                        false
                }
            case Greater:
                match other {
                    case Less:
                        false
                    case Equal:
                        false
                    case Greater:
                        true
                }
        }
    }

    infix `!=`(self, other: Self): bool {
        return !(self == other)
    }
}

trait Comparable: Equal {
    # 唯一必实现成员。
    micro compare(self, other: Self): Ordering

    infix `<=>`(self, other: Self): Ordering {
        return self.compare(other)
    }

    # [临时形态: 等 <=> token 落地后改回]
    # 四个派生算子当前用 `self.compare(other)`；token 落地后改回
    # `match self <=> other { ... }`，语义不变。
    infix `<`(self, other: Self): bool {
        match self.compare(other) {
            case Less:
                true
            case Equal:
                false
            case Greater:
                false
        }
    }

    infix `<=`(self, other: Self): bool {
        match self.compare(other) {
            case Less:
                true
            case Equal:
                true
            case Greater:
                false
        }
    }

    infix `>`(self, other: Self): bool {
        match self.compare(other) {
            case Less:
                false
            case Equal:
                false
            case Greater:
                true
        }
    }

    infix `>=`(self, other: Self): bool {
        match self.compare(other) {
            case Less:
                false
            case Equal:
                true
            case Greater:
                true
        }
    }
}
