namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using std.data.text.valkyrie;
using std.types.{Some, None};

# A return is checked at its own site. Only paths that reach a join contribute
# a value there. Do not infer termination from a return in an unrelated arm.
imply ValkyrieAnalyzer {
    micro block_exits(self, module: ValkyrieBodySyntax, id: i32) -> bool {
        if id < 0 || id as usize >= module.blocks.length() { return false }
        let block: ValkyrieBlock = module.blocks⁅id as usize⁆
        let mut i: usize = 0
        while i < block.statements.length() {
            let statement: ValkyrieStatement = module.statements⁅block.statements⁅i⁆ as usize⁆
            match statement.kind {
                case Return { has_value, value }: return true
                # The current statement form lowers to a terminating MIR edge.
                case Raise { value }: return true
                # Both jump away from this join. The loop owns its own exit edges.
                case Break: return true
                case Continue: return true
                case While { condition, body }:
                    match self._non_fallthrough_loops {
                        case Some(loops): if loops.get(block.statements⁅i⁆).is_some() { return true }
                        case None: ()
                    }
                case Expr { expr }:
                    if self.expression_exits(module, expr) { return true }
                case If { condition, then_block, has_else, else_block }:
                    if has_else && self.block_exits(module, then_block) && self.block_exits(module, else_block) { return true }
                else: ()
            }
            i = i + 1
        }
        return block.has_tail && self.expression_exits(module, block.tail)
    }

    micro expression_exits(self, module: ValkyrieBodySyntax, id: i32) -> bool {
        if id < 0 || id as usize >= module.expressions.length() { return false }
        match module.expressions⁅id as usize⁆.kind {
            case BlockExpr { block }: return self.block_exits(module, block)
            case IfExpr { condition, then_block, has_else, else_block }:
                return has_else && self.block_exits(module, then_block) && self.block_exits(module, else_block)
            case MatchExpr { scrutinee, arms }:
                let mut i: usize = 0
                match self._exhaustive_matches {
                    case Some(coverage): if coverage.get(id).is_none() { return false }
                    case None: return false
                }
                while i < arms.length() {
                    let arm: ValkyrieMatchArm = module.match_arms⁅arms⁅i⁆ as usize⁆
                    if !self.expression_exits(module, arm.body) { return false }
                    i = i + 1
                }
                return true
            else: return false
        }
    }
}
