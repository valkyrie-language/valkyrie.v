namespace vutex;

using std.data::{DataOutcome, data_outcome_value_or, new_data_source_identity};
using std.data.text.{TextSource, text_source_new};
using vutex::{MathNode, math_default_font, math_emit_svg, math_row, math_typeset, tex_parse_document};
using document.vector::{svg_document, svg_rect, svg_text};

micro tex_parse_fixture(text: utf8) -> DataOutcome<MathNode> {
    let source: TextSource = text_source_new(new_data_source_identity(811, "tex.test"), 0, text)
    return tex_parse_document(source)
}

micro tex_svg_of(source: utf8) -> utf8 {
    let outcome: DataOutcome<MathNode> = tex_parse_fixture(source)
    let node: MathNode = data_outcome_value_or(outcome, math_row([]))
    return math_emit_svg(math_typeset(node, math_default_font()), math_default_font())
}

[test]
micro snapshot_tex_script() -> unit {
    let expected: utf8 = svg_document(25.5, 21.0,
        svg_text(4.0, 15.0, "x", "#000000", 10.0)
        + svg_text(14.0, 10.0, "2", "#000000", 7.5))
    if !tex_svg_of("x^{2}").equals(expected) {
        panic("script svg snapshot matches")
    }
}

[test]
micro snapshot_tex_frac() -> unit {
    let expected: utf8 = svg_document(18.0, 30.5,
        svg_text(4.0, 12.0, "1", "#000000", 10.0)
        + svg_rect(4.0, 14.0, 10.0, 0.5, "#000000")
        + svg_text(4.0, 22.5, "x", "#000000", 10.0))
    if !tex_svg_of("\\frac{1}{x}").equals(expected) {
        panic("frac svg snapshot matches")
    }
}

[test]
micro snapshot_tex_sqrt() -> unit {
    let expected: utf8 = svg_document(29.0, 18.5,
        svg_text(4.0, 12.5, "√", "#000000", 10.0)
        + svg_rect(15.0, 4.0, 10.0, 0.5, "#000000")
        + svg_text(15.0, 12.5, "a", "#000000", 10.0))
    if !tex_svg_of("\\sqrt{a}").equals(expected) {
        panic("sqrt svg snapshot matches")
    }
}

[test]
micro snapshot_greek_row() -> unit {
    let expected: utf8 = svg_document(43.0, 18.0,
        svg_text(4.0, 12.0, "α", "#000000", 10.0)
        + svg_text(16.5, 12.0, "+", "#000000", 10.0)
        + svg_text(29.0, 12.0, "β", "#000000", 10.0))
    if !tex_svg_of("\\alpha+\\beta").equals(expected) {
        panic("greek row svg snapshot matches")
    }
}

[test]
micro unclosed_group_keeps_value_with_diagnostic() -> unit {
    let outcome: DataOutcome<MathNode> = tex_parse_fixture("\\frac\{1")
    let diagnostics: [Diagnostic] = data_outcome_diagnostics(outcome)
    if diagnostics.length() == 0 {
        panic("unclosed group reports a diagnostic")
    }
    if !diagnostics⁅0⁆.code.equals("tex.parse.unclosed_group") {
        panic("diagnostic carries the unclosed group code")
    }
}

[test]
micro unknown_command_degrades_visibly() -> unit {
    let outcome: DataOutcome<MathNode> = tex_parse_fixture("\\unknown{x}")
    let diagnostics: [Diagnostic] = data_outcome_diagnostics(outcome)
    let mut found: bool = false
    let mut index: usize = 0
    while index < diagnostics.length() {
        if diagnostics⁅index⁆.code.equals("tex.build.unknown_command") {
            found = true
        }
        index = index + 1
    }
    if !found {
        panic("unknown command reports a build diagnostic")
    }
    let svg: utf8 = tex_svg_of("\\unknown{x}")
    if !svg.equals(tex_svg_of("unknown{x}")) {
        panic("unknown command degrades to its name as visible symbols")
    }
}

[test]
micro duplicate_script_slot_reports() -> unit {
    let outcome: DataOutcome<MathNode> = tex_parse_fixture("x^1^2")
    let diagnostics: [Diagnostic] = data_outcome_diagnostics(outcome)
    let mut found: bool = false
    let mut index: usize = 0
    while index < diagnostics.length() {
        if diagnostics⁅index⁆.code.equals("tex.parse.duplicate_script") {
            found = true
        }
        index = index + 1
    }
    if !found {
        panic("duplicate script slot reports a parse diagnostic")
    }
}

[test]
micro environment_matrix_snapshot() -> unit {
    let expected: utf8 = svg_document(46.0, 32.0,
        svg_text(4.0, 12.0, "a", "#000000", 10.0)
        + svg_text(32.0, 12.0, "b", "#000000", 10.0)
        + svg_text(4.0, 26.0, "cc", "#000000", 10.0)
        + svg_text(32.0, 26.0, "d", "#000000", 10.0))
    if !tex_svg_of("\\begin{matrix} a & b \\\\ cc & d \\end{matrix}").equals(expected) {
        panic("matrix environment svg snapshot matches")
    }
}

[test]
micro big_op_limits_snapshot() -> unit {
    let expected: utf8 = svg_document(22.0, 37.0,
        svg_text(7.25, 10.0, "n", "#000000", 7.5)
        + svg_text(4.0, 22.7, "∑", "#000000", 14.0)
        + svg_text(7.25, 31.5, "i", "#000000", 7.5))
    if !tex_svg_of("\\sum_{i}^{n}").equals(expected) {
        panic("big op limits svg snapshot matches")
    }
}

[test]
micro delimited_snapshot() -> unit {
    let expected: utf8 = svg_document(63.0, 30.5,
        svg_text(4.0, 22.0, "(", "#000000", 22.5)
        + svg_text(26.5, 12.0, "1", "#000000", 10.0)
        + svg_rect(26.5, 14.0, 10.0, 0.5, "#000000")
        + svg_text(26.5, 22.5, "x", "#000000", 10.0)
        + svg_text(36.5, 22.0, ")", "#000000", 22.5))
    if !tex_svg_of("\\left( \\frac{1}{x} \\right)").equals(expected) {
        panic("delimited svg snapshot matches")
    }
}

[test]
micro aligned_snapshot() -> unit {
    let expected: utf8 = svg_document(48.0, 32.0,
        svg_text(4.0, 12.0, "aa", "#000000", 10.0)
        + svg_text(24.0, 12.0, "=b", "#000000", 10.0)
        + svg_text(14.0, 26.0, "c", "#000000", 10.0)
        + svg_text(24.0, 26.0, "=dd", "#000000", 10.0))
    if !tex_svg_of("\\begin{aligned} aa &= b \\\\ c &= dd \\end{aligned}").equals(expected) {
        panic("aligned environment svg snapshot matches")
    }
}

[test]
micro unknown_environment_degrades_with_diagnostic() -> unit {
    let outcome: DataOutcome<MathNode> = tex_parse_fixture("\\begin{wild} a \\end{wild}")
    let diagnostics: [Diagnostic] = data_outcome_diagnostics(outcome)
    let mut found: bool = false
    let mut index: usize = 0
    while index < diagnostics.length() {
        if diagnostics⁅index⁆.code.equals("tex.build.unknown_environment") {
            found = true
        }
        index = index + 1
    }
    if !found {
        panic("unknown environment reports a build diagnostic")
    }
}

[test]
micro unclosed_delimiter_reports() -> unit {
    let outcome: DataOutcome<MathNode> = tex_parse_fixture("\\left( x")
    let diagnostics: [Diagnostic] = data_outcome_diagnostics(outcome)
    let mut found: bool = false
    let mut index: usize = 0
    while index < diagnostics.length() {
        if diagnostics⁅index⁆.code.equals("tex.parse.unclosed_delimiter") {
            found = true
        }
        index = index + 1
    }
    if !found {
        panic("unclosed delimiter reports a parse diagnostic")
    }
}

[test]
micro render_is_deterministic() -> unit {
    if !tex_svg_of("\\frac{a_{1}}{\\sqrt{b}}+c^{2}").equals(tex_svg_of("\\frac{a_{1}}{\\sqrt{b}}+c^{2}")) {
        panic("same source renders the same bytes")
    }
}
