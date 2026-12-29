namespace std.data.text;

using std.data.text.{SyntaxNode, SyntaxTree};
using std.collection.{ArrayList};
using std.types.{Option, Some, None};

structure SyntaxRuntimeDiagnostic {
    position: usize
    code: utf8
    message: utf8
}

micro new_syntax_runtime_diagnostic(position: usize, code: utf8, message: utf8) -> SyntaxRuntimeDiagnostic {
    return SyntaxRuntimeDiagnostic {
        position: position,
        code: code,
        message: message
    }
}

micro new_syntax_input_view<Token, K>(
    token_kind: micro(Token) -> K,
    is_trivia: micro(K) -> bool,
    is_error: micro(K) -> bool,
    is_eof: micro(K) -> bool,
    is_word: micro(Token) -> bool,
    is_symbol: micro(Token) -> bool,
    is_identifier: micro(Token) -> bool,
    spelling: micro(Token) -> utf8,
    text_length: micro(Token) -> usize,
    line: micro(Token) -> usize,
    column: micro(Token) -> usize
) -> SyntaxInputView<Token, K> {
    let view: SyntaxInputView<Token, K> = SyntaxInputView {
        token_kind: token_kind,
        is_trivia: is_trivia,
        is_error: is_error,
        is_eof: is_eof,
        is_word: is_word,
        is_symbol: is_symbol,
        is_identifier: is_identifier,
        spelling: spelling,
        text_length: text_length,
        line: line,
        column: column
    }
    return view
}

# 通用词法视图：格式把原始 token 映射为词法类别 K，并提供只读查询。
# 公共执行器不枚举任何语言的具体类别，只查询 trivia / error / EOF 与拼写。
structure SyntaxInputView<Token, K> {
    token_kind: micro(Token) -> K
    is_trivia: micro(K) -> bool
    is_error: micro(K) -> bool
    is_eof: micro(K) -> bool
    is_word: micro(Token) -> bool
    is_symbol: micro(Token) -> bool
    is_identifier: micro(Token) -> bool
    spelling: micro(Token) -> utf8
    text_length: micro(Token) -> usize
    line: micro(Token) -> usize
    column: micro(Token) -> usize
}

class SyntaxBuilderFrame<K, N> {
    is_poison: bool
    kind: Option<N>
    reason: utf8
    children: ArrayList<SyntaxNode<K, N>>
}

# 事件构树检查点：保存帧深度、各帧已挂子项数量与根节点，供事务回滚。
structure SyntaxBuilderCheckpoint<K, N> {
    frame_count: usize
    root: Option<SyntaxNode<K, N>>
    child_counts: [usize]
}

# 事件构树器：规则只发 begin/finish 与叶/缺失/污染事件；树节点保存相对长度。
# 缺失项挂在当前打开的父帧名下（归属父结构），跳过的真实材料由 Poison 外壳包裹。
# 试探失败时通过 checkpoint/rollback 撤销已挂事件，不留悬空引用。
class SyntaxBuilder<K, N> {
    _frames: ArrayList<SyntaxBuilderFrame<K, N>>
    _root: Option<SyntaxNode<K, N>>
}

imply SyntaxBuilder<K, N> {
    micro new() -> Self {
        return SyntaxBuilder {
            _frames: ArrayList::new(16),
            _root: None
        }
    }

    micro begin_node(mut self, kind: N) -> unit {
        self._frames.push(SyntaxBuilderFrame {
            is_poison: false,
            kind: Some(kind),
            reason: "",
            children: ArrayList::new(8)
        })
    }

    micro begin_node_from_last(mut self, kind: N) -> bool {
        if self._frames.length() == 0 {
            return false
        }
        let parent: SyntaxBuilderFrame<K, N> = self._frames⁅self._frames.length() - 1⁆
        if parent.children.length() == 0 {
            return false
        }
        let last: SyntaxNode<K, N> = parent.children.pop().unwrap()
        let mut frame_children: ArrayList<SyntaxNode<K, N>> = ArrayList::new(8)
        frame_children.push(last)
        self._frames.push(SyntaxBuilderFrame {
            is_poison: false,
            kind: Some(kind),
            reason: "",
            children: frame_children
        })
        return true
    }

    micro begin_poison(mut self, reason: utf8) -> unit {
        self._frames.push(SyntaxBuilderFrame {
            is_poison: true,
            kind: None,
            reason: reason,
            children: ArrayList::new(4)
        })
    }

    micro attach(mut self, node: SyntaxNode<K, N>) -> unit {
        if self._frames.length() == 0 {
            self._root = Some(node)
            return
        }
        let frame: SyntaxBuilderFrame<K, N> = self._frames⁅self._frames.length() - 1⁆
        frame.children.push(node)
    }

    micro finish_node(mut self) -> SyntaxNode<K, N> {
        let frame: SyntaxBuilderFrame<K, N> = self._frames.pop().unwrap()
        let mut children_array: [SyntaxNode<K, N>] = frame.children.to_array()
        let mut total: usize = 0
        let mut index: usize = 0
        while index < children_array.length() {
            total = total + syntax_node_length(children_array⁅index⁆)
            index = index + 1
        }
        let node: SyntaxNode<K, N> = if frame.is_poison {
            new_syntax_poison::<K, N>(total, children_array, frame.reason)
        }
        else {
            new_syntax_node::<K, N>(frame.kind.unwrap(), total, children_array)
        }
        self.attach(node)
        return node
    }

    micro token_leaf(mut self, kind: K, text_length: usize) -> unit {
        self.attach(new_syntax_token::<K, N>(kind, text_length))
    }

    # 缺失项归属当前打开的父结构；零宽，不产出原文。
    micro missing_leaf(mut self, reason: utf8) -> unit {
        self.attach(new_syntax_missing::<K, N>(0, reason))
    }

    micro checkpoint(self) -> SyntaxBuilderCheckpoint<K, N> {
        let mut counts: ArrayList<usize> = ArrayList::new(self._frames.length())
        let mut index: usize = 0
        while index < self._frames.length() {
            let frame: SyntaxBuilderFrame<K, N> = self._frames⁅index⁆
            counts.push(frame.children.length())
            index = index + 1
        }
        return SyntaxBuilderCheckpoint {
            frame_count: self._frames.length(),
            root: self._root,
            child_counts: counts.to_array()
        }
    }

    micro rollback(mut self, checkpoint: SyntaxBuilderCheckpoint<K, N>) -> unit {
        while self._frames.length() > checkpoint.frame_count {
            self._frames.pop()
        }
        let mut index: usize = 0
        while index < self._frames.length() {
            let frame: SyntaxBuilderFrame<K, N> = self._frames⁅index⁆
            let recorded: usize = checkpoint.child_counts⁅index⁆
            while frame.children.length() > recorded {
                frame.children.pop()
            }
            index = index + 1
        }
        self._root = checkpoint.root
    }

    micro build(mut self) -> Option<SyntaxTree<K, N>> {
        if self._root.is_some() {
            let tree: SyntaxTree<K, N> = SyntaxTree { root: self._root.unwrap(), origin: None }
            return Some(tree)
        }
        return None
    }
}
