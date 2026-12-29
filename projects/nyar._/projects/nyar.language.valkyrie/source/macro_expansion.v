namespace nyar.language.valkyrie;

using std.collection.{ArrayList};
using std.diagnostic.{Diagnostic, Error, Span, new_span};
using std.data.text.{SyntaxNode, SyntaxTreeView, syntax_node_length};
using std.data.text.valkyrie.{ValkyrieSyntaxKind, ValkyrieTokenKind};

# Valkyrie 卫生宏绑定与展开检查：从 CST 视图读取宏定义/调用/插入点，
# 建立词法绑定表并报告重复定义与未解析调用；不预改写源码字符串。

structure ValkyrieMacroBinding {
    name: utf8
    parameters: [utf8]
    definition_span: Span
}

structure ValkyrieMacroReference {
    name: utf8
    span: Span
}

structure ValkyrieMacroExpansion {
    bindings: [ValkyrieMacroBinding]
    references: [ValkyrieMacroReference]
    diagnostics: [Diagnostic]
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

private micro macro_walk(
    view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>,
    offset: usize,
    bindings: ArrayList<ValkyrieMacroBinding>,
    references: ArrayList<ValkyrieMacroReference>,
    diagnostics: ArrayList<Diagnostic>
) -> unit {
    match node {
        case Node(kind, text_length, children):
            match kind {
                case MacroDefinition:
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
                            message: "duplicate macro definition: " + name,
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
                                message: "duplicate macro parameter in definition: " + name,
                                span: new_span(offset, offset + text_length),
                                related: new_span(0, 0)
                            })
                        }
                        bindings.push(ValkyrieMacroBinding {
                            name: name,
                            parameters: parsed_parameters,
                            definition_span: new_span(offset, offset + text_length)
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
                    diagnostics.push(Diagnostic {
                        code: "valkyrie.macro.insertion_unexpanded",
                        severity: Error,
                        message: "macro insertion point requires hygienic expansion before semantic analysis",
                        span: new_span(offset, offset + text_length),
                        related: new_span(0, 0)
                    })
                else:
                    ()
            }
            let mut child_offset: usize = offset
            let mut index: usize = 0
            while index < children.length() {
                macro_walk(view, children⁅index⁆, child_offset, bindings, references, diagnostics)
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
                macro_walk(view, children⁅index⁆, child_offset, bindings, references, diagnostics)
                child_offset = child_offset + syntax_node_length(children⁅index⁆)
                index = index + 1
            }
    }
}

micro valkyrie_macro_expand(view: SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>) -> ValkyrieMacroExpansion {
    let mut bindings: ArrayList<ValkyrieMacroBinding> = ArrayList::new(0)
    let mut references: ArrayList<ValkyrieMacroReference> = ArrayList::new(0)
    let mut diagnostics: ArrayList<Diagnostic> = ArrayList::new(0)
    macro_walk(view, view.tree.root, 0, bindings, references, diagnostics)
    let mut ref_index: usize = 0
    while ref_index < references.length() {
        let reference: ValkyrieMacroReference = references⁅ref_index⁆
        let mut found: bool = false
        let mut binding_index: usize = 0
        while binding_index < bindings.length() {
            if bindings⁅binding_index⁆.name == reference.name {
                found = true
                break
            }
            binding_index = binding_index + 1
        }
        if !found {
            diagnostics.push(Diagnostic {
                code: "valkyrie.macro.undefined",
                severity: Error,
                message: "undefined macro: " + reference.name,
                span: reference.span,
                related: new_span(0, 0)
            })
        } else {
            diagnostics.push(Diagnostic {
                code: "valkyrie.macro.unexpanded",
                severity: Error,
                message: "macro call requires hygienic expansion before semantic analysis: " + reference.name,
                span: reference.span,
                related: new_span(0, 0)
            })
        }
        ref_index = ref_index + 1
    }
    return ValkyrieMacroExpansion {
        bindings: bindings.to_array(),
        references: references.to_array(),
        diagnostics: diagnostics.to_array()
    }
}