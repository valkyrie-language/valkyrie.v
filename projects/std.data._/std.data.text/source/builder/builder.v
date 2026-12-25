namespace std.data.text;

using std.data.{DataOutcome};
using std.data.text.{DataCstNode, BuilderCache};
using std.types::{Option};

# CST -> AST。唯一允许做语法到语义结构映射的一层。
# 恢复语义：对 `Missing`/`Poison` 子树如实映射为 AST 侧的缺席/污染占位
# （或按格式定义降级），诊断透传并可补充；不得静默丢弃损坏子树。
trait Builder {
    type TokenKind;
    type Ast;
    type Settings;
    type StructuralKey;
    type Cache: BuilderCache<Self::StructuralKey, Self::Ast>;

    micro build(self, node: DataCstNode<TokenKind>, settings: Settings, cache: Option<Cache>) -> DataOutcome<Ast>
}
