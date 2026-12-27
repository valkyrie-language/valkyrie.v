namespace std.operator;

using std.operator;

trait Equal {
    infix `==`(self, other: Self): bool

    infix `!=`(self, other: Self): bool
}

# 只比较两个活引用是否指向同一对象。别名为真，内容相同的不同对象为假。
# 运行时负责对象身份；不调用用户定义的相等运算，也不要求对象地址固定。
[host_contract]
micro reference_equal<T>(left: T, right: T): bool
