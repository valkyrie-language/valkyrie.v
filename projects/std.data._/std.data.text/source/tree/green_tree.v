namespace std.data.text;

using std.collection::{ArrayStorage};
using std.types::{Option, Some, None};
using std.data.text.{ParserRuleIdentity};

structure ParserSyntaxKind {
    index: usize
}

unite GreenNodeKind {
    GreenLeaf
    [constructor]
    GreenSyntax { syntax: ParserSyntaxKind }
    [constructor]
    GreenRule { rule: ParserRuleIdentity }
}

# Nodes contain no snapshot positions. A reused subtree can be attached to a
# different parent without allocating or updating any descendant.
class GreenNode {
    kind: GreenNodeKind
    text_length: usize
    children: [GreenNode]
}

structure GreenTree {
    roots: Option<GreenNodeSequence>
}

class GreenNodeSequence {
    node: GreenNode
    previous: Option<GreenNodeSequence>
    count: usize
}

class GreenBuilderFrame {
    kind: GreenNodeKind
    outer_children: Option<GreenNodeSequence>
    outer_frame: Option<GreenBuilderFrame>
}

structure BuilderCheckpoint {
    children: Option<GreenNodeSequence>
    frame: Option<GreenBuilderFrame>
}

micro green_tree_text_length(tree: GreenTree) -> usize {
    let mut remaining: Option<GreenNodeSequence> = tree.roots
    let mut total: usize = 0
    while remaining.is_some() {
        let entry: GreenNodeSequence = remaining.unwrap()
        total = total + entry.node.text_length
        remaining = entry.previous
    }
    return total
}

# 绿树完整性核对：叶子不带子节点；容器节点的 `text_length` 等于
# 所有子节点 `text_length` 之和，且整棵子树同样成立。
# 构树器只负责组装；消费端复用共享子树前可据此拒绝被破坏的节点。
micro green_node_is_consistent(node: GreenNode) -> bool {
    let mut child_total: usize = 0
    let mut all_consistent: bool = true
    let mut index: usize = 0
    while index < node.children.length() {
        let child: GreenNode = node.children⁅index⁆
        child_total = child_total + child.text_length
        if !green_node_is_consistent(child) {
            all_consistent = false
        }
        index = index + 1
    }
    match node.kind {
        case GreenLeaf:
            return node.children.length() == 0
        case GreenSyntax { syntax }:
            return all_consistent && child_total == node.text_length
        case GreenRule { rule }:
            return all_consistent && child_total == node.text_length
    }
}

class GreenBuilder {
    _children: Option<GreenNodeSequence>
    _frame: Option<GreenBuilderFrame>
}

imply GreenBuilder {
    micro new() -> Self {
        return GreenBuilder { _children: None, _frame: None }
    }

    micro checkpoint(self) -> BuilderCheckpoint {
        return BuilderCheckpoint { children: self._children, frame: self._frame }
    }

    micro rollback(mut self, checkpoint: BuilderCheckpoint) -> unit {
        self._children = checkpoint.children
        self._frame = checkpoint.frame
    }

    micro begin_node(mut self, syntax: ParserSyntaxKind) -> unit {
        self.begin_frame(GreenSyntax { syntax: syntax })
    }

    micro begin_rule(mut self, rule: ParserRuleIdentity) -> unit {
        self.begin_frame(GreenRule { rule: rule })
    }

    private micro begin_frame(mut self, kind: GreenNodeKind) -> unit {
        self._frame = Some(GreenBuilderFrame { kind: kind, outer_children: self._children, outer_frame: self._frame })
        self._children = None
    }

    micro leaf(mut self, text_length: usize) -> unit {
        self.attach(GreenNode { kind: GreenLeaf, text_length: text_length, children: [] })
    }

    micro finish_node(mut self) -> GreenNode {
        let frame: GreenBuilderFrame = self._frame.unwrap()
        let mut remaining: Option<GreenNodeSequence> = self._children
        let mut count: usize = 0
        if remaining.is_some() {
            count = remaining.unwrap().count
        }
        let mut reversed: ArrayStorage<GreenNode> = ArrayStorage::with_capacity(count)
        let mut text_length: usize = 0
        while remaining.is_some() {
            let entry: GreenNodeSequence = remaining.unwrap()
            reversed.initialize(entry.node)
            text_length = text_length + entry.node.text_length
            remaining = entry.previous
        }
        # The linked list is newest first. Reverse the fully initialized array
        # in place without exposing a partially initialized slot to readers.
        let mut children: [GreenNode] = reversed.finalize()
        let mut left: usize = 0
        while left < count / 2 {
            let right: usize = count - left - 1
            let saved: GreenNode = children⁅left⁆
            children⁅left⁆ = children⁅right⁆
            children⁅right⁆ = saved
            left = left + 1
        }
        self._children = frame.outer_children
        self._frame = frame.outer_frame
        let node: GreenNode = GreenNode { kind: frame.kind, text_length: text_length, children: children }
        self.attach(node)
        return node
    }

    micro attach(mut self, node: GreenNode) -> unit {
        let mut count: usize = 1
        if self._children.is_some() {
            count = self._children.unwrap().count + 1
        }
        self._children = Some(GreenNodeSequence { node: node, previous: self._children, count: count })
    }

    micro build(self) -> GreenTree {
        return GreenTree { roots: self._children }
    }
}