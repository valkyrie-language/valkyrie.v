namespace nyar.language.valkyrie.test;

using nyar;
using nyar.language.valkyrie;
using std.types.{Option, Some, None};
using std.collection.{ArrayList};
using std.text.{encode_char_as_utf8};
using std.data.{new_data_source_identity};
using std.data.text.{new_syntax_tree_view, text_source_new};
using std.data.text.valkyrie::{parse_valkyrie_document};

# 构造带正式 arch_tag Session option 的输入；with_arch=false 表示 Session 未提供目标输入。
micro p24_macro_input(revision: u64, text: utf8, arch: utf8, with_arch: bool) -> SessionInput {
    let root: SessionSource = SessionSource {
        file: SessionFileId { package_id: "app", path: "source/main.v" }, version: 1, text: text
    }
    let mut options_list: ArrayList<SessionOption> = ArrayList::new(0)
    if with_arch {
        options_list.push(SessionOption { name: "arch_tag", value: arch })
    }
    return SessionInput {
        link_sources: [],
        demand: FullCheck,
        revision: revision, packages: ["app"], sources: [root],
        edges: [], options: options_list.to_array()
    }
}

micro p24_run_parse(input: SessionInput, mut parses: ValkyrieParseStore) -> StageQueryResult {
    let mut files: SessionSourceIndex = SessionSourceIndex::new()
    if !session_index_input(input, files) {
        panic("session input index must build")
    }
    let reads: SessionReads = SessionReads::new(input, files)
    return valkyrie_parse_source(reads, SessionFileId { package_id: "app", path: "source/main.v" }, parses)
}

micro p24_fixture_source() -> utf8 {
    return r"""namespace app;
# 前置中文注释 π 确保字节坐标与码点坐标分离
<% match arch %>
<% case "x86_64" %>
micro alpha() -> i32 { return 1 }
micro beta() -> i32 { return 2 }
<% case "arm" %>
micro gamma() -> i32 { return 3 }
<% else %>
micro delta() -> i32 { return 4 }
micro epsilon() -> i32 { return 5 }
micro zeta() -> i32 { return 6 }
<% end match %>
"""
}

# 1. Session 正式展开 match arch + 无壳声明进入模块收集 + arch_tag 观察与失效（x86_64 / arm / 未知 arch 走 else）。
micro p24_probe_target_session() -> i64 {
    let src: utf8 = p24_fixture_source()
    let mut parses: ValkyrieParseStore = ValkyrieParseStore::new()
    let in_x86: SessionInput = p24_macro_input(1, src, "x86_64", true)
    let r_x86: StageQueryResult = p24_run_parse(in_x86, parses)
    if r_x86.diagnostics.length() != 0 { return -1 }
    let m_x86_opt = parses.resolve(SessionFileId { package_id: "app", path: "source/main.v" }, r_x86.reference)
    if m_x86_opt.is_none() { return -2 }
    let m_x86 = m_x86_opt.unwrap()
    if m_x86.functions.length() != 2 { return -3 }
    let obs: SessionObservations = r_x86.observations
    if obs.options.length() != 1 || obs.options⁅0⁆.name != "arch_tag" { return -4 }
    if !obs.matches(in_x86) { return -5 }
    let in_arm: SessionInput = p24_macro_input(2, src, "arm", true)
    if obs.matches(in_arm) { return -6 }
    # x86_64 与 arm 分支选择必须产生不同模块（2 个 vs 1 个函数），证明不是硬编码结果
    let r_arm: StageQueryResult = p24_run_parse(in_arm, parses)
    if r_arm.diagnostics.length() != 0 { return -7 }
    let m_arm = parses.resolve(SessionFileId { package_id: "app", path: "source/main.v" }, r_arm.reference).unwrap()
    if m_arm.functions.length() != 1 { return -8 }

    # 未知 arch（不在任何 case 中）走 else 分支 3 个函数
    let r_unknown: StageQueryResult = p24_run_parse(p24_macro_input(3, src, "riscv64", true), parses)
    if r_unknown.diagnostics.length() != 0 { return -9 }
    let m_unknown = parses.resolve(SessionFileId { package_id: "app", path: "source/main.v" }, r_unknown.reference).unwrap()
    if m_unknown.functions.length() != 3 { return -10 }
    # 32 位标签 x86 不在 case 中时走 else（与 pointer_width.v 的 case 标签语义一致：x86_64 走 64 位 else，x86/wasm32 走 32 位 case）
    let r_x86_32: StageQueryResult = p24_run_parse(p24_macro_input(4, src, "x86", true), parses)
    if r_x86_32.diagnostics.length() != 0 { return -11 }
    # 同一原始 CST 视图复用：对同一 view 分别以不同目标展开，原文树不改写而展开文本语义切换
    let orig_snap = text_source_new(new_data_source_identity(70, "p24-cst-reuse"), 0, src)
    match parse_valkyrie_document("<p24-cst-reuse>", orig_snap) {
        case Fine(cdoc):
            match new_syntax_tree_view(cdoc.cst, cdoc.source) {
                case Some(cview):
                    let ex_x64: ValkyrieMacroExpansion = valkyrie_macro_expand_for_target(cview, Some("x86_64"))
                    let ex_arm: ValkyrieMacroExpansion = valkyrie_macro_expand_for_target(cview, Some("arm"))
                    if ex_x64.diagnostics.length() != 0 || ex_arm.diagnostics.length() != 0 { return -12 }
                    if ex_x64.expanded_text == ex_arm.expanded_text { return -13 }
                    if ex_x64.residual_insertions != 0 || ex_arm.residual_insertions != 0 { return -14 }
                    if cview.source.text != src { return -15 }
                case None:
                    return -16
            }
        case Partial(cd):
            return -17
        case Failed(cfd):
            return -18
    }
    return 42
}

# 2. 普通源码（无宏 match）不观察 arch_tag：改 arch_tag 不影响观测有效性。
micro p24_probe_plain_source_not_observing_arch() -> i64 {
    let plain: utf8 = r"""namespace app;
# 注释中写 <% match arch %> 也不触发目标读取
let label: utf8 = "arch_tag"
micro plain_fn() -> i32 { return 1 }
"""
    let mut parses: ValkyrieParseStore = ValkyrieParseStore::new()
    let r1: StageQueryResult = p24_run_parse(p24_macro_input(1, plain, "x86_64", true), parses)
    if r1.diagnostics.length() != 0 { return -1 }
    if r1.observations.options.length() != 0 { return -2 }
    if !r1.observations.matches(p24_macro_input(2, plain, "wasm32", true)) { return -3 }
    return 42
}

# 3. 原样字符串与注释里的 `<% match arch %>` 不展开；缺 arch_tag 时匹配指令给出精确 missing_target 诊断。
micro p24_probe_raw_string_and_missing_target() -> i64 {
    let q: utf8 = encode_char_as_utf8('"')
    let q3: utf8 = q + q + q
    let raw_literal: utf8 = r"""namespace app;
# <% match arch %> in comment
micro raw_holder() -> utf8 { return """ + q3 + r"""
<% match arch %>
<% case "x86_64" %>
micro injected() -> i32 { return 99 }
<% end match %>
""" + q3 + r""" }
"""
    let snap = text_source_new(new_data_source_identity(71, "p24-raw"), 0, raw_literal)
    match parse_valkyrie_document("<p24-raw>", snap) {
        case Fine(doc):
            match new_syntax_tree_view(doc.cst, doc.source) {
                case Some(view):
                    if valkyrie_macro_uses_target(view) { return -1 }
                    let e: ValkyrieMacroExpansion = valkyrie_macro_expand(view)
                    if e.diagnostics.length() != 0 || e.source_changed { return -2 }
                    if e.replacements.length() != 0 || e.residual_insertions != 0 { return -3 }
                case None:
                    return -4
            }
        case Partial(doc):
            return -5
        case Failed(d):
            return -6
    }
    # Session 未提供 arch_tag 时：match arch 报 missing_target 且 span 精确落在指令字节区间（前面有中文注释）
    let clean_src: utf8 = r"""# 中文前缀 π
<% match arch %>
<% case "x86_64" %>
micro a() -> i32 { return 1 }
<% end match %>
"""
    let mut parses: ValkyrieParseStore = ValkyrieParseStore::new()
    let r_missing: StageQueryResult = p24_run_parse(p24_macro_input(9, clean_src, "", false), parses)
    if r_missing.diagnostics.length() == 0 { return -7 }
    let d0 = r_missing.diagnostics⁅0⁆
    if d0.code != "valkyrie.macro.missing_target" { return -8 }
    if d0.location.is_none() { return -9 }
    let loc = d0.location.unwrap()
    let expected_start: usize = (r"""# 中文前缀 π
""").byte_length()
    let expected_end: usize = expected_start + ("<% match arch %>").byte_length()
    if loc.start != expected_start || loc.end != expected_end { return -10 }
    if !parses.resolve(SessionFileId { package_id: "app", path: "source/main.v" }, r_missing.reference).is_none() { return -11 }
    return 42
}

# 4. 未闭合引用/阶段错位、无匹配引用的插入：报错且不留未展开残留。
micro p24_probe_stage_and_unmatched_errors() -> i64 {
    let bad_src: utf8 = r"""namespace app;
micro before() -> i32 { return 1 }
<% foo %>
<% case "x86_64" %>
"""
    let snap = text_source_new(new_data_source_identity(72, "p24-bad"), 0, bad_src)
    match parse_valkyrie_document("<p24-bad>", snap) {
        case Fine(doc):
            match new_syntax_tree_view(doc.cst, doc.source) {
                case Some(view):
                    let e: ValkyrieMacroExpansion = valkyrie_macro_expand_for_target(view, Some("x86_64"))
                    let mut saw_unquote: bool = false
                    let mut saw_directive: bool = false
                    let mut i: usize = 0
                    while i < e.diagnostics.length() {
                        if e.diagnostics⁅i⁆.code == "valkyrie.macro.unmatched_unquote" { saw_unquote = true }
                        if e.diagnostics⁅i⁆.code == "valkyrie.macro.unmatched_directive" { saw_directive = true }
                        i = i + 1
                    }
                    if !saw_unquote || !saw_directive { return -1 }
                    if e.residual_insertions != 0 { return -2 }
                case None:
                    return -3
            }
        case Partial(doc):
            return -4
        case Failed(d):
            return -5
    }
    # 纯 quote/unquote 深度函数核对：嵌套引用深度+1、匹配 unquote 抵消一层，回到 0 深度以下拒绝，引用内插入只在同层求值
    if macro_quote_enter(1) != 2 { return -6 }
    if macro_unquote_leave(0).is_some() { return -7 }
    if macro_unquote_leave(2).unwrap() != 1 { return -8 }
    if !macro_insertion_evaluates_here(2, 2) || macro_insertion_evaluates_here(2, 1) || macro_insertion_evaluates_here(0, 0) { return -9 }
    return 42
}

# 5. 卫生宏身份：同一展开器两次展开产生不同 expansion_serial 与绑定身份；宏局部、自由引用、调用方绑定分属各自身份域。
micro p24_probe_hygiene_serials() -> i64 {
    let src: utf8 = r"""namespace sample;
macro plain_m(macro x: i32) -> i32 { return x }
"""
    let snap = text_source_new(new_data_source_identity(73, "p24-hyg"), 0, src)
    match parse_valkyrie_document("<p24-hyg>", snap) {
        case Fine(doc):
            match new_syntax_tree_view(doc.cst, doc.source) {
                case Some(view):
                    let mut expander: ValkyrieMacroExpander = ValkyrieMacroExpander::new()
                    let e1: ValkyrieMacroExpansion = expander.expand(view, None)
                    let e2: ValkyrieMacroExpansion = expander.expand(view, None)
                    if e1.expansion_serial == e2.expansion_serial { return -1 }
                    if e1.bindings.length() != 1 || e2.bindings.length() != 1 { return -2 }
                    if e1.bindings⁅0⁆.binding_serial == e2.bindings⁅0⁆.binding_serial { return -3 }
                    if e1.bindings⁅0⁆.requires_at { return -4 }
                    let local_a = macro_hygienic_local_binding("tmp", e1.expansion_serial)
                    let local_b = macro_hygienic_local_binding("tmp", e2.expansion_serial)
                    if local_a.owner_serial == local_b.owner_serial { return -5 }
                    let free_ref = macro_hygienic_free_reference_binding("tmp", local_a.owner_serial)
                    let caller_ref = macro_hygienic_caller_binding("tmp", local_b.owner_serial)
                    if free_ref.owner_serial != local_a.owner_serial { return -6 }
                    if caller_ref.owner_serial != local_b.owner_serial { return -7 }
                case None:
                    return -8
            }
        case Partial(doc):
            return -9
        case Failed(d):
            return -10
    }
    return 42
}

[test]
micro `P2.4 target macro session expansion, invalidation, hygiene and counterexamples`() {
    if p24_probe_target_session() != 42 { panic("p24 target session probe failed") }
    if p24_probe_plain_source_not_observing_arch() != 42 { panic("p24 plain source invalidation probe failed") }
    if p24_probe_raw_string_and_missing_target() != 42 { panic("p24 raw string or missing target probe failed") }
    if p24_probe_stage_and_unmatched_errors() != 42 { panic("p24 stage and unmatched counterexample failed") }
    if p24_probe_hygiene_serials() != 42 { panic("p24 hygiene serial probe failed") }
}

# 5. 批编译入口使用目标参数：显式 Some(arch) 展开后经同一 parse 入口收集分支声明；None 给精确 missing_target。
micro p24_probe_batch_target_macro() -> i64 {
    let src: utf8 = p24_fixture_source()
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "app", path: "source/main.v", source: src }
    let with_target: ValkyrieCompileResult = valkyrie_run_frontend_with_target([unit], Some("x86_64"))
    if !with_target.success { return -1 }
    let without_target: ValkyrieCompileResult = valkyrie_run_frontend_with_target([unit], None)
    if without_target.success { return -2 }
    if without_target.error.code != "valkyrie.macro.missing_target" { return -3 }
    return 42
}
