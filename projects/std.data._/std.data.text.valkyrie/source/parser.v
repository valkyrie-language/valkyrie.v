namespace std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.data.parser::{Grammar, MemoTable, ParseRunResult, ParseToken, run_parser_from};

# Valkyrie 递归下降解析器。
# 语法树使用模块级索引数组（表达式/语句/块）；解析失败立即停止并携带位置，
# 不产生“带错误但看起来成功”的树。

micro val_push<T>(items: [T], value: T) -> [T] {
    return items ++ [value]
}

micro val_drop_last_text(items: [utf8]) -> [utf8] {
    if items.length() == 0 {
        return []
    }
    let mut result: ArrayList<utf8> = ArrayList::new(items.length())
    let mut index: usize = 0
    while index + 1 < items.length() {
        result.push(items⁅index⁆)
        index = index + 1
    }
    return result.to_array()
}

class ValkyrieParser {
    _path: utf8
    _source: utf8
    _tokens: [ValToken]
    _cursor: usize
    _failed: bool
    _diagnostic: ValkyrieDiagnostic
    _namespace: utf8
    _root_namespace: utf8
    _namespace_stack: [utf8]
    _namespace_depth: i32
    _imports: [ValkyrieImport]
    _functions: [ValkyrieFunction]
    _structures: [ValkyrieStructure]
    _unites: [ValkyrieUnite]
    _enums: [ValkyrieEnum]
    _expressions: [ValkyrieExpression]
    _statements: [ValkyrieStatement]
    _blocks: [ValkyrieBlock]
    _patterns: [ValkyriePattern]
    _match_arms: [ValkyrieMatchArm]
    _parse_tokens: [ParseToken]
    _pattern_grammar: Grammar
}

imply ValkyrieParser {
    micro new(path: utf8, source: utf8, tokens: [ValToken]) -> Self {
        return ValkyrieParser {
            _path: path,
            _source: source,
            _tokens: tokens,
            _cursor: 0,
            _failed: false,
            _diagnostic: empty_valkyrie_diagnostic(),
            _namespace: "",
            _root_namespace: "",
            _namespace_stack: [],
            _namespace_depth: 0,
            _imports: [],
            _functions: [],
            _structures: [],
            _unites: [],
            _enums: [],
            _expressions: [],
            _statements: [],
            _blocks: [],
            _patterns: [],
            _match_arms: [],
            _parse_tokens: val_parse_tokens(tokens),
            _pattern_grammar: build_valkyrie_pattern_grammar()
        }
    }

    micro failed(self) -> bool {
        return self._failed
    }

    micro diagnostic(self) -> ValkyrieDiagnostic {
        return self._diagnostic
    }

    micro current(self) -> ValToken {
        if self._cursor >= self._tokens.length() {
            let stop: usize = self._source.length()
            return eof_val_token(stop, 1, 1)
        }
        return self._tokens⁅self._cursor⁆
    }

    micro peek_at(self, offset: usize) -> ValToken {
        let index: usize = self._cursor + offset
        if index >= self._tokens.length() {
            let stop: usize = self._source.length()
            return eof_val_token(stop, 1, 1)
        }
        return self._tokens⁅index⁆
    }

    micro at_end(self) -> bool {
        return self.current().kind == "eof"
    }

    micro advance(mut self) -> unit {
        if self._cursor < self._tokens.length() {
            self._cursor = self._cursor + 1
        }
    }

    micro previous_stop(self) -> usize {
        if self._cursor == 0 || self._tokens.length() == 0 {
            return 0
        }
        return self._tokens⁅self._cursor - 1⁆.span.stop
    }

    micro previous_line(self) -> usize {
        if self._cursor == 0 || self._tokens.length() == 0 {
            return 1
        }
        return self._tokens⁅self._cursor - 1⁆.line
    }

    micro fail(mut self, token: ValToken, code: utf8, message: utf8) -> unit {
        if self._failed {
            return
        }
        self._failed = true
        self._diagnostic = new_valkyrie_diagnostic(
            self._path, code, message, token.span.start, token.span.stop, token.line, token.column)
    }

    micro fail_current(mut self, code: utf8, message: utf8) -> unit {
        self.fail(self.current(), code, message)
    }

    micro is_symbol(self, text: utf8) -> bool {
        let tok: ValToken = self.current()
        return tok.kind == "symbol" && tok.text == text
    }

    micro is_word(self, text: utf8) -> bool {
        let tok: ValToken = self.current()
        return tok.kind == "identifier" && tok.text == text
    }

    micro peek_is_block_or_if(self) -> bool {
        let next: ValToken = self.peek_at(1)
        if next.kind == "symbol" && next.text == "\{" {
            return true
        }
        return next.kind == "identifier" && next.text == "if"
    }

    micro is_symbol_at(self, offset: usize, text: utf8) -> bool {
        let tok: ValToken = self.peek_at(offset)
        return tok.kind == "symbol" && tok.text == text
    }

    micro consume_symbol(mut self, text: utf8) -> bool {
        if self.is_symbol(text) {
            self.advance()
            return true
        }
        return false
    }

    micro expect_symbol(mut self, text: utf8, message: utf8) -> bool {
        if self.consume_symbol(text) {
            return true
        }
        self.fail_current("VAL_PARSE_EXPECTED", message)
        return false
    }

    micro push_expression(mut self, kind: ValkyrieExprKind, span: ValkyrieSpan) -> i32 {
        let id: i32 = self._expressions.length() as i32
        self._expressions = val_push(self._expressions, ValkyrieExpression { kind: kind, span: span })
        return id
    }

    micro push_statement(mut self, kind: ValkyrieStmtKind, span: ValkyrieSpan) -> i32 {
        let id: i32 = self._statements.length() as i32
        self._statements = val_push(self._statements, ValkyrieStatement { kind: kind, span: span })
        return id
    }

    micro push_block(mut self, block: ValkyrieBlock) -> i32 {
        let id: i32 = self._blocks.length() as i32
        self._blocks = val_push(self._blocks, block)
        return id
    }

    micro push_pattern(mut self, pattern: ValkyriePattern) -> i32 {
        let id: i32 = self._patterns.length() as i32
        self._patterns = val_push(self._patterns, pattern)
        return id
    }

    micro expression_span(self, id: i32) -> ValkyrieSpan {
        if id < 0 || id as usize >= self._expressions.length() {
            return empty_span()
        }
        return self._expressions⁅id as usize⁆.span
    }

    # ── 顶层 ────────────────────────────────────────────────────

    micro parse_module(mut self) -> ValkyrieModule {
        while !self.at_end() && !self._failed {
            if self.is_symbol("\}") {
                if self._namespace_depth > 0 {
                    self.advance()
                    self._namespace_depth = self._namespace_depth - 1
                    if self._namespace_stack.length() > 0 {
                        self._namespace = self._namespace_stack⁅self._namespace_stack.length() - 1⁆
                        self._namespace_stack = val_drop_last_text(self._namespace_stack)
                    }
                    continue
                }
                self.fail_current("VAL_PARSE_DECL", "存在多余的右大括号")
                break
            }

            let attrs: [ValkyrieAttribute] = self.parse_attributes()
            if self._failed {
                break
            }

            let mut is_private: bool = false
            while !self._failed && (self.is_word("private") || self.is_word("public") || self.is_word("internal")) {
                if self.is_word("private") {
                    is_private = true
                }
                self.advance()
            }

            if self.at_end() {
                if attrs.length() > 0 {
                    self.fail_current("VAL_PARSE_DECL", "特性标注后缺少声明")
                }
                break
            }

            let tok: ValToken = self.current()
            if tok.kind != "identifier" {
                self.fail(tok, "VAL_PARSE_DECL", "需要声明关键字")
                break
            }

            let word: utf8 = tok.text
            if word == "namespace" {
                self.parse_namespace_declaration()
                continue
            }
            if word == "using" {
                self.parse_using_declaration()
                continue
            }
            if word == "micro" || word == "mezzo" || word == "macro" {
                self.parse_function_declaration(attrs, is_private, "")
                continue
            }
            if word == "structure" {
                self.parse_structure_declaration(attrs, false)
                continue
            }
            if word == "class" {
                self.parse_structure_declaration(attrs, true)
                continue
            }
            if word == "unite" || word == "union" {
                self.parse_unite_declaration()
                continue
            }
            if word == "enums" || word == "eidos" {
                self.parse_enum_declaration()
                continue
            }
            if word == "type" {
                self.parse_type_alias_declaration()
                continue
            }
            if word == "imply" {
                self.parse_imply_declaration()
                continue
            }

            self.fail(tok, "VAL_UNSUPPORTED_DECL", "暂不支持的声明形式：" ++ word)
            break
        }

        if !self._failed && self._namespace_depth > 0 {
            self.fail_current("VAL_PARSE_NAMESPACE", "namespace 缺少右大括号")
        }

        return ValkyrieModule {
            path: self._path,
            namespace_path: self._root_namespace,
            imports: self._imports,
            functions: self._functions,
            structures: self._structures,
            unites: self._unites,
            enum_declarations: self._enums,
            expressions: self._expressions,
            statements: self._statements,
            blocks: self._blocks,
            patterns: self._patterns,
            match_arms: self._match_arms
        }
    }

    micro parse_attributes(mut self) -> [ValkyrieAttribute] {
        let mut attrs: [ValkyrieAttribute] = []
        while !self._failed && self.is_symbol("[") {
            let open_tok: ValToken = self.current()
            self.advance()
            let mut running: bool = true
            while running && !self._failed {
                if self.is_symbol("]") {
                    self.advance()
                    running = false
                    continue
                }
                let name_tok: ValToken = self.current()
                if name_tok.kind != "identifier" {
                    self.fail(name_tok, "VAL_PARSE_ATTRIBUTE", "特性标注需要名称")
                    return attrs
                }
                self.advance()
                let mut args: [utf8] = []
                if self.consume_symbol("(") {
                    let mut close_found: bool = false
                    while !self._failed && !self.at_end() && !close_found {
                        if self.is_symbol(")") {
                            self.advance()
                            close_found = true
                            continue
                        }
                        let arg_tok: ValToken = self.current()
                        if arg_tok.kind == "symbol" && arg_tok.text != "-" {
                            self.fail(arg_tok, "VAL_PARSE_ATTRIBUTE", "特性参数需要文本或标识符")
                            return attrs
                        }
                        args = val_push(args, arg_tok.text)
                        self.advance()
                        if !self.consume_symbol(",") {
                            if self.is_symbol(")") {
                                self.advance()
                                close_found = true
                            }
                            else {
                                self.fail_current("VAL_PARSE_ATTRIBUTE", "特性参数后缺少逗号或右括号")
                                return attrs
                            }
                        }
                    }
                    if !close_found && !self._failed {
                        self.fail_current("VAL_PARSE_ATTRIBUTE", "特性参数缺少右括号")
                        return attrs
                    }
                }
                attrs = val_push(attrs, ValkyrieAttribute {
                    name: name_tok.text,
                    arguments: args,
                    span: ValkyrieSpan { start: name_tok.span.start, stop: self.previous_stop() }
                })
                if self.consume_symbol(",") {
                    continue
                }
                if self.consume_symbol("]") {
                    running = false
                    continue
                }
                self.fail_current("VAL_PARSE_ATTRIBUTE", "特性标注缺少右方括号")
                return attrs
            }
            if attrs.length() == 0 && open_tok.span.start == 0 {
                return attrs
            }
        }
        return attrs
    }

    micro parse_path_text(mut self) -> utf8 {
        let first: ValToken = self.current()
        if first.kind != "identifier" {
            self.fail(first, "VAL_PARSE_PATH", "需要路径标识符")
            return ""
        }
        self.advance()
        let mut text: utf8 = first.text
        while !self._failed && (self.is_symbol(".") || self.is_symbol("::")) && self.peek_at(1).kind == "identifier" {
            self.advance()
            let seg: ValToken = self.current()
            self.advance()
            text = text ++ "." ++ seg.text
        }
        return text
    }

    micro parse_namespace_declaration(mut self) -> unit {
        self.advance()
        let path: utf8 = self.parse_path_text()
        if self._failed {
            return
        }
        self.consume_symbol(";")
        if self.consume_symbol("\{") {
            self._namespace_stack = val_push(self._namespace_stack, self._namespace)
            self._namespace = path
            self._namespace_depth = self._namespace_depth + 1
        }
        else {
            self._namespace = path
        }
        if self._root_namespace.length() == 0 {
            self._root_namespace = path
        }
    }

    micro parse_using_bindings(mut self) -> unit {
        let mut running: bool = true
        while running && !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                self.advance()
                running = false
                continue
            }
            if self.is_symbol("*") {
                self.advance()
            }
            else {
                let tok: ValToken = self.current()
                if tok.kind != "identifier" {
                    self.fail(tok, "VAL_PARSE_USING", "using 绑定需要标识符")
                    return
                }
                self.advance()
            }
            if !self.consume_symbol(",") {
                if self.is_symbol("\}") {
                    self.advance()
                    running = false
                }
                else {
                    self.fail_current("VAL_PARSE_USING", "using 绑定后缺少逗号或右大括号")
                    return
                }
            }
        }
    }

    micro parse_using_declaration(mut self) -> unit {
        let kw: ValToken = self.current()
        self.advance()
        let path: utf8 = self.parse_path_text()
        if self._failed {
            return
        }
        let mut bindings: [utf8] = []
        let mut glob: bool = false
        if self.is_symbol("::") && self.is_symbol_at(1, "\{") {
            self.advance()
            self.advance()
            let before: usize = self._cursor
            # 绑定内容由专用循环采集
            let mut running: bool = true
            while running && !self._failed && !self.at_end() {
                if self.is_symbol("\}") {
                    self.advance()
                    running = false
                    continue
                }
                if self.is_symbol("*") {
                    glob = true
                    self.advance()
                }
                else {
                    let tok: ValToken = self.current()
                    if tok.kind != "identifier" {
                        self.fail(tok, "VAL_PARSE_USING", "using 绑定需要标识符")
                        return
                    }
                    bindings = val_push(bindings, tok.text)
                    self.advance()
                }
                if !self.consume_symbol(",") {
                    if self.is_symbol("\}") {
                        self.advance()
                        running = false
                    }
                    else {
                        self.fail_current("VAL_PARSE_USING", "using 绑定后缺少逗号或右大括号")
                        return
                    }
                }
            }
            if before == self._cursor && !self._failed {
                self.fail_current("VAL_PARSE_USING", "using 绑定列表为空")
                return
            }
        }
        else if self.consume_symbol("(") {
            # 兼容 `using pkg.(A, B)` 形式
            let mut running: bool = true
            while running && !self._failed && !self.at_end() {
                if self.is_symbol(")") {
                    self.advance()
                    running = false
                    continue
                }
                if self.is_symbol("*") {
                    glob = true
                    self.advance()
                }
                else {
                    let tok: ValToken = self.current()
                    if tok.kind != "identifier" {
                        self.fail(tok, "VAL_PARSE_USING", "using 绑定需要标识符")
                        return
                    }
                    bindings = val_push(bindings, tok.text)
                    self.advance()
                }
                if !self.consume_symbol(",") {
                    if self.is_symbol(")") {
                        self.advance()
                        running = false
                    }
                    else {
                        self.fail_current("VAL_PARSE_USING", "using 绑定后缺少逗号或右括号")
                        return
                    }
                }
            }
        }

        let mut alias: utf8 = ""
        if self.is_word("as") {
            self.advance()
            let alias_tok: ValToken = self.current()
            if alias_tok.kind != "identifier" {
                self.fail(alias_tok, "VAL_PARSE_USING", "using 别名需要标识符")
                return
            }
            alias = alias_tok.text
            self.advance()
        }
        self.consume_symbol(";")
        self._imports = val_push(self._imports, ValkyrieImport {
            path: path,
            bindings: bindings,
            glob: glob,
            alias: alias,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    # ── 类型与声明辅助 ──────────────────────────────────────────

    micro parse_type_parameters(mut self) -> [utf8] {
        let mut params: [utf8] = []
        if !self.is_symbol("<") && !self.is_symbol("⟨") {
            return params
        }
        let open_text: utf8 = self.current().text
        let close_text: utf8 = if open_text == "<" { ">" } else { "⟩" }
        self.advance()
        while !self._failed && !self.at_end() {
            if self.is_symbol(close_text) {
                self.advance()
                return params
            }
            let tok: ValToken = self.current()
            if tok.kind != "identifier" {
                self.fail(tok, "VAL_PARSE_GENERIC", "泛型参数需要标识符")
                return params
            }
            params = val_push(params, tok.text)
            self.advance()
            # 跳过约束 `T: Trait` 的原始 token，直到分隔符
            if self.consume_symbol(":") {
                while !self._failed && !self.at_end() && !self.is_symbol(",") && !self.is_symbol(close_text) {
                    self.advance()
                }
            }
            if self.consume_symbol(",") {
                continue
            }
            if self.consume_symbol(close_text) {
                return params
            }
            self.fail_current("VAL_PARSE_GENERIC", "泛型参数后缺少逗号或结束括号")
            return params
        }
        return params
    }

    # 从当前位置收集类型原文，遇到顶层分隔符、换行（可选）或停止词结束。
    micro collect_type_text(mut self, stop_on_newline: bool) -> utf8 {
        if self.at_end() {
            return ""
        }
        let first: ValToken = self.current()
        let start: usize = first.span.start
        let mut stop: usize = first.span.stop
        let mut last_line: usize = first.line
        let mut depth: i32 = 0
        let mut consumed_any: bool = false
        while !self.at_end() && !self._failed {
            let tok: ValToken = self.current()
            if stop_on_newline && depth == 0 && consumed_any && tok.line > last_line {
                break
            }
            if tok.kind == "symbol" {
                let text: utf8 = tok.text
                if text == "(" || text == "[" || text == "<" || text == "⟨" {
                    depth = depth + 1
                }
                else if text == ")" || text == "]" || text == ">" || text == "⟩" {
                    if depth > 0 {
                        depth = depth - 1
                    }
                    else {
                        break
                    }
                }
                else if depth == 0 && val_type_text_delimiter(text) {
                    break
                }
            }
            if tok.kind == "identifier" && depth == 0 && consumed_any {
                if tok.text == "where" || tok.text == "else" || tok.text == "case"
                    || tok.text == "as" || tok.text == "is" {
                    break
                }
            }
            stop = tok.span.stop
            last_line = tok.line
            consumed_any = true
            self.advance()
        }
        if !consumed_any {
            return ""
        }
        return self._source.slice(start, stop - start).trim()
    }

    micro parse_function_declaration(mut self, attrs: [ValkyrieAttribute], is_private: bool, owner_type: utf8) -> unit {
        let kw: ValToken = self.current()
        let keyword: utf8 = kw.text
        self.advance()
        let name_tok: ValToken = self.current()
        if name_tok.kind != "identifier" {
            self.fail(name_tok, "VAL_PARSE_FUNCTION", "函数声明需要函数名")
            return
        }
        self.advance()
        let type_params: [utf8] = self.parse_type_parameters()
        if self._failed {
            return
        }
        if !self.expect_symbol("(", "函数参数列表缺少左括号") {
            return
        }

        let mut params: [ValkyrieParameter] = []
        if !self.is_symbol(")") {
            let mut running: bool = true
            while running && !self._failed && !self.at_end() {
                if self.is_symbol(")") {
                    break
                }
                let mut is_mut: bool = false
                if self.is_word("mut") {
                    is_mut = true
                    self.advance()
                }
                let p_name: ValToken = self.current()
                if p_name.kind != "identifier" {
                    self.fail(p_name, "VAL_PARSE_FUNCTION", "函数参数需要参数名")
                    return
                }
                let p_start: usize = p_name.span.start
                self.advance()
                let is_self: bool = p_name.text == "self"
                let mut p_ty: utf8 = ""
                if self.consume_symbol(":") {
                    p_ty = self.collect_type_text(true)
                }
                let mut default_text: utf8 = ""
                if self.consume_symbol("=") {
                    let before_cursor: usize = self._cursor
                    let default_expr: i32 = self.parse_expression(0)
                    if self._failed {
                        return
                    }
                    let dspan: ValkyrieSpan = self.expression_span(default_expr)
                    default_text = if dspan.stop > dspan.start {
                        self._source.slice(dspan.start, dspan.stop - dspan.start)
                    }
                    else {
                        ""
                    }
                    if self._cursor == before_cursor {
                        self.fail_current("VAL_PARSE_FUNCTION", "参数默认值缺少表达式")
                        return
                    }
                }
                params = val_push(params, ValkyrieParameter {
                    name: IdentifierNode { name: p_name.text, span: p_name.span },
                    ty: p_ty,
                    is_mutable: is_mut,
                    is_self: is_self,
                    default_text: default_text,
                    span: ValkyrieSpan { start: p_start, stop: self.previous_stop() }
                })
                if self.consume_symbol(",") {
                    continue
                }
                if self.is_symbol(")") {
                    running = false
                    continue
                }
                self.fail_current("VAL_PARSE_FUNCTION", "函数参数后缺少逗号或右括号")
                return
            }
        }
        if !self.expect_symbol(")", "函数参数列表缺少右括号") {
            return
        }

        let mut return_type: utf8 = "unit"
        if self.consume_symbol("->") || self.consume_symbol(":") {
            return_type = self.collect_type_text(true)
            if return_type.length() == 0 && !self._failed {
                self.fail_current("VAL_PARSE_FUNCTION", "返回类型缺失")
                return
            }
        }
        if self._failed {
            return
        }
        # 跳过简单 where 子句原始 token，直到函数体左大括号
        if self.is_word("where") {
            self.advance()
            while !self._failed && !self.at_end() && !self.is_symbol("\{") && self.current().line == self.previous_line() {
                self.advance()
            }
        }
        if !self.expect_symbol("\{", "函数声明缺少函数体左大括号") {
            return
        }
        let body_block: i32 = self.parse_block_after_open()
        if self._failed {
            return
        }
        self._functions = val_push(self._functions, ValkyrieFunction {
            name: IdentifierNode { name: name_tok.text, span: name_tok.span },
            keyword: keyword,
            owner_type: owner_type,
            namespace_path: self._namespace,
            type_parameters: type_params,
            parameters: params,
            return_type: return_type,
            has_body: true,
            body_block: body_block,
            attributes: attrs,
            is_private: is_private,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    micro parse_structure_declaration(mut self, attrs: [ValkyrieAttribute], is_class: bool) -> unit {
        let kw: ValToken = self.current()
        self.advance()
        let name_tok: ValToken = self.current()
        if name_tok.kind != "identifier" {
            self.fail(name_tok, "VAL_PARSE_STRUCTURE", "类型声明需要类型名")
            return
        }
        self.advance()
        let type_params: [utf8] = self.parse_type_parameters()
        if self._failed {
            return
        }
        let mut fields: [ValkyrieField] = []
        if self.consume_symbol("(") {
            let mut index: usize = 0
            while !self._failed && !self.at_end() && !self.is_symbol(")") {
                let field_start: usize = self.current().span.start
                let ty: utf8 = self.collect_type_text(false)
                if ty.length() == 0 && !self._failed {
                    self.fail_current("VAL_PARSE_STRUCTURE", "位置字段缺少类型")
                    return
                }
                fields = val_push(fields, ValkyrieField {
                    name: "_" ++ "{index}",
                    ty: ty,
                    is_mutable: false,
                    span: ValkyrieSpan { start: field_start, stop: self.previous_stop() }
                })
                index = index + 1
                if !self.consume_symbol(",") {
                    break
                }
            }
            if !self.expect_symbol(")", "位置结构缺少右括号") {
                return
            }
        }
        else if self.consume_symbol("\{") {
            let mut running: bool = true
            while running && !self._failed && !self.at_end() {
                if self.is_symbol("\}") {
                    self.advance()
                    running = false
                    continue
                }
                let member_attrs: [ValkyrieAttribute] = self.parse_attributes()
                if self._failed {
                    return
                }
                if self.is_word("private") || self.is_word("public") || self.is_word("internal") {
                    while !self._failed && (self.is_word("private") || self.is_word("public") || self.is_word("internal")) {
                        self.advance()
                    }
                }
                if self.is_word("micro") || self.is_word("mezzo") || self.is_word("macro") {
                    let mut owner_text: utf8 = name_tok.text
                    if type_params.length() > 0 {
                        let mut params_text: utf8 = ""
                        let mut tp_index: usize = 0
                        while tp_index < type_params.length() {
                            if tp_index > 0 {
                                params_text = params_text ++ ","
                            }
                            params_text = params_text ++ type_params⁅tp_index⁆
                            tp_index = tp_index + 1
                        }
                        owner_text = owner_text ++ "<" ++ params_text ++ ">"
                    }
                    self.parse_function_declaration(member_attrs, false, owner_text)
                    continue
                }
                let f_name: ValToken = self.current()
                if f_name.kind != "identifier" {
                    self.fail(f_name, "VAL_PARSE_STRUCTURE", "类型成员需要字段或方法声明")
                    return
                }
                self.advance()
                let mut f_ty: utf8 = ""
                if self.consume_symbol(":") {
                    f_ty = self.collect_type_text(true)
                }
                if self.consume_symbol("=") {
                    let ignored: i32 = self.parse_expression(0)
                    if self._failed {
                        return
                    }
                }
                self.consume_symbol(",")
                self.consume_symbol(";")
                fields = val_push(fields, ValkyrieField {
                    name: f_name.text,
                    ty: f_ty,
                    is_mutable: false,
                    span: ValkyrieSpan { start: f_name.span.start, stop: self.previous_stop() }
                })
            }
            if !self._failed && !self.is_symbol("\}") && self.at_end() {
                self.fail_current("VAL_PARSE_STRUCTURE", "类型声明缺少右大括号")
                return
            }
        }
        else {
            self.fail_current("VAL_PARSE_STRUCTURE", "类型声明需要字段体")
            return
        }
        self._structures = val_push(self._structures, ValkyrieStructure {
            name: IdentifierNode { name: name_tok.text, span: name_tok.span },
            namespace_path: self._namespace,
            type_parameters: type_params,
            fields: fields,
            is_class: is_class,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    micro parse_unite_declaration(mut self) -> unit {
        let kw: ValToken = self.current()
        self.advance()
        let name_tok: ValToken = self.current()
        if name_tok.kind != "identifier" {
            self.fail(name_tok, "VAL_PARSE_UNITE", "unite 声明需要类型名")
            return
        }
        self.advance()
        let type_params: [utf8] = self.parse_type_parameters()
        if self._failed {
            return
        }
        if !self.expect_symbol("\{", "unite 声明缺少左大括号") {
            return
        }
        let mut variants: [ValkyrieVariant] = []
        while !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                self.advance()
                break
            }
            let attrs: [ValkyrieAttribute] = self.parse_attributes()
            if self._failed {
                return
            }
            if self.is_symbol("\}") {
                self.advance()
                break
            }
            let v_name: ValToken = self.current()
            if v_name.kind != "identifier" {
                self.fail(v_name, "VAL_PARSE_UNITE", "unite 变体需要名称")
                return
            }
            self.advance()
            let mut v_fields: [ValkyrieField] = []
            let mut has_payload: bool = false
            if self.consume_symbol("\{") {
                has_payload = true
                while !self._failed && !self.at_end() && !self.is_symbol("\}") {
                    let f_name: ValToken = self.current()
                    if f_name.kind != "identifier" {
                        self.fail(f_name, "VAL_PARSE_UNITE", "unite 变体字段需要名称")
                        return
                    }
                    self.advance()
                    let mut f_ty: utf8 = ""
                    if self.consume_symbol(":") {
                        f_ty = self.collect_type_text(true)
                    }
                    self.consume_symbol(",")
                    v_fields = val_push(v_fields, ValkyrieField {
                        name: f_name.text,
                        ty: f_ty,
                        is_mutable: false,
                        span: ValkyrieSpan { start: f_name.span.start, stop: self.previous_stop() }
                    })
                }
                if !self.expect_symbol("\}", "unite 变体字段缺少右大括号") {
                    return
                }
            }
            else if self.consume_symbol("(") {
                has_payload = true
                let mut index: usize = 0
                while !self._failed && !self.at_end() && !self.is_symbol(")") {
                    let field_start: usize = self.current().span.start
                    let ty: utf8 = self.collect_type_text(false)
                    v_fields = val_push(v_fields, ValkyrieField {
                        name: "_" ++ "{index}",
                        ty: ty,
                        is_mutable: false,
                        span: ValkyrieSpan { start: field_start, stop: self.previous_stop() }
                    })
                    index = index + 1
                    if !self.consume_symbol(",") {
                        break
                    }
                }
                if !self.expect_symbol(")", "unite 变体缺少右括号") {
                    return
                }
            }
            variants = val_push(variants, ValkyrieVariant {
                name: v_name.text,
                fields: v_fields,
                has_payload: has_payload,
                span: ValkyrieSpan { start: v_name.span.start, stop: self.previous_stop() }
            })
            self.consume_symbol(",")
            self.consume_symbol(";")
        }
        if !self._failed && variants.length() == 0 {
            self.fail_current("VAL_PARSE_UNITE", "unite 至少需要一个变体")
            return
        }
        self._unites = val_push(self._unites, ValkyrieUnite {
            name: IdentifierNode { name: name_tok.text, span: name_tok.span },
            namespace_path: self._namespace,
            type_parameters: type_params,
            variants: variants,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    micro parse_enum_declaration(mut self) -> unit {
        let kw: ValToken = self.current()
        self.advance()
        let name_tok: ValToken = self.current()
        if name_tok.kind != "identifier" {
            self.fail(name_tok, "VAL_PARSE_ENUM", "enums 声明需要类型名")
            return
        }
        self.advance()
        if !self.expect_symbol("\{", "enums 声明缺少左大括号") {
            return
        }
        let mut variants: [utf8] = []
        while !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                self.advance()
                break
            }
            let tok: ValToken = self.current()
            if tok.kind != "identifier" {
                self.fail(tok, "VAL_PARSE_ENUM", "enums 变体需要标识符")
                return
            }
            variants = val_push(variants, tok.text)
            self.advance()
            self.consume_symbol(",")
            self.consume_symbol(";")
        }
        if !self._failed && variants.length() == 0 {
            self.fail_current("VAL_PARSE_ENUM", "enums 至少需要一个变体")
            return
        }
        self._enums = val_push(self._enums, ValkyrieEnum {
            name: IdentifierNode { name: name_tok.text, span: name_tok.span },
            namespace_path: self._namespace,
            variants: variants,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    micro parse_imply_declaration(mut self) -> unit {
        let kw: ValToken = self.current()
        self.advance()
        let target_tok: ValToken = self.current()
        if target_tok.kind != "identifier" {
            self.fail(target_tok, "VAL_PARSE_IMPLY", "imply 声明需要目标类型名")
            return
        }
        let owner_start: usize = target_tok.span.start
        self.advance()
        # 跳过泛型实参与 trait 约束，直到 impl 体左大括号；owner_type 保留泛型形参。
        let mut depth: i32 = 0
        let mut owner_stop: usize = target_tok.span.stop
        while !self._failed && !self.at_end() {
            if depth == 0 && (self.is_symbol("\{") || self.is_symbol(":")) {
                owner_stop = self.current().span.start
                break
            }
            if self.is_symbol("<") || self.is_symbol("⟨") || self.is_symbol("(") || self.is_symbol("[") {
                depth = depth + 1
            }
            else if self.is_symbol(">") || self.is_symbol("⟩") || self.is_symbol(")") || self.is_symbol("]") {
                if depth > 0 {
                    depth = depth - 1
                }
            }
            owner_stop = self.current().span.stop
            self.advance()
        }
        let owner_type: utf8 = self._source.slice(owner_start, owner_stop - owner_start).trim()
        if !self.expect_symbol("\{", "imply 声明缺少左大括号") {
            return
        }
        while !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                self.advance()
                break
            }
            let member_attrs: [ValkyrieAttribute] = self.parse_attributes()
            if self._failed {
                return
            }
            let mut member_private: bool = false
            while !self._failed && (self.is_word("private") || self.is_word("public") || self.is_word("internal")) {
                if self.is_word("private") {
                    member_private = true
                }
                self.advance()
            }
            if self.is_word("micro") || self.is_word("mezzo") || self.is_word("macro") {
                self.parse_function_declaration(member_attrs, member_private, owner_type)
                continue
            }
            let bad: ValToken = self.current()
            self.fail(bad, "VAL_PARSE_IMPLY", "imply 体只支持方法声明")
            return
        }
    }

    micro parse_type_alias_declaration(mut self) -> unit {
        let kw: ValToken = self.current()
        self.advance()
        let name_tok: ValToken = self.current()
        if name_tok.kind != "identifier" {
            self.fail(name_tok, "VAL_PARSE_TYPE_ALIAS", "type 声明需要类型名")
            return
        }
        self.advance()
        let ignored_params: [utf8] = self.parse_type_parameters()
        if !self.consume_symbol("=") {
            self.fail_current("VAL_PARSE_TYPE_ALIAS", "type 别名声明需要等号")
            return
        }
        let target: utf8 = self.collect_type_text(true)
        if target.length() == 0 && !self._failed {
            self.fail_current("VAL_PARSE_TYPE_ALIAS", "type 别名缺少目标类型")
            return
        }
        self.consume_symbol(";")
        # 类型别名以结构声明承载，字段记录目标类型。
        let mut fields: [ValkyrieField] = []
        fields = val_push(fields, ValkyrieField {
            name: "target",
            ty: target,
            is_mutable: false,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
        self._structures = val_push(self._structures, ValkyrieStructure {
            name: IdentifierNode { name: name_tok.text, span: name_tok.span },
            namespace_path: self._namespace,
            type_parameters: ignored_params,
            fields: fields,
            is_class: false,
            span: ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        })
    }

    # ── 语句与块 ────────────────────────────────────────────────

    micro parse_block(mut self) -> i32 {
        if !self.expect_symbol("\{", "代码块缺少左大括号") {
            return -1
        }
        return self.parse_block_after_open()
    }

    micro parse_block_after_open(mut self) -> i32 {
        let open_stop: usize = self.previous_stop()
        # 使用左大括号起始位置（上一个 token 是 `{`）
        let mut open_start: usize = open_stop
        if self._cursor > 0 && self._tokens.length() > 0 {
            open_start = self._tokens⁅self._cursor - 1⁆.span.start
        }
        let mut stmt_ids: [i32] = []
        let mut has_tail: bool = false
        let mut tail: i32 = -1
        while !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                let close_tok: ValToken = self.current()
                self.advance()
                return self.push_block(ValkyrieBlock {
                    statements: stmt_ids,
                    has_tail: has_tail,
                    tail: tail,
                    span: ValkyrieSpan { start: open_start, stop: close_tok.span.stop }
                })
            }
            if self.consume_symbol(";") {
                continue
            }
            if self.is_word("let") {
                let stmt_id: i32 = self.parse_let_statement()
                if stmt_id >= 0 {
                    stmt_ids = val_push(stmt_ids, stmt_id)
                }
                continue
            }
            if self.is_word("return") {
                let stmt_id: i32 = self.parse_return_statement()
                if stmt_id >= 0 {
                    stmt_ids = val_push(stmt_ids, stmt_id)
                }
                continue
            }
            if self.is_word("if") {
                let stmt_id: i32 = self.parse_if_statement()
                if stmt_id >= 0 {
                    stmt_ids = val_push(stmt_ids, stmt_id)
                }
                continue
            }
            if self.is_word("while") {
                let stmt_id: i32 = self.parse_while_statement()
                if stmt_id >= 0 {
                    stmt_ids = val_push(stmt_ids, stmt_id)
                }
                continue
            }
            if self.is_word("break") {
                let tok: ValToken = self.current()
                self.advance()
                self.consume_symbol(";")
                let sid: i32 = self.push_statement(Break, tok.span)
                stmt_ids = val_push(stmt_ids, sid)
                continue
            }
            if self.is_word("continue") {
                let tok: ValToken = self.current()
                self.advance()
                self.consume_symbol(";")
                let sid: i32 = self.push_statement(Continue, tok.span)
                stmt_ids = val_push(stmt_ids, sid)
                continue
            }

            let stmt_start_tok: ValToken = self.current()
            let lhs: i32 = self.parse_expression(0)
            if self._failed {
                return -1
            }
            if self.is_assignment_operator() {
                let op_tok: ValToken = self.current()
                self.advance()
                let rhs: i32 = self.parse_expression(0)
                if self._failed {
                    return -1
                }
                let span: ValkyrieSpan = ValkyrieSpan {
                    start: stmt_start_tok.span.start,
                    stop: self.previous_stop()
                }
                let sid: i32 = self.push_statement(Assign { target: lhs, op: op_tok.text, value: rhs }, span)
                stmt_ids = val_push(stmt_ids, sid)
                self.consume_symbol(";")
                continue
            }
            if self.consume_symbol(";") {
                let span: ValkyrieSpan = ValkyrieSpan { start: stmt_start_tok.span.start, stop: self.previous_stop() }
                let sid: i32 = self.push_statement(Expr { expr: lhs }, span)
                stmt_ids = val_push(stmt_ids, sid)
                continue
            }
            if self.is_symbol("\}") && !has_tail {
                tail = lhs
                has_tail = true
                continue
            }
            let span: ValkyrieSpan = ValkyrieSpan { start: stmt_start_tok.span.start, stop: self.previous_stop() }
            let sid: i32 = self.push_statement(Expr { expr: lhs }, span)
            stmt_ids = val_push(stmt_ids, sid)
        }
        if !self._failed {
            self.fail_current("VAL_PARSE_BLOCK", "代码块缺少右大括号")
        }
        return -1
    }

    micro is_assignment_operator(self) -> bool {
        if self.is_symbol("=") || self.is_symbol("+=") || self.is_symbol("-=")
            || self.is_symbol("*=") || self.is_symbol("/=") || self.is_symbol("%=") {
            return true
        }
        return false
    }

    micro parse_let_statement(mut self) -> i32 {
        let kw: ValToken = self.current()
        self.advance()
        let mut is_mut: bool = false
        if self.is_word("mut") {
            is_mut = true
            self.advance()
        }
        let name_tok: ValToken = self.current()
        if name_tok.kind != "identifier" {
            self.fail(name_tok, "VAL_PARSE_LET", "let 绑定需要变量名")
            return -1
        }
        self.advance()
        let mut ty: utf8 = ""
        let mut has_type: bool = false
        if self.consume_symbol(":") {
            has_type = true
            ty = self.collect_type_text(true)
            if ty.length() == 0 && !self._failed {
                self.fail_current("VAL_PARSE_LET", "let 类型标注缺少类型")
                return -1
            }
        }
        let mut has_init: bool = false
        let mut init: i32 = -1
        if self.consume_symbol("=") {
            has_init = true
            init = self.parse_expression(0)
            if self._failed {
                return -1
            }
        }
        if !has_type && !has_init {
            self.fail_current("VAL_PARSE_LET", "let 绑定需要类型标注或初始化表达式")
            return -1
        }
        self.consume_symbol(";")
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        return self.push_statement(Let {
            is_mutable: is_mut,
            name: name_tok.text,
            ty: ty,
            has_type: has_type,
            has_init: has_init,
            init: init
        }, span)
    }

    micro parse_return_statement(mut self) -> i32 {
        let kw: ValToken = self.current()
        self.advance()
        let mut has_value: bool = false
        let mut value: i32 = -1
        if !self.is_symbol("\}") && !self.is_symbol(";") && !self.at_end()
            && self.current().line == kw.line {
            has_value = true
            value = self.parse_expression(0)
            if self._failed {
                return -1
            }
        }
        self.consume_symbol(";")
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        return self.push_statement(Return { has_value: has_value, value: value }, span)
    }

    micro parse_if_statement(mut self) -> i32 {
        let kw: ValToken = self.current()
        self.advance()
        let condition: i32 = self.parse_expression(0)
        if self._failed {
            return -1
        }
        let then_block: i32 = self.parse_block()
        if self._failed {
            return -1
        }
        let mut has_else: bool = false
        let mut else_block: i32 = -1
        if self.is_word("else") && self.peek_is_block_or_if() {
            self.advance()
            has_else = true
            if self.is_word("if") {
                let nested_stmt: i32 = self.parse_if_statement()
                if self._failed {
                    return -1
                }
                let span: ValkyrieSpan = self._statements⁅nested_stmt as usize⁆.span
                let mut nested_ids: [i32] = []
                nested_ids = val_push(nested_ids, nested_stmt)
                else_block = self.push_block(ValkyrieBlock {
                    statements: nested_ids,
                    has_tail: false,
                    tail: -1,
                    span: span
                })
            }
            else {
                else_block = self.parse_block()
                if self._failed {
                    return -1
                }
            }
        }
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        return self.push_statement(If {
            condition: condition,
            then_block: then_block,
            has_else: has_else,
            else_block: else_block
        }, span)
    }

    micro parse_while_statement(mut self) -> i32 {
        let kw: ValToken = self.current()
        self.advance()
        let condition: i32 = self.parse_expression(0)
        if self._failed {
            return -1
        }
        let body: i32 = self.parse_block()
        if self._failed {
            return -1
        }
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        return self.push_statement(While { condition: condition, body: body }, span)
    }

    # ── 表达式 ──────────────────────────────────────────────────

    micro current_binary_precedence(self) -> i32 {
        let tok: ValToken = self.current()
        if tok.kind != "symbol" {
            return 0
        }
        let text: utf8 = tok.text
        if text == "||" || text == "∨" {
            return 1
        }
        if text == "&&" || text == "∧" {
            return 2
        }
        if text == "==" || text == "!=" || text == "<" || text == "<=" || text == ">" || text == ">=" {
            return 3
        }
        if text == "|" {
            return 4
        }
        if text == "&" {
            return 5
        }
        if text == "+" || text == "-" || text == "++" {
            return 6
        }
        if text == "*" || text == "/" || text == "%" || text == "×" {
            return 7
        }
        return 0
    }

    micro normalized_binary_operator(self, text: utf8) -> utf8 {
        if text == "∨" {
            return "||"
        }
        if text == "∧" {
            return "&&"
        }
        if text == "×" {
            return "*"
        }
        return text
    }

    micro parse_expression(mut self, min_prec: i32) -> i32 {
        let mut left: i32 = self.parse_unary_expression()
        if self._failed {
            return -1
        }
        while !self._failed && !self.at_end() {
            let prec: i32 = self.current_binary_precedence()
            if prec < min_prec || prec <= 0 {
                break
            }
            let op_tok: ValToken = self.current()
            let op_text: utf8 = self.normalized_binary_operator(op_tok.text)
            self.advance()
            let right: i32 = self.parse_expression(prec + 1)
            if self._failed {
                return -1
            }
            let left_span: ValkyrieSpan = self.expression_span(left)
            let right_span: ValkyrieSpan = self.expression_span(right)
            let span: ValkyrieSpan = ValkyrieSpan { start: left_span.start, stop: right_span.stop }
            left = self.push_expression(Binary { op: op_text, left: left, right: right }, span)
        }
        return left
    }

    micro parse_unary_expression(mut self) -> i32 {
        if self.is_symbol("-") || self.is_symbol("!") || self.is_word("not") {
            let op_tok: ValToken = self.current()
            let op_text: utf8 = if op_tok.text == "not" { "!" } else { op_tok.text }
            self.advance()
            let operand: i32 = self.parse_unary_expression()
            if self._failed {
                return -1
            }
            let operand_span: ValkyrieSpan = self.expression_span(operand)
            let span: ValkyrieSpan = ValkyrieSpan { start: op_tok.span.start, stop: operand_span.stop }
            return self.push_expression(Unary { op: op_text, operand: operand }, span)
        }
        return self.parse_postfix_expression()
    }

    micro parse_postfix_expression(mut self) -> i32 {
        let mut expr: i32 = self.parse_primary_expression()
        if self._failed {
            return -1
        }
        while !self._failed && !self.at_end() {
            if self.is_symbol("(") {
                self.advance()
                let mut args: [i32] = []
                if !self.is_symbol(")") {
                    let mut running: bool = true
                    while running && !self._failed && !self.at_end() {
                        if self.is_symbol(")") {
                            break
                        }
                        let arg: i32 = self.parse_expression(0)
                        if self._failed {
                            return -1
                        }
                        args = val_push(args, arg)
                        if self.consume_symbol(",") {
                            continue
                        }
                        running = false
                    }
                }
                if !self.expect_symbol(")", "函数调用缺少右括号") {
                    return -1
                }
                let callee_span: ValkyrieSpan = self.expression_span(expr)
                let span: ValkyrieSpan = ValkyrieSpan { start: callee_span.start, stop: self.previous_stop() }
                expr = self.push_expression(Call { callee: expr, arguments: args }, span)
                continue
            }
            if self.is_symbol(".") {
                self.advance()
                let field_tok: ValToken = self.current()
                if field_tok.kind != "identifier" && field_tok.kind != "integer" {
                    self.fail(field_tok, "VAL_PARSE_FIELD", "成员访问需要成员名")
                    return -1
                }
                self.advance()
                let object_span: ValkyrieSpan = self.expression_span(expr)
                let span: ValkyrieSpan = ValkyrieSpan { start: object_span.start, stop: field_tok.span.stop }
                expr = self.push_expression(Field { object: expr, field: field_tok.text }, span)
                continue
            }
            if self.is_symbol("[") || self.is_symbol("⁅") || (self.is_symbol("::") && self.is_symbol_at(1, "[")) {
                let mut cardinal: bool = false
                if self.is_symbol("::") {
                    self.advance()
                    cardinal = true
                }
                if self.is_symbol("⁅") {
                    cardinal = true
                }
                let open_tok: ValToken = self.current()
                let close_text: utf8 = if open_tok.text == "⁅" { "⁆" } else { "]" }
                self.advance()
                let index_expr: i32 = self.parse_expression(0)
                if self._failed {
                    return -1
                }
                if !self.expect_symbol(close_text, "索引表达式缺少闭合括号") {
                    return -1
                }
                let object_span: ValkyrieSpan = self.expression_span(expr)
                let span: ValkyrieSpan = ValkyrieSpan { start: object_span.start, stop: self.previous_stop() }
                expr = self.push_expression(Index { object: expr, index: index_expr, cardinal: cardinal }, span)
                continue
            }
            if self.is_word("as") {
                self.advance()
                let ty: utf8 = self.collect_type_text(true)
                if ty.length() == 0 && !self._failed {
                    self.fail_current("VAL_PARSE_CAST", "as 转换缺少目标类型")
                    return -1
                }
                let value_span: ValkyrieSpan = self.expression_span(expr)
                let span: ValkyrieSpan = ValkyrieSpan { start: value_span.start, stop: self.previous_stop() }
                expr = self.push_expression(Cast { value: expr, ty: ty }, span)
                continue
            }
            break
        }
        return expr
    }

    micro is_struct_literal_ahead(self) -> bool {
        if !self.is_symbol("\{") {
            return false
        }
        let name_tok: ValToken = self.peek_at(1)
        let colon_tok: ValToken = self.peek_at(2)
        return name_tok.kind == "identifier" && colon_tok.kind == "symbol" && colon_tok.text == ":"
    }

    micro parse_struct_literal(mut self, type_name: utf8, start: usize) -> i32 {
        self.advance()
        let mut names: [utf8] = []
        let mut values: [i32] = []
        let mut running: bool = true
        while running && !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                break
            }
            let name_tok: ValToken = self.current()
            if name_tok.kind != "identifier" {
                self.fail(name_tok, "VAL_PARSE_STRUCT_LITERAL", "结构字面量需要字段名")
                return -1
            }
            self.advance()
            if !self.expect_symbol(":", "结构字面量字段名后缺少冒号") {
                return -1
            }
            let value_expr: i32 = self.parse_expression(0)
            if self._failed {
                return -1
            }
            names = val_push(names, name_tok.text)
            values = val_push(values, value_expr)
            if self.consume_symbol(",") {
                continue
            }
            running = false
        }
        if !self.expect_symbol("\}", "结构字面量缺少右大括号") {
            return -1
        }
        let span: ValkyrieSpan = ValkyrieSpan { start: start, stop: self.previous_stop() }
        return self.push_expression(StructLiteral {
            type_name: type_name,
            field_names: names,
            field_values: values
        }, span)
    }

    micro parse_primary_expression(mut self) -> i32 {
        let tok: ValToken = self.current()
        if tok.kind == "integer" {
            self.advance()
            return self.push_expression(IntegerLiteral { value: tok.text }, tok.span)
        }
        if tok.kind == "float" {
            self.advance()
            return self.push_expression(FloatLiteral { value: tok.text }, tok.span)
        }
        if tok.kind == "text" || tok.kind == "character" {
            self.advance()
            return self.push_expression(StringLiteral { value: tok.text }, tok.span)
        }
        if tok.kind == "identifier" {
            if tok.text == "true" {
                self.advance()
                return self.push_expression(BoolLiteral { value: true }, tok.span)
            }
            if tok.text == "false" {
                self.advance()
                return self.push_expression(BoolLiteral { value: false }, tok.span)
            }
            if tok.text == "null" || tok.text == "nil" {
                self.advance()
                return self.push_expression(NullLiteral, tok.span)
            }
            if tok.text == "if" {
                return self.parse_if_expression()
            }
            if tok.text == "match" {
                return self.parse_match_expression()
            }
            self.advance()
            let mut path: utf8 = tok.text
            while (self.is_symbol("::") || self.is_symbol("⸬")) && self.peek_at(1).kind == "identifier" {
                self.advance()
                let seg: ValToken = self.current()
                self.advance()
                path = path ++ "::" ++ seg.text
            }
            if self.is_struct_literal_ahead() {
                return self.parse_struct_literal(path, tok.span.start)
            }
            return self.push_expression(Name { path: path }, tok.span)
        }
        if tok.kind == "symbol" {
            if tok.text == "(" {
                self.advance()
                if self.is_symbol(")") {
                    self.advance()
                    let span: ValkyrieSpan = ValkyrieSpan { start: tok.span.start, stop: self.previous_stop() }
                    return self.push_expression(UnitLiteral, span)
                }
                let inner: i32 = self.parse_expression(0)
                if self._failed {
                    return -1
                }
                if !self.expect_symbol(")", "括号表达式缺少右括号") {
                    return -1
                }
                return inner
            }
            if tok.text == "[" {
                let open_tok: ValToken = self.current()
                self.advance()
                let mut elements: [i32] = []
                while !self._failed && !self.at_end() && !self.is_symbol("]") {
                    let element: i32 = self.parse_expression(0)
                    if self._failed {
                        return -1
                    }
                    elements = val_push(elements, element)
                    if self.consume_symbol(",") {
                        continue
                    }
                    break
                }
                if !self.expect_symbol("]", "数组字面量缺少右方括号") {
                    return -1
                }
                let span: ValkyrieSpan = ValkyrieSpan { start: open_tok.span.start, stop: self.previous_stop() }
                return self.push_expression(ArrayLiteral { elements: elements }, span)
            }
            if tok.text == "\{" {
                let block_id: i32 = self.parse_block()
                let span: ValkyrieSpan = ValkyrieSpan { start: tok.span.start, stop: self.previous_stop() }
                return self.push_expression(BlockExpr { block: block_id }, span)
            }
        }
        self.fail(tok, "VAL_PARSE_EXPRESSION", "此处需要表达式")
        return -1
    }

    micro parse_if_expression(mut self) -> i32 {
        let kw: ValToken = self.current()
        self.advance()
        let condition: i32 = self.parse_expression(0)
        if self._failed {
            return -1
        }
        let then_block: i32 = self.parse_block()
        if self._failed {
            return -1
        }
        let mut has_else: bool = false
        let mut else_block: i32 = -1
        if self.is_word("else") && self.peek_is_block_or_if() {
            self.advance()
            has_else = true
            if self.is_word("if") {
                let nested: i32 = self.parse_if_expression()
                if self._failed {
                    return -1
                }
                let span: ValkyrieSpan = self.expression_span(nested)
                else_block = self.push_block(ValkyrieBlock {
                    statements: [],
                    has_tail: true,
                    tail: nested,
                    span: span
                })
            }
            else {
                else_block = self.parse_block()
                if self._failed {
                    return -1
                }
            }
        }
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        return self.push_expression(IfExpr {
            condition: condition,
            then_block: then_block,
            has_else: has_else,
            else_block: else_block
        }, span)
    }

    # 以 std.data.parser 组合子框架解析单个 match 模式，并把 Green 树转换为 ValkyriePattern。
    micro parse_pattern(mut self) -> i32 {
        let start_tok: ValToken = self.current()
        let result: ParseRunResult = run_parser_from(self._pattern_grammar, self._parse_tokens, "pattern", self._cursor)
        if !result.ok {
            self.fail(start_tok, "VAL_PARSE_PATTERN", "match 分支需要模式")
            return -1
        }
        if result.next <= self._cursor {
            self.fail(start_tok, "VAL_PARSE_PATTERN", "match 模式未消费 token")
            return -1
        }
        let stop: usize = self._parse_tokens⁅result.next - 1⁆.stop
        let pattern: ValkyriePattern = val_pattern_from_tree(
            result.tree,
            result.root,
            self._parse_tokens,
            start_tok.span.start,
            stop
        )
        self._cursor = result.next
        let pattern_id: i32 = self._patterns.length() as i32
        self._patterns = val_push(self._patterns, pattern)
        return pattern_id
    }

    micro parse_match_expression(mut self) -> i32 {
        let kw: ValToken = self.current()
        self.advance()
        let scrutinee: i32 = self.parse_expression(0)
        if self._failed {
            return -1
        }
        if !self.expect_symbol("\{", "match 表达式缺少左大括号") {
            return -1
        }
        let mut arms: [i32] = []
        let mut running: bool = true
        while running && !self._failed && !self.at_end() {
            if self.is_symbol("\}") {
                running = false
            }
            else if self.is_word("else") {
                let else_tok: ValToken = self.current()
                self.advance()
                if !self.expect_symbol(":", "match else 分支缺少冒号") {
                    return -1
                }
                let body: i32 = self.parse_match_arm_body(else_tok.span.start)
                if self._failed {
                    return -1
                }
                let arm_id: i32 = self._match_arms.length() as i32
                let arm: ValkyrieMatchArm = ValkyrieMatchArm {
                    pattern: -1,
                    guard: -1,
                    body: body,
                    span: ValkyrieSpan { start: else_tok.span.start, stop: self.previous_stop() }
                }
                self._match_arms = val_push(self._match_arms, arm)
                arms = val_push(arms, arm_id)
            }
            else if self.is_word("case") {
                let case_tok: ValToken = self.current()
                self.advance()
                let pattern_id: i32 = self.parse_pattern()
                if self._failed {
                    return -1
                }
                let mut guard: i32 = -1
                if self.is_word("if") {
                    self.advance()
                    guard = self.parse_expression(0)
                    if self._failed {
                        return -1
                    }
                }
                if !self.expect_symbol(":", "match 分支缺少冒号") {
                    return -1
                }
                let body: i32 = self.parse_match_arm_body(case_tok.span.start)
                if self._failed {
                    return -1
                }
                let arm_id: i32 = self._match_arms.length() as i32
                let arm: ValkyrieMatchArm = ValkyrieMatchArm {
                    pattern: pattern_id,
                    guard: guard,
                    body: body,
                    span: ValkyrieSpan { start: case_tok.span.start, stop: self.previous_stop() }
                }
                self._match_arms = val_push(self._match_arms, arm)
                arms = val_push(arms, arm_id)
            }
            else {
                let tok: ValToken = self.current()
                self.fail(tok, "VAL_PARSE_MATCH", "match 体只允许 case 或 else 分支")
                return -1
            }
        }
        if self._failed {
            return -1
        }
        if !self.expect_symbol("\}", "match 表达式缺少右大括号") {
            return -1
        }
        let span: ValkyrieSpan = ValkyrieSpan { start: kw.span.start, stop: self.previous_stop() }
        return self.push_expression(MatchExpr { scrutinee: scrutinee, arms: arms }, span)
    }

    # match 分支体：块体直接解析；裸体按语句序列解析，直到下一个 case/else 或 match 的右大括号。
    micro parse_match_arm_body(mut self, start: usize) -> i32 {
        if self.is_symbol("\{") {
            let block_id: i32 = self.parse_block()
            if self._failed {
                return -1
            }
            let span: ValkyrieSpan = self._blocks⁅block_id as usize⁆.span
            return self.push_expression(BlockExpr { block: block_id }, span)
        }
        let mut stmt_ids: [i32] = []
        let mut has_tail: bool = false
        let mut tail: i32 = -1
        while !self._failed && !self.at_end() {
            if self.is_symbol("\}") || self.is_word("case") || self.is_word("else") {
                break
            }
            if self.consume_symbol(";") {
                continue
            }
            if self.is_word("let") {
                let stmt_id: i32 = self.parse_let_statement()
                if stmt_id >= 0 {
                    stmt_ids = val_push(stmt_ids, stmt_id)
                }
                continue
            }
            if self.is_word("return") {
                let stmt_id: i32 = self.parse_return_statement()
                if stmt_id >= 0 {
                    stmt_ids = val_push(stmt_ids, stmt_id)
                }
                continue
            }
            if self.is_word("if") {
                let stmt_id: i32 = self.parse_if_statement()
                if stmt_id >= 0 {
                    stmt_ids = val_push(stmt_ids, stmt_id)
                }
                continue
            }
            if self.is_word("while") {
                let stmt_id: i32 = self.parse_while_statement()
                if stmt_id >= 0 {
                    stmt_ids = val_push(stmt_ids, stmt_id)
                }
                continue
            }
            if self.is_word("break") {
                let tok: ValToken = self.current()
                self.advance()
                self.consume_symbol(";")
                stmt_ids = val_push(stmt_ids, self.push_statement(Break, tok.span))
                continue
            }
            if self.is_word("continue") {
                let tok: ValToken = self.current()
                self.advance()
                self.consume_symbol(";")
                stmt_ids = val_push(stmt_ids, self.push_statement(Continue, tok.span))
                continue
            }
            let stmt_start_tok: ValToken = self.current()
            let lhs: i32 = self.parse_expression(0)
            if self._failed {
                return -1
            }
            if self.is_assignment_operator() {
                let op_tok: ValToken = self.current()
                self.advance()
                let rhs: i32 = self.parse_expression(0)
                if self._failed {
                    return -1
                }
                let span: ValkyrieSpan = ValkyrieSpan {
                    start: stmt_start_tok.span.start,
                    stop: self.previous_stop()
                }
                let sid: i32 = self.push_statement(Assign { target: lhs, op: op_tok.text, value: rhs }, span)
                stmt_ids = val_push(stmt_ids, sid)
                self.consume_symbol(";")
                continue
            }
            if self.consume_symbol(";") {
                let span: ValkyrieSpan = ValkyrieSpan { start: stmt_start_tok.span.start, stop: self.previous_stop() }
                let sid: i32 = self.push_statement(Expr { expr: lhs }, span)
                stmt_ids = val_push(stmt_ids, sid)
                continue
            }
            if self.is_symbol("\}") || self.is_word("case") || self.is_word("else") {
                tail = lhs
                has_tail = true
                continue
            }
            let span: ValkyrieSpan = ValkyrieSpan { start: stmt_start_tok.span.start, stop: self.previous_stop() }
            let sid: i32 = self.push_statement(Expr { expr: lhs }, span)
            stmt_ids = val_push(stmt_ids, sid)
        }
        if self._failed {
            return -1
        }
        let block_span: ValkyrieSpan = ValkyrieSpan { start: start, stop: self.previous_stop() }
        let block_id: i32 = self.push_block(ValkyrieBlock {
            statements: stmt_ids,
            has_tail: has_tail,
            tail: tail,
            span: block_span
        })
        return self.push_expression(BlockExpr { block: block_id }, block_span)
    }
}

micro val_type_text_delimiter(text: utf8) -> bool {
    let delimiters: [utf8] = [
        ",", "\{", "\}", "=", ";", "->", "=>", ":", "..",
        "⁅", "⁆", ".", "?", ">=", "<=", "==", "!=",
        "+", "-", "*", "/", "%", "&&", "||", "|", "&", "!"
    ]
    let mut index: usize = 0
    while index < delimiters.length() {
        if delimiters⁅index⁆ == text {
            return true
        }
        index = index + 1
    }
    return false
}

micro valkyrie_attach_path(diagnostic: ValkyrieDiagnostic, path: utf8) -> ValkyrieDiagnostic {
    return valkyrie_diagnostic_with_path(diagnostic, path)
}

micro parse_valkyrie(path: utf8, source: utf8) -> ValkyrieParseResult<ValkyrieModule> {
    match lex_valkyrie(source) {
        case Fine(tokens):
            let mut parser: ValkyrieParser = ValkyrieParser::new(path, source, tokens)
            let module: ValkyrieModule = parser.parse_module()
            if parser.failed() {
                return Fail(valkyrie_attach_path(parser.diagnostic(), path))
            }
            return Fine(module)
        case Fail(diagnostic):
            return Fail(valkyrie_attach_path(diagnostic, path))
    }
}

micro parse_valkyrie_source(source: utf8) -> ValkyrieParseResult<ValkyrieModule> {
    return parse_valkyrie("<source>", source)
}

micro lex_valkyrie_tokens(source: utf8) -> ValkyrieParseResult<[ValToken]> {
    return lex_valkyrie(source)
}
