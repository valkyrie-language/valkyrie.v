namespace std.data.binary.wasm;

using std.diagnostic::{Diagnostic, Severity, Span, Error, new_span};

# 二进制 wasm 缺陷诊断：code 固定，展示文案为运行期拼接，以载荷承载。
unite WasmDiagnostic {
    [constructor]
    Defect { detail: utf8 }
}

micro wasm_diagnostic_code(kind: WasmDiagnostic) -> utf8 {
    match kind {
        case Defect(_): "std.data.binary.wasm.defect"
    }
}

micro wasm_diagnostic_severity(kind: WasmDiagnostic) -> Severity {
    match kind {
        case Defect(_): Error
    }
}

micro wasm_diagnostic_message(kind: WasmDiagnostic) -> utf8 {
    match kind {
        case Defect(payload): payload.detail
    }
}

micro wasm_diagnostic(kind: WasmDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: wasm_diagnostic_code(kind),
        severity: wasm_diagnostic_severity(kind),
        message: wasm_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro wasm_diagnostic_related(kind: WasmDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: wasm_diagnostic_code(kind),
        severity: wasm_diagnostic_severity(kind),
        message: wasm_diagnostic_message(kind),
        span: span,
        related: related
    }
}
