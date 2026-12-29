namespace vutex;

using std.diagnostic.{Diagnostic, Severity, Span, Warning, new_span};

# vutex 适配器内 TeX 装配诊断：文法/词法缺陷归 `std.data.text.tex`；本层只登记
# 未收录命令/环境的降级提示。

enums TexDiagnostic {

    BuildUnknownCommand
    BuildUnknownEnvironment
}

micro tex_diagnostic_code(kind: TexDiagnostic) -> utf8 {
    match kind {
        case BuildUnknownCommand: "tex.build.unknown_command"
        case BuildUnknownEnvironment: "tex.build.unknown_environment"
    }
}

micro tex_diagnostic_severity(kind: TexDiagnostic) -> Severity {
    match kind {
        case BuildUnknownCommand: Warning
        case BuildUnknownEnvironment: Warning
    }
}

micro tex_diagnostic_message(kind: TexDiagnostic) -> utf8 {
    match kind {
        case BuildUnknownCommand: "command outside the supported subset, kept as plain symbol"
        case BuildUnknownEnvironment: "environment outside the supported subset, kept as a matrix grid"
    }
}

micro tex_diagnostic(kind: TexDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: tex_diagnostic_code(kind),
        severity: tex_diagnostic_severity(kind),
        message: tex_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro tex_diagnostic_related(kind: TexDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: tex_diagnostic_code(kind),
        severity: tex_diagnostic_severity(kind),
        message: tex_diagnostic_message(kind),
        span: span,
        related: related
    }
}
