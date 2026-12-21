namespace std.data.parser;

using std.data.parser;

using std.collection::{ArrayList};

# 不可变 Green 树：节点只保存结构信息与文本长度，不保存绝对位置。
# 文件头部插入文本时，后续无关子树仍可整棵共享，位置由当前快照的视图重新计算。

structure GreenNode {
    kind: utf8
    text_length: usize
    children: [i32]
    token_index: i32
}

structure GreenTree {
    nodes: [GreenNode]
    roots: [i32]
}

micro green_node_is_leaf(node: GreenNode) -> bool {
    return node.token_index >= 0
}

micro green_tree_text_length(tree: GreenTree) -> usize {
    let mut total: usize = 0
    let mut index: usize = 0
    while index < tree.roots.length() {
        let root: i32 = tree.roots⁅index⁆
        if root >= 0 && (root as usize) < tree.nodes.length() {
            total = total + tree.nodes⁅root as usize⁆.text_length
        }
        index = index + 1
    }
    return total
}

structure BuilderCheckpoint {
    nodes: usize
    roots: usize
    children: usize
    frames: usize
}

# 可追加的 Green 树构建器：支持检查点与回溯撤销。
# 打开帧与其子节点使用扁平数组存储，避免嵌套容器在种子后端上的布局风险。
class GreenBuilder {
    _nodes: ArrayList<GreenNode>
    _lengths: ArrayList<usize>
    _roots: ArrayList<i32>
    _frame_kinds: ArrayList<utf8>
    _frame_starts: ArrayList<usize>
    _children: ArrayList<i32>
}

imply GreenBuilder {
    micro new() -> Self {
        return GreenBuilder {
            _nodes: ArrayList::new(64),
            _lengths: ArrayList::new(64),
            _roots: ArrayList::new(4),
            _frame_kinds: ArrayList::new(16),
            _frame_starts: ArrayList::new(16),
            _children: ArrayList::new(64)
        }
    }

    micro checkpoint(self) -> BuilderCheckpoint {
        return BuilderCheckpoint {
            nodes: self._nodes.length(),
            roots: self._roots.length(),
            children: self._children.length(),
            frames: self._frame_kinds.length()
        }
    }

    micro rollback(mut self, checkpoint: BuilderCheckpoint) -> unit {
        while self._nodes.length() > checkpoint.nodes {
            self._nodes.pop()
            self._lengths.pop()
        }
        while self._roots.length() > checkpoint.roots {
            self._roots.pop()
        }
        while self._children.length() > checkpoint.children {
            self._children.pop()
        }
        while self._frame_kinds.length() > checkpoint.frames {
            self._frame_kinds.pop()
            self._frame_starts.pop()
        }
    }

    micro begin_node(mut self, kind: utf8) -> unit {
        self._frame_kinds.push(kind)
        self._frame_starts.push(self._children.length())
    }

    micro leaf(mut self, kind: utf8, text_length: usize, token_index: i32) -> i32 {
        let index: i32 = self._nodes.length() as i32
        self._nodes.push(GreenNode {
            kind: kind,
            text_length: text_length,
            children: [],
            token_index: token_index
        })
        self._lengths.push(text_length)
        self.attach(index)
        return index
    }

    micro finish_node(mut self) -> i32 {
        if self._frame_kinds.length() == 0 {
            return -1
        }
        let kind: utf8 = self._frame_kinds.pop().unwrap()
        let start: usize = self._frame_starts.pop().unwrap()
        let total: usize = self._children.length()
        let mut child_count: usize = 0
        if total > start {
            child_count = total - start
        }
        let mut children: ArrayList<i32> = ArrayList::new(child_count)
        let child_snapshot: [i32] = self._children.to_array()
        let length_snapshot: [usize] = self._lengths.to_array()
        let mut text_length: usize = 0
        let mut offset: usize = 0
        while offset < child_count {
            let child: i32 = child_snapshot⁅start + offset⁆
            children.push(child)
            if child >= 0 && (child as usize) < length_snapshot.length() {
                text_length = text_length + length_snapshot⁅child as usize⁆
            }
            offset = offset + 1
        }
        while self._children.length() > start {
            self._children.pop()
        }
        let node_index: i32 = self._nodes.length() as i32
        self._nodes.push(GreenNode {
            kind: kind,
            text_length: text_length,
            children: children.to_array(),
            token_index: -1
        })
        self._lengths.push(text_length)
        self.attach(node_index)
        return node_index
    }

    micro attach(mut self, node_index: i32) -> unit {
        if self._frame_kinds.length() > 0 {
            self._children.push(node_index)
        }
        else {
            self._roots.push(node_index)
        }
    }

    micro node_count(self) -> usize {
        return self._nodes.length()
    }

    micro node_at(self, index: i32) -> GreenNode {
        let all: [GreenNode] = self._nodes.to_array()
        return all⁅index as usize⁆
    }

    # 抽取 `[start, stop)` 区间的子树，并把子下标改写为相对子树根的偏移。
    micro nodes_between(self, start: usize, stop: usize) -> [GreenNode] {
        let all: [GreenNode] = self._nodes.to_array()
        let mut copied: ArrayList<GreenNode> = ArrayList::new(stop - start)
        let mut index: usize = start
        while index < stop {
            let node: GreenNode = all⁅index⁆
            let mut relative: ArrayList<i32> = ArrayList::new(node.children.length())
            let mut child_index: usize = 0
            while child_index < node.children.length() {
                relative.push(node.children⁅child_index⁆ - start as i32)
                child_index = child_index + 1
            }
            copied.push(GreenNode {
                kind: node.kind,
                text_length: node.text_length,
                children: relative.to_array(),
                token_index: node.token_index
            })
            index = index + 1
        }
        return copied.to_array()
    }

    # 把缓存中的子树追加到当前构建器；只有子树根挂到父节点/根列表。
    micro append_subtree(mut self, nodes: [GreenNode], root_offset: i32) -> i32 {
        let base: i32 = self._nodes.length() as i32
        let mut index: usize = 0
        while index < nodes.length() {
            let node: GreenNode = nodes⁅index⁆
            let mut shifted: ArrayList<i32> = ArrayList::new(node.children.length())
            let mut child_index: usize = 0
            while child_index < node.children.length() {
                shifted.push(node.children⁅child_index⁆ + base)
                child_index = child_index + 1
            }
            self._nodes.push(GreenNode {
                kind: node.kind,
                text_length: node.text_length,
                children: shifted.to_array(),
                token_index: node.token_index
            })
            self._lengths.push(node.text_length)
            index = index + 1
        }
        let root: i32 = base + root_offset
        self.attach(root)
        return root
    }

    micro build(self) -> GreenTree {
        return GreenTree {
            nodes: self._nodes.to_array(),
            roots: self._roots.to_array()
        }
    }
}
