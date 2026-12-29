namespace std.data.text;

using std.data.{DataOutcome};
using std.data.text.{SyntaxTreeView, BuilderCache};
using std.types.{Option};

# CST -> AST。唯一允许做语法到语义结构映射的一层。
#
# Builder 只读绑定视图的结构、声明角色与叶内容；不重扫原文补树，不做名称解析。
# 恢复语义：对 `Missing`/`Poison` 子树如实映射为 AST 侧的缺席/污染占位（或按
# 格式定义降级），诊断透传并可补充；不得静默丢弃损坏子树。
# 缓存以 `Option<Cache>` 选择启用；关闭提取缓存不影响树本身与其它阶段。
trait Builder {
    type TokenKind;
    type SyntaxKind;
    type Ast;
    type Settings;
    type StructuralKey;
    type Cache: BuilderCache<Self::StructuralKey, Self::Ast>;

    micro build(self, view: SyntaxTreeView<TokenKind, SyntaxKind>, settings: Settings, cache: Option<Cache>) -> DataOutcome<Ast>
}
