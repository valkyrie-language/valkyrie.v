namespace std.operator;

using std.operator;

trait Equal {
    infix `==`(self, other: Self): bool

    infix `!=`(self, other: Self): bool
}

# 引用同一性比较：由目标适配器按引用/对象载体地址比较实现；
# 引用类型（class）的 `Equal` 实现可直接委托本合同。
[host_contract]
micro reference_equal<T>(left: T, right: T): bool
