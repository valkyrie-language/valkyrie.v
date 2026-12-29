namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.collection::{ArrayList};

# 类型语法解析：类型位置与表达式共用模块级索引表机制，产出结构化节点而非拼接文本。
# 递归下降覆盖 路径 / 泛型应用 / 指针（◇ ◆）/ 引用（& &mut）/ 函数签名 / 数组 / 元组 / 可选。
# token 边界即语法边界：相邻两个类型 token（如 `i 64`）不会被合并成一个类型名，
# 第二个 token 留给调用方的分隔符检查报结构化解析错误。
# 显示文本只由节点渲染产生，供尚未迁移到节点消费的历史路径读取；语义决策以节点为准。

imply ValkyrieParser {
    micro push_type_syntax(mut self, kind: ValkyrieTypeSyntaxKind, start: usize, stop: usize) -> i32 {
        self._type_syntaxes.push(ValkyrieTypeSyntax {
            kind: kind,
            span: ValkyrieSpan { start: start, stop: stop }
        })
        return self._type_syntaxes.length() as i32 - 1
    }

    # 解析一个完整类型标注：返回规范显示文本与类型语法节点下标（-1 表示未消费任何类型 token）。
    micro parse_type_annotation(mut self, stop_on_newline: bool) -> ValkyrieTypeAnnotation {
        if self.at_end() {
            return ValkyrieTypeAnnotation { text: "", syntax: -1 }
        }
        let start: usize = self.current().span.start
        let node: i32 = self.parse_type_syntax(stop_on_newline, true)
        if self._failed {
            return ValkyrieTypeAnnotation { text: "", syntax: -1 }
        }
        if node < 0 {
            return ValkyrieTypeAnnotation { text: "", syntax: -1 }
        }
        return ValkyrieTypeAnnotation { text: self.render_type_syntax(node), syntax: node }
    }

    # 顶层入口。`top` 为真时应用换行停止规则；嵌套层内分隔符由结构本身决定。
    micro parse_type_syntax(mut self, stop_on_newline: bool, top: bool) -> i32 {
        let start: usize = self.current().span.start
        let node: i32 = self.parse_type_primary(top)
        if node < 0 {
            return -1
        }
        let mut current: i32 = node
        while !self._failed && !self.at_end() {
            if top && stop_on_newline && self.current().line > self.previous_line() {
                # 顶层换行后不再续接类型 token；由调用方决定后续分隔符是否合法。
                break
            }
            let tok: ValkyrieToken = self.current()
            if valkyrie_token_is_symbol(tok) && valkyrie_token_text(tok) == "?" {
                self.advance()
                current = self.push_type_syntax(TyOptional { inner: current }, start, tok.span.stop)
                continue
            }
            break
        }
        return current
    }

    # 指针前缀 + 主体。`◇` 只读、`◆` 可写，可叠加（`◆◇i64`）。
    micro parse_type_primary(mut self, top: bool) -> i32 {
        if self.at_end() {
            return -1
        }
        let tok: ValkyrieToken = self.current()
        if valkyrie_token_is_symbol(tok) && (valkyrie_token_text(tok) == "◇" || valkyrie_token_text(tok) == "◆") {
            self.advance()
            let pointee: i32 = self.parse_type_primary(false)
            if pointee < 0 {
                if !self._failed {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.path", [])
                    self._builder.missing_leaf("valkyrie.parse.path")
                }
                return -1
            }
            return self.push_type_syntax(
                TyPointer { writable: valkyrie_token_text(tok) == "◆", pointee: pointee },
                tok.span.start,
                self.previous_stop())
        }
        if valkyrie_token_is_symbol(tok) && valkyrie_token_text(tok) == "&" {
            self.advance()
            let mut is_mut: bool = false
            if self.is_word("mut") {
                is_mut = true
                self.advance()
            }
            let target: i32 = self.parse_type_primary(false)
            if target < 0 {
                if !self._failed {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.path", [])
                    self._builder.missing_leaf("valkyrie.parse.path")
                }
                return -1
            }
            return self.push_type_syntax(
                TyReference { mutable: is_mut, target: target },
                tok.span.start,
                self.previous_stop())
        }
        if valkyrie_token_is_symbol(tok) && valkyrie_token_text(tok) == "(" {
            return self.parse_tuple_or_unit_type()
        }
        if valkyrie_token_is_symbol(tok) && valkyrie_token_text(tok) == "[" {
            self.advance()
            let element: i32 = self.parse_type_syntax(false, false)
            if element < 0 {
                if !self._failed {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.path", [])
                    self._builder.missing_leaf("valkyrie.parse.path")
                }
                return -1
            }
            if !self.expect_symbol("]", "valkyrie.parse.array_close") {
                return -1
            }
            return self.push_type_syntax(TyArray { element: element }, tok.span.start, self.previous_stop())
        }
        if valkyrie_token_is_identifier(tok)
            && (valkyrie_token_text(tok) == "micro" || valkyrie_token_text(tok) == "mezzo" || valkyrie_token_text(tok) == "macro" || valkyrie_token_text(tok) == "fn") {
            return self.parse_function_type()
        }
        if valkyrie_token_is_identifier(tok) {
            return self.parse_named_type()
        }
        return -1
    }

    # 点分/双冒号路径名；紧邻的 `<` 视为泛型实参列表。
    micro parse_named_type(mut self) -> i32 {
        let start_tok: ValkyrieToken = self.current()
        self._builder.begin_node(TypeName)
        let mut path: utf8 = valkyrie_token_text(start_tok)
        self.advance()
        while !self._failed && !self.at_end() {
            let tok: ValkyrieToken = self.current()
            if !valkyrie_token_is_symbol(tok) {
                break
            }
            if valkyrie_token_text(tok) != "." && valkyrie_token_text(tok) != "::" {
                break
            }
            if tok.line > self.previous_line() {
                break
            }
            let next: ValkyrieToken = self.peek_at(1)
            if !valkyrie_token_is_identifier(next) {
                break
            }
            self.advance()
            path = path ++ "." ++ valkyrie_token_text(next)
            self.advance()
        }
        let mut previous_stop: usize = self.previous_stop()
        if !self.at_end() {
            let open: ValkyrieToken = self.current()
            if valkyrie_token_is_symbol(open) && (valkyrie_token_text(open) == "<" || valkyrie_token_text(open) == "⟨") && open.span.start == previous_stop {
                let arguments: [i32] = self.parse_type_arguments()
                if self._failed {
                    self._builder.finish_node()
                    return -1
                }
                self._builder.finish_node()
                return self.push_type_syntax(
                    TyApply { base: path, arguments: arguments },
                    start_tok.span.start,
                    self.previous_stop())
            }
        }
        self._builder.finish_node()
        return self.push_type_syntax(TyNamed { path: path }, start_tok.span.start, previous_stop)
    }

    micro parse_type_arguments(mut self) -> [i32] {
        let close_text: utf8 = if valkyrie_token_text(self.current()) == "<" { ">" } else { "⟩" }
        self.advance()
        let mut arguments: ArrayList<i32> = ArrayList::new(2)
        while !self._failed && !self.at_end() {
            let arg: i32 = self.parse_type_syntax(false, false)
            if arg < 0 {
                if !self._failed {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.path", [])
                    self._builder.missing_leaf("valkyrie.parse.path")
                }
                return []
            }
            arguments.push(arg)
            if self.consume_symbol(close_text) { return arguments.to_array() }
            if !self.consume_symbol(",") { break }
        }
        if !self._failed {
            self.fail_with_arguments(self.current(), "valkyrie.parse.generic_separator", [])
            self._builder.missing_leaf("valkyrie.parse.generic_separator")
        }
        return []
    }

    # `()` 为单位类型；`(T)` 与 `(T,)` 为单元素元组；`(A, B)` 为多元元组。
    micro parse_tuple_or_unit_type(mut self) -> i32 {
        let open: ValkyrieToken = self.current()
        self.advance()
        let mut elements: ArrayList<i32> = ArrayList::new(2)
        if self.consume_symbol(")") {
            return self.push_type_syntax(TyUnit, open.span.start, self.previous_stop())
        }
        let mut running: bool = true
        while running && !self._failed && !self.at_end() {
            let element: i32 = self.parse_type_syntax(false, false)
            if element < 0 {
                if !self._failed {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.path", [])
                    self._builder.missing_leaf("valkyrie.parse.path")
                }
                return -1
            }
            elements.push(element)
            if self.consume_symbol(",") {
                if self.is_symbol(")") {
                    self.advance()
                    running = false
                    continue
                }
                continue
            }
            if self.expect_symbol(")", "valkyrie.parse.paren_close") {
                running = false
                continue
            }
            return -1
        }
        if self._failed {
            return -1
        }
        return self.push_type_syntax(
            TyTuple { elements: elements.to_array() },
            open.span.start,
            self.previous_stop())
    }

    # `micro(A, B)->R`：参数列表 + 可选返回；返回类型右结合，嵌套签名天然由节点表示。
    micro parse_function_type(mut self) -> i32 {
        let kw: ValkyrieToken = self.current()
        self.advance()
        if !self.expect_symbol("(", "valkyrie.parse.function_param_open") {
            return -1
        }
        let mut parameters: ArrayList<i32> = ArrayList::new(2)
        let mut writable: ArrayList<bool> = ArrayList::new(2)
        if !self.is_symbol(")") {
            let mut running: bool = true
            while running && !self._failed && !self.at_end() {
                let permission: bool = self.is_word("mut")
                writable.push(permission)
                if permission { self.advance() }
                let param: i32 = self.parse_type_syntax(false, false)
                if param < 0 {
                    if !self._failed {
                        self.fail_with_arguments(self.current(), "valkyrie.parse.path", [])
                        self._builder.missing_leaf("valkyrie.parse.path")
                    }
                    return -1
                }
                parameters.push(param)
                if self.consume_symbol(",") {
                    continue
                }
                if self.is_symbol(")") {
                    running = false
                    continue
                }
                self.fail_with_arguments(self.current(), "valkyrie.parse.function_param_separator", [])
                return -1
            }
        }
        if !self.expect_symbol(")", "valkyrie.parse.function_param_close") {
            return -1
        }
        let mut returns: i32 = -1
        if self.consume_symbol("->") {
            returns = self.parse_type_syntax(false, false)
            if returns < 0 && !self._failed {
                self.fail_with_arguments(self.current(), "valkyrie.parse.function_return_type", [])
                self._builder.missing_leaf("valkyrie.parse.function_return_type")
                return -1
            }
        }
        return self.push_type_syntax(
            TyFunction { keyword: valkyrie_token_text(kw), parameters: parameters.to_array(), writable: writable.to_array(), returns: returns },
            kw.span.start,
            self.previous_stop())
    }

    # 规范显示文本：仅服务诊断与尚未迁移到节点消费的历史路径。
    micro render_type_syntax(self, node: i32) -> utf8 {
        if node < 0 || node as usize >= self._type_syntaxes.length() {
            return ""
        }
        let item: ValkyrieTypeSyntax = self._type_syntaxes⁅node as usize⁆
        match item.kind {
            case TyNamed { path }:
                return path
            case TyApply { base, arguments }:
                let mut result: utf8 = base ++ "<"
                let mut index: usize = 0
                while index < arguments.length() {
                    if index > 0 {
                        result = result ++ ","
                    }
                    result = result ++ self.render_type_syntax(arguments⁅index⁆)
                    index = index + 1
                }
                return result ++ ">"
            case TyPointer { writable, pointee }:
                let prefix: utf8 = if writable { "◆" } else { "◇" }
                return prefix ++ self.render_type_syntax(pointee)
            case TyReference { mutable, target }:
                if mutable {
                    return "&mut" ++ self.render_type_syntax(target)
                }
                return "&" ++ self.render_type_syntax(target)
            case TyFunction { keyword, parameters, writable, returns }:
                let mut result: utf8 = keyword ++ "("
                let mut index: usize = 0
                while index < parameters.length() {
                    if index > 0 {
                        result = result ++ ","
                    }
                    if writable⁅index⁆ { result = result ++ "mut " }
                    result = result ++ self.render_type_syntax(parameters⁅index⁆)
                    index = index + 1
                }
                result = result ++ ")"
                if returns >= 0 {
                    result = result ++ "->" ++ self.render_type_syntax(returns)
                }
                return result
            case TyArray { element }:
                return "[" ++ self.render_type_syntax(element) ++ "]"
            case TyTuple { elements }:
                if elements.length() == 0 {
                    return "unit"
                }
                let mut result: utf8 = "("
                let mut index: usize = 0
                while index < elements.length() {
                    if index > 0 {
                        result = result ++ ","
                    }
                    result = result ++ self.render_type_syntax(elements⁅index⁆)
                    index = index + 1
                }
                result = result ++ ")"
                if elements.length() == 1 {
                    return result.slice(0, result.length() - 1) ++ ",)"
                }
                return result
            case TyUnit:
                return "unit"
            case TyOptional { inner }:
                return self.render_type_syntax(inner) ++ "?"
            case TyInfer:
                return ""
            case TySyntaxError:
                return ""
            else:
                return ""
        }
    }
}
