namespace std.data.text.tex;

using std.diagnostic::{Diagnostic, Severity, Span, Error, Warning, new_span};

# tex 包唯一诊断码表：变体决定稳定 code、严重度与展示文案。
enums TexDiagnostic {
    LexBinarySource
    LexIllegalCodePoint
    BuildBinarySource
    BuildUnknownCommand
    BuildUnknownEnvironment
    ParseUnclosedDelimiter
    ParseUnclosedEnvironment
    ParseMissingAtom
    ParseDepthExceeded
    ParseUnclosedGroup
    ParseStrayClose
    ParseScriptWithoutBase
    ParseDuplicateScript
}

micro tex_diagnostic_code(kind: TexDiagnostic) -> utf8 {
    match kind {
        case LexBinarySource: "tex.lex.binary_source"
        case LexIllegalCodePoint: "tex.lex.illegal_code_point"
        case BuildBinarySource: "tex.build.binary_source"
        case BuildUnknownCommand: "tex.build.unknown_command"
        case BuildUnknownEnvironment: "tex.build.unknown_environment"
        case ParseUnclosedDelimiter: "tex.parse.unclosed_delimiter"
        case ParseUnclosedEnvironment: "tex.parse.unclosed_environment"
        case ParseMissingAtom: "tex.parse.missing_atom"
        case ParseDepthExceeded: "tex.parse.depth_exceeded"
        case ParseUnclosedGroup: "tex.parse.unclosed_group"
        case ParseStrayClose: "tex.parse.stray_close"
        case ParseScriptWithoutBase: "tex.parse.script_without_base"
        case ParseDuplicateScript: "tex.parse.duplicate_script"
    }
}

micro tex_diagnostic_severity(kind: TexDiagnostic) -> Severity {
    match kind {
        case LexBinarySource: Error
        case LexIllegalCodePoint: Warning
        case BuildBinarySource: Error
        case BuildUnknownCommand: Warning
        case BuildUnknownEnvironment: Warning
        case ParseUnclosedDelimiter: Error
        case ParseUnclosedEnvironment: Error
        case ParseMissingAtom: Error
        case ParseDepthExceeded: Error
        case ParseUnclosedGroup: Error
        case ParseStrayClose: Error
        case ParseScriptWithoutBase: Error
        case ParseDuplicateScript: Error
    }
}

micro tex_diagnostic_message(kind: TexDiagnostic) -> utf8 {
    match kind {
        case LexBinarySource: "binary source is not TeX math input"
        case LexIllegalCodePoint: "code point outside the TeX math subset"
        case BuildBinarySource: "binary source is not TeX math input"
        case BuildUnknownCommand: "command outside the supported subset, kept as plain symbol"
        case BuildUnknownEnvironment: "environment outside the supported subset, kept as a matrix grid"
        case ParseUnclosedDelimiter: "delimited group misses its right delimiter"
        case ParseUnclosedEnvironment: "environment misses its end command"
        case ParseMissingAtom: "script or command expects an atom"
        case ParseDepthExceeded: "group nesting exceeds the depth budget"
        case ParseUnclosedGroup: "group misses its close brace"
        case ParseStrayClose: "close brace without an open group"
        case ParseScriptWithoutBase: "script marker without a base atom"
        case ParseDuplicateScript: "script slot already assigned on this base"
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
