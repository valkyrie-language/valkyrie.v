namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

# Isomorphic to Rust `std-data::text::valkyrie::cst`.

enums ValSyntaxKind {
    Root
    Statement
    Trivia
    Error
}

unite ValCstElement {
    [constructor]
    Trivia {
        text: utf8
        span: ValkyrieSpan
    }
    [constructor]
    Statement {
        leading: utf8
        # Index into accompanying AST statement list (full RootStatement attach later).
        statement_index: i32
        trailing: utf8
    }
    [constructor]
    Error {
        message: utf8
        text: utf8
        span: ValkyrieSpan
    }
}

structure ValCstFile {
    elements: [ValCstElement]
}

micro empty_val_cst_file() -> ValCstFile {
    return ValCstFile {
        elements: []
    }
}
