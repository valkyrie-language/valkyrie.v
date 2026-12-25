namespace nyar.vm.legend_vm;

using nyar.vm.legend_vm;
using std.collection.{Equal};
using std.types.{Option};

# 残余操作：特化期未能静态定案的操作原样保留；身份来自原程序位置，
# 协调器不按语言名称分类，也不统一改写各语言的操作语义。
structure LegendResidualOp<Op, Dep> {
    operation: Op
    dependencies: [Dep]
}

# 解释调度消除与动态查找消除是两个独立结论：任一不成立都保留对应原路径，
# 不能由调度消除推导查找消除，反之亦然。AOT 制品本身又是第三个独立结论。
structure LegendResidualProgram<Op, Dep, Entry> {
    operations: [LegendResidualOp<Op, Dep>]
    dependencies: [Dep]
    entry: Option<Entry>
    dispatch_eliminated: bool
    lookup_eliminated: bool
}

imply LegendResidualProgram<Op, Dep, Entry> {
    micro is_dispatch_eliminated(self): bool {
        return self.dispatch_eliminated
    }

    micro is_lookup_eliminated(self): bool {
        return self.lookup_eliminated
    }
}

# 依赖闭包：残余操作直接或间接观察到的对象/字段/容器/元表/原型/描述符/调用目标/模块状态身份。
# 守卫失效所需的解释路径随闭包保留；闭包不扩张到整堆，只保留特化期实际观察到的边。
structure LegendDependencyClosure<Dep> { edges: [Dep] }

imply LegendDependencyClosure<Dep> {
    micro observes(self, identity: Dep) -> bool where Dep: Equal {
        let mut index: usize = 0
        while index < self.edges.length() {
            if self.edges⁅index⁆ == identity {
                return true
            }
            index = index + 1
        }
        return false
    }
}

# AOT 制品：残余程序加已检查依赖闭包；制品不含未绑定的运行期回调或入口。
# 制品生成不等于调度或查找已消除，后两者在残余程序上分别结论。
structure LegendArtifact<R, D> {
    residual: R
    dependencies: D
}

imply LegendArtifact<R, D> {
    micro dependency_closure(self) -> D {
        return self.dependencies
    }
}
