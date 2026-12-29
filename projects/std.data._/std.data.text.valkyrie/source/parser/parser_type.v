namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.collection::{ArrayList};

# 类型语法解析：只发 CST 事件（TypeName/TypeApply/TypePointer/... 节点），不构造 AST。
# 递归下降覆盖 路径 / 泛型应用 / 指针（◇ ◆）/ 引用（& &mut）/ 函数签名 / 数组 / 元组 / 可选。
# token 边界即语法边界：相邻两个类型 token（如 `i 64`）不会被合并成一个类型名，
# 第二个 token 留给调用方的分隔符检查报结构化解析错误。

imply ValkyrieParser {
    # 解析一个完整类型标注；返回是否消费了类型 token。节点直接挂入当前父帧。
    micro parse_type_annotation(mut self, stop_on_newline: bool) -> bool {
        if self.at_end() {
            return false
        }
        let before: usize = self._cursor
        if !self.parse_type_syntax(stop_on_newline, true) {
            return false
        }
        if self._failed {
            return false
        }
        return self._cursor > before
    }

    # 顶层入口。`top` 为真时应用换行停止规则；嵌套层内分隔符由结构本身决定。
    micro parse_type_syntax(mut self, stop_on_newline: bool, top: bool) -> bool {
        if !self.parse_type_primary(top) {
            return false
        }
        let mut running: bool = true
        while running && !self._failed && !self.at_end() {
            if top && stop_on_newline && self.current().line > self.previous_line() {
                # 顶层换行后不再续接类型 token；由调用方决定后续分隔符是否合法。
                break
            }
            let tok: ValkyrieToken = self.current()
            if valkyrie_token_is_symbol(tok) && valkyrie_token_text(tok) == "?" {
                self.wrap_node(TypeOptional)
                self.advance()
                continue
            }
            running = false
        }
        return true
    }

    # 指针前缀 + 主体。`◇` 只读、`◆` 可写，可叠加（`◆◇i64`）。
    micro parse_type_primary(mut self, top: bool) -> bool {
        if self.at_end() {
            return false
        }
        let tok: ValkyrieToken = self.current()
        if valkyrie_token_is_symbol(tok) && (valkyrie_token_text(tok) == "◇" || valkyrie_token_text(tok) == "◆") {
            self._builder.begin_node(TypePointer)
            self.advance()
            if !self.parse_type_primary(false) {
                if !self._failed {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.path", [])
                    self._builder.missing_leaf("valkyrie.parse.path")
                }
                return false
            }
            self._builder.finish_node()
            return true
        }
        if valkyrie_token_is_symbol(tok) && valkyrie_token_text(tok) == "&" {
            self._builder.begin_node(TypeReference)
            self.advance()
            if self.is_word("mut") {
                self.advance()
            }
            if !self.parse_type_primary(false) {
                if !self._failed {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.path", [])
                    self._builder.missing_leaf("valkyrie.parse.path")
                }
                return false
            }
            self._builder.finish_node()
            return true
        }
        if valkyrie_token_is_symbol(tok) && valkyrie_token_text(tok) == "(" {
            return self.parse_tuple_or_unit_type()
        }
        if valkyrie_token_is_symbol(tok) && valkyrie_token_text(tok) == "[" {
            self._builder.begin_node(TypeArray)
            self.advance()
            if !self.parse_type_syntax(false, false) {
                if !self._failed {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.path", [])
                    self._builder.missing_leaf("valkyrie.parse.path")
                }
                return false
            }
            if !self.expect_symbol("]", "valkyrie.parse.array_close") {
                return false
            }
            self._builder.finish_node()
            return true
        }
        if valkyrie_token_is_identifier(tok)
            && (valkyrie_token_text(tok) == "micro" || valkyrie_token_text(tok) == "mezzo" || valkyrie_token_text(tok) == "macro" || valkyrie_token_text(tok) == "fn") {
            return self.parse_function_type()
        }
        if valkyrie_token_is_identifier(tok) {
            return self.parse_named_type()
        }
        return false
    }

    # 点分/双冒号路径名；紧邻的 `<` 视为泛型实参列表。
    micro parse_named_type(mut self) -> bool {
        self._builder.begin_node(TypeName)
        self.advance()
        let mut running: bool = true
        while running && !self._failed && !self.at_end() {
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
            self.advance()
        }
        let previous_stop: usize = self.previous_stop()
        let is_apply: bool = !self.at_end()
            && valkyrie_token_is_symbol(self.current())
            && (valkyrie_token_text(self.current()) == "<" || valkyrie_token_text(self.current()) == "⟨")
            && self.current().span.start == previous_stop
        self._builder.finish_node()
        if is_apply {
            self.wrap_node(TypeApply)
            if !self.parse_type_arguments() {
                return false
            }
            self._builder.finish_node()
            return true
        }
        return true
    }

    # 泛型实参列表：产出 TypeArguments 节点。
    micro parse_type_arguments(mut self) -> bool {
        self._builder.begin_node(TypeArguments)
        let close_text: utf8 = if valkyrie_token_text(self.current()) == "<" { ">" } else { "⟩" }
        self.advance()
        let mut closed: bool = false
        while !self._failed && !self.at_end() {
            if !self.parse_type_syntax(false, false) {
                if !self._failed {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.path", [])
                    self._builder.missing_leaf("valkyrie.parse.path")
                }
                return false
            }
            if self.consume_symbol(close_text) {
                closed = true
                break
            }
            if !self.consume_symbol(",") { break }
        }
        if !closed {
            if !self._failed {
                self.fail_with_arguments(self.current(), "valkyrie.parse.generic_separator", [])
                self._builder.missing_leaf("valkyrie.parse.generic_separator")
            }
            return false
        }
        self._builder.finish_node()
        return true
    }

    # `()` 为单位类型；`(T)` 与 `(T,)` 为单元素元组；`(A, B)` 为多元元组。
    micro parse_tuple_or_unit_type(mut self) -> bool {
        if self.is_symbol_at(1, ")") {
            self._builder.begin_node(TypeUnit)
            self.advance()
            self.advance()
            self._builder.finish_node()
            return true
        }
        self._builder.begin_node(TypeTuple)
        self.advance()
        let mut running: bool = true
        while running && !self._failed && !self.at_end() {
            if !self.parse_type_syntax(false, false) {
                if !self._failed {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.path", [])
                    self._builder.missing_leaf("valkyrie.parse.path")
                }
                return false
            }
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
            return false
        }
        if self._failed {
            return false
        }
        self._builder.finish_node()
        return true
    }

    # `micro(A, B)->R`：参数列表 + 可选返回；返回类型右结合，嵌套签名天然由节点表示。
    micro parse_function_type(mut self) -> bool {
        self._builder.begin_node(TypeFunction)
        self.advance()
        if !self.expect_symbol("(", "valkyrie.parse.function_param_open") {
            return false
        }
        if !self.is_symbol(")") {
            let mut running: bool = true
            while running && !self._failed && !self.at_end() {
                self._builder.begin_node(TypeFunctionParameter)
                if self.is_word("mut") {
                    self.advance()
                }
                if !self.parse_type_syntax(false, false) {
                    if !self._failed {
                        self.fail_with_arguments(self.current(), "valkyrie.parse.path", [])
                        self._builder.missing_leaf("valkyrie.parse.path")
                    }
                    return false
                }
                self._builder.finish_node()
                if self.consume_symbol(",") {
                    continue
                }
                if self.is_symbol(")") {
                    running = false
                    continue
                }
                self.fail_with_arguments(self.current(), "valkyrie.parse.function_param_separator", [])
                return false
            }
        }
        if !self.expect_symbol(")", "valkyrie.parse.function_param_close") {
            return false
        }
        if self.consume_symbol("->") {
            if !self.parse_type_syntax(false, false) {
                if !self._failed {
                    self.fail_with_arguments(self.current(), "valkyrie.parse.function_return_type", [])
                    self._builder.missing_leaf("valkyrie.parse.function_return_type")
                }
                return false
            }
        }
        self._builder.finish_node()
        return true
    }
}