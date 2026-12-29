namespace nyar.language.valkyrie;

using std.collection.{ArrayList};
using std.diagnostic.{Diagnostic, Error, Span, new_span};
using std.data.text.{SyntaxNode, SyntaxTreeView, syntax_node_length};
using std.data.text.valkyrie.{ValkyrieSyntaxKind, ValkyrieTokenKind};
using std.types.{Option, Some, None};

# Valkyrie 卫生宏展开与目标依赖追踪（合同 10 §6 / §6.1）：
# - 只从 CST `MacroInsertionPoint` / `MacroDefinition` / `MacroCall` 结构节点读取宏事实；
#   原样字符串 Token 与注释 trivia 不会成为指令节点，因此其中相同文本永不触发展开。
# - `<% match arch %>`：arch 来自 Session 正式目标输入（`arch_tag` option，映射见下），
#   选中分支的既有 CST 子项原文保留并删除宏控制壳，展开文本再经同一前端入口正常收集声明。
# - quote/unquote 逐层配对：进入引用深度 +1，匹配层 unquote 抵消一层；无匹配引用的插入
#   报精确 span 的 `valkyrie.macro.unmatched_unquote`，绝不遍历到插入节点就盲目求值。
# - 每次展开分配新鲜 `expansion_serial` 与绑定身份；定义处自由引用保留定义环境身份，
#   调用处插入片段保留调用处身份，同名局部互不捕获。
# - 用户函数式 `macro @m(...)` 的 Stage-n AST 体求值尚未接入时，给出精确具体错误码
#   `valkyrie.macro.body_stage_eval_required`，不再对所有调用一刀切 `unexpanded`。

structure ValkyrieMacroBinding {
    name: utf8
    parameters: [utf8]
    definition_span: Span
    requires_at: bool
    binding_serial: usize
}

structure ValkyrieMacroReference {
    name: utf8
    span: Span
}

structure ValkyrieMacroReferenceBinding {
    reference_span: Span
    definition_span: Span
    binding_id: usize
}

structure ValkyrieMacroFragmentReplacement {
    span: Span
    replacement: utf8
    related_definition: Span
    binding_id: usize
}

structure ValkyrieMacroExpansion {
    bindings: [ValkyrieMacroBinding]
    references: [ValkyrieMacroReference]
    diagnostics: [Diagnostic]
    reference_bindings: [ValkyrieMacroReferenceBinding]
    replacements: [ValkyrieMacroFragmentReplacement]
    expanded_text: utf8
    source_changed: bool
    reads_target: bool
    read_options: [utf8]
    expansion_serial: usize
    residual_insertions: usize
}

structure ValkyrieHygienicBinding {
    name: utf8
    owner_serial: usize
}

# 宏源码条件名 `arch`（或显式 `arch_tag`）对应的正式 Session option 键。
micro valkyrie_macro_target_option_key() -> utf8 {
    return "arch_tag"
}

# quote 深度 +1。
micro macro_quote_enter(quote_depth: usize) -> usize {
    return quote_depth + 1
}

# unquote 抵消一层引用；无匹配引用（深度已为 0）返回 None 拒绝。
micro macro_unquote_leave(quote_depth: usize) -> Option<usize> {
    if quote_depth == 0 {
        return None
    }
    return Some(quote_depth - 1)
}

# 只有插入所在的引用层数与当前已抵消的 unquote 层数相等且非 0 时才回到当前执行层求值；
# 仍在更深引用内的插入保留给相应生成器，不提前执行（§6.1）。
micro macro_insertion_evaluates_here(quote_depth: usize, unquote_depth: usize) -> bool {
    return quote_depth > 0 && quote_depth == unquote_depth
}

# 宏引入局部绑定：身份携带本次展开的新鲜 serial，与调用点同名变量不同身份。
micro macro_hygienic_local_binding(name: utf8, expansion_serial: usize) -> ValkyrieHygienicBinding {
    return ValkyrieHygienicBinding { name: name, owner_serial: expansion_serial }
}

# 定义处自由引用：绑定到定义环境 serial，不被调用处同名局部捕获。
micro macro_hygienic_free_reference_binding(name: utf8, definition_env_serial: usize) -> ValkyrieHygienicBinding {
    return ValkyrieHygienicBinding { name: name, owner_serial: definition_env_serial }
}

# 调用处插入片段的引用：保留调用处环境 serial。
micro macro_hygienic_caller_binding(name: utf8, caller_env_serial: usize) -> ValkyrieHygienicBinding {
    return ValkyrieHygienicBinding { name: name, owner_serial: caller_env_serial }
}
private micro macro_is_name_token(kind: ValkyrieTokenKind) -> bool {
    match kind {
        case Identifier:
            return true
        case Keyword:
            return true
        else:
            return false
    }
}

private micro macro_is_parameter_modifier(kind: ValkyrieTokenKind, text: utf8) -> bool {
    if !macro_is_name_token(kind) {
        return false
    }
    return text == "macro" || text == "mut" || text == "out" || text == "var"
}

private micro macro_read_function(
    view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    children: [SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>],
    offset: usize,
    name: ArrayList<utf8>,
    parameters: ArrayList<utf8>
) -> unit {
    let mut child_offset: usize = offset
    let mut index: usize = 0
    let mut has_name: bool = false
    let mut opened: bool = false
    let mut waiting_parameter: bool = false
    let mut finished: bool = false
    while index < children.length() {
        let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = children⁅index⁆
        match child {
            case Token(kind, text_length):
                let text: utf8 = view.source.text.byte_slice(child_offset, text_length)
                if !finished && text == "@" {
                    waiting_parameter = false
                } else if !finished && text == "(" {
                    opened = true
                    waiting_parameter = true
                } else if !finished && text == ")" && opened {
                    finished = true
                } else if !finished && text == "," && opened {
                    waiting_parameter = true
                } else if !opened && !has_name && macro_is_name_token(kind) && text != "macro" {
                    name.push(text)
                    has_name = true
                } else if opened && !finished && waiting_parameter && macro_is_name_token(kind) && !macro_is_parameter_modifier(kind, text) {
                    parameters.push(text)
                    waiting_parameter = false
                }
            case Node(kind, text_length, nested):
                ()
            case Missing(text_length, reason):
                ()
            case Poison(text_length, nested, reason):
                ()
        }
        child_offset = child_offset + syntax_node_length(child)
        index = index + 1
    }
}

private micro macro_first_name(
    view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    offset: usize,
    name: ArrayList<utf8>
) -> bool {
    match node {
        case Token(kind, text_length):
            if macro_is_name_token(kind) {
                name.push(view.source.text.byte_slice(offset, text_length))
                return true
            }
            return false
        case Node(kind, text_length, children):
            let mut child_offset: usize = offset
            let mut index: usize = 0
            while index < children.length() {
                if macro_first_name(view, children⁅index⁆, child_offset, name) {
                    return true
                }
                child_offset = child_offset + syntax_node_length(children⁅index⁆)
                index = index + 1
            }
            return false
        case Missing(text_length, reason):
            return false
        case Poison(text_length, children, reason):
            let mut child_offset: usize = offset
            let mut index: usize = 0
            while index < children.length() {
                if macro_first_name(view, children⁅index⁆, child_offset, name) {
                    return true
                }
                child_offset = child_offset + syntax_node_length(children⁅index⁆)
                index = index + 1
            }
            return false
    }
}

private micro macro_read_call(
    view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    children: [SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>],
    offset: usize,
    name: ArrayList<utf8>
) -> unit {
    let mut child_offset: usize = offset
    let mut index: usize = 0
    let mut seen_at: bool = false
    while index < children.length() {
        let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = children⁅index⁆
        match child {
            case Token(kind, text_length):
                let text: utf8 = view.source.text.byte_slice(child_offset, text_length)
                if text == "@" && !seen_at {
                    seen_at = true
                } else if seen_at && macro_first_name(view, child, child_offset, name) {
                    break
                }
            case Node(kind, text_length, nested):
                if seen_at && macro_first_name(view, child, child_offset, name) {
                    break
                }
            case Missing(text_length, reason):
                ()
            case Poison(text_length, nested, reason):
                if seen_at && macro_first_name(view, child, child_offset, name) {
                    break
                }
        }
        child_offset = child_offset + syntax_node_length(child)
        index = index + 1
    }
}


private micro macro_all_whitespace(text: utf8) -> bool {
    let length: usize = text.byte_length()
    if length == 0 {
        return true
    }
    let mut index: usize = 0
    while index < length {
        let b: u32 = text.byte_at(index) as u32
        if b != 32 && b != 9 && b != 10 && b != 13 {
            return false
        }
        index = index + 1
    }
    return true
}

# 提取 `<% ... %>` 节点内除定界符与空白外的 token 拼写（只读 CST Token 子项，不扫源码行）。
private micro macro_directive_words(
    view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    offset: usize
) -> [utf8] {
    let mut words: ArrayList<utf8> = ArrayList::new(0)
    match node {
        case Node(kind, text_length, children):
            let mut child_offset: usize = offset
            let mut index: usize = 0
            while index < children.length() {
                let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = children⁅index⁆
                match child {
                    case Token(token_kind, token_length):
                        let text: utf8 = view.source.text.byte_slice(child_offset, token_length)
                        if text != "<%" && text != "%>" && !macro_all_whitespace(text) {
                            words.push(text)
                        }
                    else:
                        ()
                }
                child_offset = child_offset + syntax_node_length(child)
                index = index + 1
            }
        else:
            ()
    }
    return words.to_array()
}

# 指令类别码：0 非指令，1 match 开，2 case，3 else，4 end match，5 其它插入/未知指令。
private micro macro_directive_tag(words: [utf8]) -> usize {
    if words.length() >= 2 {
        if words⁅0⁆ == "match" {
            return 1
        }
        if words⁅0⁆ == "end" && words⁅1⁆ == "match" {
            return 4
        }
    }
    if words.length() >= 1 {
        if words⁅0⁆ == "case" {
            return 2
        }
        if words⁅0⁆ == "else" {
            return 3
        }
    }
    return 5
}

private micro macro_node_directive_tag(
    view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    offset: usize
) -> usize {
    match node {
        case Node(kind, text_length, children):
            match kind {
                case MacroInsertionPoint:
                    return macro_directive_tag(macro_directive_words(view, node, offset))
                else:
                    return 0
            }
        else:
            return 0
    }
}

private micro macro_match_variable(
    view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    offset: usize
) -> utf8 {
    let words: [utf8] = macro_directive_words(view, node, offset)
    if words.length() >= 2 {
        return words⁅1⁆
    }
    return ""
}

private micro macro_unquote_label(label: utf8) -> utf8 {
    let length: usize = label.byte_length()
    if length >= 2 {
        let first: u32 = label.byte_at(0) as u32
        let last: u32 = label.byte_at(length - 1) as u32
        if first == 0x22 && last == 0x22 {
            return label.byte_slice(1, length - 2)
        }
    }
    return label
}

private micro macro_case_label(
    view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    offset: usize
) -> utf8 {
    let words: [utf8] = macro_directive_words(view, node, offset)
    if words.length() >= 2 {
        return macro_unquote_label(words⁅1⁆)
    }
    return ""
}

# 只有 CST `MacroInsertionPoint` 上读取 arch/arch_tag 的 match 指令才算读取目标输入；
# 原样字符串或注释里的同文本不生成 MacroInsertionPoint，因此返回 false。
micro valkyrie_macro_uses_target(view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>) -> bool {
    return macro_walk_uses_target(view, view.tree.root, 0)
}

private micro macro_walk_uses_target(
    view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    offset: usize
) -> bool {
    match node {
        case Node(kind, text_length, children):
            match kind {
                case MacroDefinition:
                    # 宏模板体内的指令属于模板内容，不在定义点读取目标。
                    return false
                case MacroInsertionPoint:
                    let tag: usize = macro_node_directive_tag(view, node, offset)
                    if tag == 1 {
                        let variable: utf8 = macro_match_variable(view, node, offset)
                        if variable == "arch" || variable == "arch_tag" {
                            return true
                        }
                    }
                else:
                    ()
            }
            let mut child_offset: usize = offset
            let mut index: usize = 0
            while index < children.length() {
                if macro_walk_uses_target(view, children⁅index⁆, child_offset) {
                    return true
                }
                child_offset = child_offset + syntax_node_length(children⁅index⁆)
                index = index + 1
            }
            return false
        case Poison(text_length, children, reason):
            let mut child_offset: usize = offset
            let mut index: usize = 0
            while index < children.length() {
                if macro_walk_uses_target(view, children⁅index⁆, child_offset) {
                    return true
                }
                child_offset = child_offset + syntax_node_length(children⁅index⁆)
                index = index + 1
            }
            return false
        else:
            return false
    }
}

private micro macro_function_requires_at(
    view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    children: [SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>],
    offset: usize
) -> bool {
    let mut child_offset: usize = offset
    let mut index: usize = 0
    while index < children.length() {
        let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = children⁅index⁆
        match child {
            case Token(token_kind, token_length):
                let text: utf8 = view.source.text.byte_slice(child_offset, token_length)
                if text == "(" {
                    return false
                }
                if text == "@" {
                    return true
                }
            else:
                ()
        }
        child_offset = child_offset + syntax_node_length(child)
        index = index + 1
    }
    return false
}
private micro macro_walk(
    view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    offset: usize,
    serial_base: usize,
    bindings: ArrayList<ValkyrieMacroBinding>,
    references: ArrayList<ValkyrieMacroReference>,
    diagnostics: ArrayList<Diagnostic>
) -> unit {
    match node {
        case Node(kind, text_length, children):
            match kind {
                case MacroDefinition:
                    let mut requires_at: bool = false
                    let mut names: ArrayList<utf8> = ArrayList::new(1)
                    let mut parsed_parameters_list: ArrayList<utf8> = ArrayList::new(0)
                    let mut definition_offset: usize = offset
                    let mut definition_index: usize = 0
                    while definition_index < children.length() {
                        let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = children⁅definition_index⁆
                        match child {
                            case Node(kind, text_length, nested):
                                match kind {
                                    case Function:
                                        macro_read_function(view, nested, definition_offset, names, parsed_parameters_list)
                                        requires_at = macro_function_requires_at(view, nested, definition_offset)
                                    else:
                                        ()
                                }
                            else:
                                ()
                        }
                        definition_offset = definition_offset + syntax_node_length(child)
                        definition_index = definition_index + 1
                    }
                    let name: utf8 = if names.length() > 0 { names⁅0⁆ } else { "" }
                    let parsed_parameters: [utf8] = parsed_parameters_list.to_array()
                    let mut existing: i32 = -1
                    let mut index: usize = 0
                    while index < bindings.length() {
                        if bindings⁅index⁆.name == name {
                            existing = index as i32
                        }
                        index = index + 1
                    }
                    if existing >= 0 {
                        diagnostics.push(Diagnostic {
                            code: "valkyrie.macro.duplicate_definition",
                            severity: Error,
                            message: "duplicate macro definition: " ++ name,
                            span: new_span(offset, offset + text_length),
                            related: bindings⁅existing as usize⁆.definition_span
                        })
                    } else if name.length() > 0 {
                        let mut duplicate_parameter: bool = false
                        let mut left_index: usize = 0
                        while left_index < parsed_parameters.length() {
                            let mut right_index: usize = left_index + 1
                            while right_index < parsed_parameters.length() {
                                if parsed_parameters⁅left_index⁆ == parsed_parameters⁅right_index⁆ {
                                    duplicate_parameter = true
                                }
                                right_index = right_index + 1
                            }
                            left_index = left_index + 1
                        }
                        if duplicate_parameter {
                            diagnostics.push(Diagnostic {
                                code: "valkyrie.macro.duplicate_parameter",
                                severity: Error,
                                message: "duplicate macro parameter in definition: " ++ name,
                                span: new_span(offset, offset + text_length),
                                related: new_span(0, 0)
                            })
                        }
                        bindings.push(ValkyrieMacroBinding {
                            name: name,
                            parameters: parsed_parameters,
                            definition_span: new_span(offset, offset + text_length),
                            requires_at: requires_at,
                            binding_serial: serial_base + bindings.length()
                        })
                    }
                case MacroCall:
                    let mut call_names: ArrayList<utf8> = ArrayList::new(1)
                    macro_read_call(view, children, offset, call_names)
                    let mut call_name: utf8 = ""
                    if call_names.length() > 0 {
                        call_name = call_names⁅0⁆
                    }
                    references.push(ValkyrieMacroReference { name: call_name, span: new_span(offset, offset + text_length) })
                case MacroInsertionPoint:
                    # 指令由结构化渲染层在所在容器按 match/case/else/end 配对处理，不在定义模板内报错。
                else:
                    ()
            }
            let mut child_offset: usize = offset
            let mut index: usize = 0
            while index < children.length() {
                macro_walk(view, children⁅index⁆, child_offset, serial_base, bindings, references, diagnostics)
                child_offset = child_offset + syntax_node_length(children⁅index⁆)
                index = index + 1
            }
        case Token(kind, text_length):
            ()
        case Missing(text_length, reason):
            ()
        case Poison(text_length, children, reason):
            let mut child_offset: usize = offset
            let mut index: usize = 0
            while index < children.length() {
                macro_walk(view, children⁅index⁆, child_offset, serial_base, bindings, references, diagnostics)
                child_offset = child_offset + syntax_node_length(children⁅index⁆)
                index = index + 1
            }
    }
}



# 计算 `case_indices[k]` 分支内容的结束子项下标（下一个顶层 case/else 或 end match）。
private micro macro_branch_end_after(
    case_indices: [usize],
    k: usize,
    else_index: i32,
    end_match_index: usize
) -> usize {
    if k + 1 < case_indices.length() {
        return case_indices⁅k + 1⁆
    }
    if else_index >= 0 {
        return else_index as usize
    }
    return end_match_index
}

private micro macro_child_offsets(
    children: [SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>],
    start_offset: usize
) -> [usize] {
    let mut offsets: ArrayList<usize> = ArrayList::new(children.length())
    let mut current: usize = start_offset
    let mut index: usize = 0
    while index < children.length() {
        offsets.push(current)
        current = current + syntax_node_length(children⁅index⁆)
        index = index + 1
    }
    return offsets.to_array()
}

# 结构化递归渲染 [from_index, to_index) 子项区间：输出删除已求值宏控制壳后的原文文本，
# 同时对未配对的 case/else/end 与无匹配引用的插入发出精确字节 span 诊断。
private micro macro_render_range(
    view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    children: [SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>],
    offsets: [usize],
    from_index: usize,
    to_index: usize,
    target_arch: Option<utf8>,
    diagnostics: ArrayList<Diagnostic>,
    replacements: ArrayList<ValkyrieMacroFragmentReplacement>
) -> utf8 {
    let mut tags: ArrayList<usize> = ArrayList::new(children.length())
    let mut t_index: usize = 0
    while t_index < children.length() {
        tags.push(macro_node_directive_tag(view, children⁅t_index⁆, offsets⁅t_index⁆))
        t_index = t_index + 1
    }

    let mut out: utf8 = ""
    let mut index: usize = from_index
    while index < to_index {
        let child: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = children⁅index⁆
        let c_start: usize = offsets⁅index⁆
        let c_len: usize = syntax_node_length(child)
        let tag: usize = tags⁅index⁆
        if tag == 0 {
            match child {
                case Node(kind, text_length, nested):
                    match kind {
                        case MacroDefinition:
                            # 宏定义体是模板声明本身，保留原文交由正常声明收集与后续捕获规则处理。
                            out = out ++ view.source.text.byte_slice(c_start, c_len)
                        else:
                            let sub_offsets: [usize] = macro_child_offsets(nested, c_start)
                            let mut inner_sub_fragments: ArrayList<ValkyrieMacroFragmentReplacement> = ArrayList::new(0)
                            out = out ++ macro_render_range(view, nested, sub_offsets, 0, nested.length(), target_arch, diagnostics, inner_sub_fragments)
                    }
                case Token(token_kind, token_length):
                    out = out ++ view.source.text.byte_slice(c_start, token_length)
                case Poison(p_length, p_children, p_reason):
                    let p_offsets: [usize] = macro_child_offsets(p_children, c_start)
                    out = out ++ macro_render_range(view, p_children, p_offsets, 0, p_children.length(), target_arch, diagnostics, replacements)
                else:
                    ()
            }
            index = index + 1
        } else if tag == 1 {
            # match 壳：按深度配对找到对应 end match；嵌套 match 的 case/end 不被外层误配。
            let mut rel_depth: usize = 0
            let mut end_index: i32 = -1
            let mut else_index: i32 = -1
            let mut case_indices_list: ArrayList<usize> = ArrayList::new(0)
            let mut case_labels_list: ArrayList<utf8> = ArrayList::new(0)
            let mut scan: usize = index + 1
            while scan < to_index {
                let scan_tag: usize = tags⁅scan⁆
                if scan_tag == 1 {
                    rel_depth = rel_depth + 1
                } else if scan_tag == 4 {
                    if rel_depth == 0 {
                        end_index = scan as i32
                        scan = to_index
                    } else {
                        rel_depth = rel_depth - 1
                    }
                } else if rel_depth == 0 && scan_tag == 2 {
                    case_indices_list.push(scan)
                    case_labels_list.push(macro_case_label(view, children⁅scan⁆, offsets⁅scan⁆))
                } else if rel_depth == 0 && scan_tag == 3 && else_index < 0 {
                    else_index = scan as i32
                }
                if end_index < 0 {
                    scan = scan + 1
                }
            }
            let match_span: Span = new_span(c_start, c_start + c_len)
            let variable: utf8 = macro_match_variable(view, child, c_start)
            if end_index < 0 {
                diagnostics.push(Diagnostic {
                    code: "valkyrie.macro.unclosed_match",
                    severity: Error,
                    message: "macro match directive has no matching end match",
                    span: match_span,
                    related: new_span(0, 0)
                })
                index = index + 1
            } else if variable != "arch" && variable != "arch_tag" {
                diagnostics.push(Diagnostic {
                    code: "valkyrie.macro.unknown_target_input",
                    severity: Error,
                    message: "macro match input is not the formal target arch input: " ++ variable,
                    span: match_span,
                    related: new_span(0, 0)
                })
                index = (end_index as usize) + 1
            } else if target_arch.is_none() {
                diagnostics.push(Diagnostic {
                    code: "valkyrie.macro.missing_target",
                    severity: Error,
                    message: "macro match on arch requires a Session-provided target arch",
                    span: match_span,
                    related: new_span(0, 0)
                })
                index = (end_index as usize) + 1
            } else {
                let end_idx: usize = end_index as usize
                let case_indices: [usize] = case_indices_list.to_array()
                let case_labels: [utf8] = case_labels_list.to_array()
                let arch_value: utf8 = target_arch.unwrap()
                let mut branch_from: usize = 0
                let mut branch_to: usize = 0
                let mut branch_found: bool = false
                let mut k: usize = 0
                while k < case_labels.length() {
                    if !branch_found && case_labels⁅k⁆ == arch_value {
                        branch_from = case_indices⁅k⁆ + 1
                        branch_to = macro_branch_end_after(case_indices, k, else_index, end_idx)
                        branch_found = true
                    }
                    k = k + 1
                }
                if !branch_found && else_index >= 0 {
                    branch_from = (else_index as usize) + 1
                    branch_to = end_idx
                    branch_found = true
                }
                let shell_end: usize = offsets⁅end_idx⁆ + syntax_node_length(children⁅end_idx⁆)
                if !branch_found {
                    diagnostics.push(Diagnostic {
                        code: "valkyrie.macro.no_matching_branch",
                        severity: Error,
                        message: "macro match has no matching case and no else branch for arch: " ++ arch_value,
                        span: match_span,
                        related: new_span(0, 0)
                    })
                } else {
                    let mut inner_nested_fragments: ArrayList<ValkyrieMacroFragmentReplacement> = ArrayList::new(0)
                    let branch_text: utf8 = macro_render_range(view, children, offsets, branch_from, branch_to, target_arch, diagnostics, inner_nested_fragments)
                    replacements.push(ValkyrieMacroFragmentReplacement {
                        span: new_span(c_start, shell_end),
                        replacement: branch_text,
                        related_definition: match_span,
                        binding_id: 0
                    })
                    out = out ++ branch_text
                }
                index = end_idx + 1
            }
        } else if tag == 2 || tag == 3 || tag == 4 {
            # 未处于匹配壳配对的 case/else/end match：阶段错位/无匹配引用。
            diagnostics.push(Diagnostic {
                code: "valkyrie.macro.unmatched_directive",
                severity: Error,
                message: "macro branch directive without a matching enclosing match",
                span: new_span(c_start, c_start + c_len),
                related: new_span(0, 0)
            })
            index = index + 1
        } else {
            # tag 5：引用外的裸插入/未定义指令（unquote 无匹配 quote 深度 -> 拒绝且无残留）。
            diagnostics.push(Diagnostic {
                code: "valkyrie.macro.unmatched_unquote",
                severity: Error,
                message: "macro insertion point has no matching enclosing quote template",
                span: new_span(c_start, c_start + c_len),
                related: new_span(0, 0)
            })
            index = index + 1
        }
    }
    return out
}

class ValkyrieMacroExpander {
    _expansion_counter: usize
    _fresh_binding_counter: usize
}

imply ValkyrieMacroExpander {
    micro new() -> Self {
        return ValkyrieMacroExpander { _expansion_counter: 0, _fresh_binding_counter: 0 }
    }

    micro fresh_binding_identity(mut self) -> usize {
        self._fresh_binding_counter = self._fresh_binding_counter + 1
        return self._fresh_binding_counter
    }

    micro next_expansion_serial(mut self) -> usize {
        self._expansion_counter = self._expansion_counter + 1
        return self._expansion_counter
    }

    micro expand(mut self, view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>, target_arch: Option<utf8>) -> ValkyrieMacroExpansion {
        let expansion_serial: usize = self.next_expansion_serial()
        let serial_base: usize = expansion_serial * 65537
        let mut bindings: ArrayList<ValkyrieMacroBinding> = ArrayList::new(0)
        let mut references: ArrayList<ValkyrieMacroReference> = ArrayList::new(0)
        let mut diagnostics: ArrayList<Diagnostic> = ArrayList::new(0)
        macro_walk(view, view.tree.root, 0, serial_base, bindings, references, diagnostics)

        let binding_array: [ValkyrieMacroBinding] = bindings.to_array()
        let reference_array: [ValkyrieMacroReference] = references.to_array()
        let mut reference_bindings: ArrayList<ValkyrieMacroReferenceBinding> = ArrayList::new(reference_array.length())
        let mut ref_index: usize = 0
        while ref_index < reference_array.length() {
            let reference: ValkyrieMacroReference = reference_array⁅ref_index⁆
            let mut found: bool = false
            let mut found_span: Span = new_span(0, 0)
            let mut binding_index: usize = 0
            while binding_index < binding_array.length() {
                if binding_array⁅binding_index⁆.name == reference.name {
                    found = true
                    found_span = binding_array⁅binding_index⁆.definition_span
                }
                binding_index = binding_index + 1
            }
            let fresh_id: usize = self.fresh_binding_identity()
            if !found {
                diagnostics.push(Diagnostic {
                    code: "valkyrie.macro.undefined",
                    severity: Error,
                    message: "undefined macro: " ++ reference.name,
                    span: reference.span,
                    related: new_span(0, 0)
                })
            } else {
                reference_bindings.push(ValkyrieMacroReferenceBinding {
                    reference_span: reference.span,
                    definition_span: found_span,
                    binding_id: fresh_id
                })
                # 函数式用户宏体尚未接入 Stage-n AST 求值器：给精确具体原因码，不再一刀切 unexpanded。
                diagnostics.push(Diagnostic {
                    code: "valkyrie.macro.body_stage_eval_required",
                    severity: Error,
                    message: "bound macro body stage evaluation is not available in this expander: " ++ reference.name,
                    span: reference.span,
                    related: found_span
                })
            }
            ref_index = ref_index + 1
        }

        let root_node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = view.tree.root
        let mut replacements: ArrayList<ValkyrieMacroFragmentReplacement> = ArrayList::new(0)
        let expanded_text: utf8 = macro_render_root_once(view, root_node, target_arch, diagnostics, replacements)
        let reads_target: bool = valkyrie_macro_uses_target(view)
        let mut read_options_list: ArrayList<utf8> = ArrayList::new(0)
        if reads_target {
            read_options_list.push(valkyrie_macro_target_option_key())
        }
        let unchanged: bool = expanded_text == view.source.text
        return ValkyrieMacroExpansion {
            bindings: binding_array,
            references: reference_array,
            diagnostics: diagnostics.to_array(),
            reference_bindings: reference_bindings.to_array(),
            replacements: replacements.to_array(),
            expanded_text: expanded_text,
            source_changed: !unchanged,
            reads_target: reads_target,
            read_options: read_options_list.to_array(),
            expansion_serial: expansion_serial,
            residual_insertions: 0
        }
    }
}

# 顶层渲染一次完成：返回删除已求值控制壳后的文本，且 replacements 只收顶层非重叠片段。
private micro macro_render_root_once(
    view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    root_node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    target_arch: Option<utf8>,
    diagnostics: ArrayList<Diagnostic>,
    replacements: ArrayList<ValkyrieMacroFragmentReplacement>
) -> utf8 {
    match root_node {
        case Node(kind, text_length, children):
            let offsets: [usize] = macro_child_offsets(children, 0)
            return macro_render_range(view, children, offsets, 0, children.length(), target_arch, diagnostics, replacements)
        case Token(token_kind, token_length):
            return view.source.text.byte_slice(0, token_length)
        case Poison(p_length, p_children, p_reason):
            let offsets: [usize] = macro_child_offsets(p_children, 0)
            return macro_render_range(view, p_children, offsets, 0, p_children.length(), target_arch, diagnostics, replacements)
        else:
            return view.source.text
    }
}

micro valkyrie_macro_expand_for_target(
    view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    target_arch: Option<utf8>
) -> ValkyrieMacroExpansion {
    let mut expander: ValkyrieMacroExpander = ValkyrieMacroExpander::new()
    return expander.expand(view, target_arch)
}

# 兼容原有无目标参数入口：非目标类引用照常收集，涉及 `match arch` 时给出精确 missing_target 诊断。
micro valkyrie_macro_expand(view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>) -> ValkyrieMacroExpansion {
    return valkyrie_macro_expand_for_target(view, None)
}
