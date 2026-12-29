namespace std.data.text.valkyrie.test;

using std.data.{DataOutcome, new_data_source_identity};
using std.data.text.valkyrie;
using std.data.text.{
    SyntaxNode, SyntaxTreeView, TextSource, text_source_new,
    syntax_node_validate_lengths, syntax_node_locate
};

micro recovery_text_source(text: utf8) -> TextSource {
    return text_source_new(new_data_source_identity(81, "valkyrie-recovery-test"), 0, text)
}

micro assert_lossless_written(document: ValkyrieParsedDocument, expected: utf8) -> unit {
    match write_valkyrie_document_cst(document) {
        case Fine(written):
            if written != expected {
                std::types::panic("CST writer must reproduce the damaged source byte for byte")
            }
        case Partial(written, diagnostics):
            if written != expected {
                std::types::panic("CST writer must reproduce the damaged source byte for byte")
            }
        case Failed(diagnostics):
            std::types::panic("bound CST snapshot must always be losslessly writable")
    }
}

micro count_missing(node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>) -> i32 {
    match node {
        case Node(kind, text_length, children):
            let mut total: i32 = 0
            let mut index: usize = 0
            while index < children.length() {
                total = total + count_missing(children⁅index⁆)
                index = index + 1
            }
            return total
        case Missing(text_length, reason):
            return 1
        else:
            return 0
    }
}

micro count_poison(node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>) -> i32 {
    match node {
        case Node(kind, text_length, children):
            let mut total: i32 = 0
            let mut index: usize = 0
            while index < children.length() {
                total = total + count_poison(children⁅index⁆)
                index = index + 1
            }
            return total
        case Poison(text_length, children, reason):
            return 1
        else:
            return 0
    }
}

[test]
micro document_parser_recovers_multiple_declarations_and_preserves_source() -> unit {
    let text: utf8 = r"namespace sample;" ++ "\n"
        ++ r"let broken: i32 = )" ++ "\n"
        ++ r"let after_one: i32 = 1" ++ "\n"
        ++ r"let broken_two: i32 = )" ++ "\n"
        ++ r"micro good() -> i32 { return 1 }" ++ "\n"
    let source: TextSource = recovery_text_source(text)
    match parse_valkyrie_document("recovery.val", source) {
        case Partial(document):
            if document.diagnostics.length() < 2 {
                std::types::panic("both broken declarations must produce diagnostics")
            }
            if document.module.constants.length() != 1 || document.module.constants⁅0⁆.name.name != "after_one" {
                std::types::panic("the valid declaration between failures must remain queryable")
            }
            if document.module.functions.length() != 1 || document.module.functions⁅0⁆.name.name != "good" {
                std::types::panic("the declaration after the second failure must remain queryable")
            }
            if !syntax_node_validate_lengths::<ValkyrieTokenKind, ValkyrieSyntaxKind>(document.cst.root) {
                std::types::panic("lossless recovery tree must have valid relative lengths")
            }
            let root: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind> = document.cst.root
            match root {
                case Node(kind, text_length, children):
                    if text_length != text.length() {
                        std::types::panic("document root must cover the whole source length")
                    }
                    if count_missing(root) < 1 {
                        std::types::panic("missing items must be attached under their parent node")
                    }
                    if count_poison(root) < 1 {
                        std::types::panic("recovered broken segments must be wrapped in Poison nodes")
                    }
                case Token(kind, text_length):
                    std::types::panic("document root must be a node")
                else:
                    std::types::panic("document root must be a node")
            }
            match syntax_node_locate::<ValkyrieTokenKind, ValkyrieSyntaxKind>(root, []) {
                case Some(span):
                    if span.start != 0 || span.end != text.length() {
                        std::types::panic("root locate must cover the whole source")
                    }
                case None:
                    std::types::panic("root node must be locatable")
            }
            assert_lossless_written(document, text)
        case Fine(document):
            std::types::panic("damaged source must not return Fine")
        case Failed(diagnostics):
            std::types::panic("damaged source with later valid declarations must return Partial")
    }
}

[test]
micro document_parser_records_missing_namespace_close_and_writes_source() -> unit {
    let text: utf8 = r"namespace open_scope {" ++ "\n"
        ++ r"let kept: i32 = 1" ++ "\n"
    let source: TextSource = recovery_text_source(text)
    match parse_valkyrie_document("missing_close.val", source) {
        case Partial(document):
            if document.diagnostics.length() == 0
                || document.diagnostics⁅document.diagnostics.length() - 1⁆.code != "valkyrie.parse.namespace_close" {
                std::types::panic("unclosed namespace must report a namespace close diagnostic")
            }
            if document.module.constants.length() != 1 {
                std::types::panic("declarations before the missing close must remain queryable")
            }
            if !syntax_node_validate_lengths::<ValkyrieTokenKind, ValkyrieSyntaxKind>(document.cst.root) {
                std::types::panic("tree lengths must stay valid with a missing close brace")
            }
            assert_lossless_written(document, text)
        case Fine(document):
            std::types::panic("unclosed namespace must not return Fine")
        case Failed(diagnostics):
            std::types::panic("unclosed namespace must still return Partial")
    }
}

[test]
micro document_parser_keeps_lex_and_syntax_diagnostics_together() -> unit {
    let text: utf8 = r"let x = ¥" ++ "\n"
        ++ r"let y: i32 = 1" ++ "\n"
    let source: TextSource = recovery_text_source(text)
    match parse_valkyrie_document("mixed_errors.val", source) {
        case Partial(document):
            let mut saw_lex: bool = false
            let mut index: usize = 0
            while index < document.diagnostics.length() {
                if document.diagnostics⁅index⁆.code == "valkyrie.parse.lex_unknown" {
                    saw_lex = true
                }
                index = index + 1
            }
            if !saw_lex {
                std::types::panic("document diagnostics must include lexer diagnostics")
            }
            if document.module.constants.length() != 1 || document.module.constants⁅0⁆.name.name != "y" {
                std::types::panic("declaration after an invalid lexical unit must remain queryable")
            }
            assert_lossless_written(document, text)
        case Fine(document):
            std::types::panic("invalid lexical unit must not return Fine")
        case Failed(diagnostics):
            std::types::panic("mixed errors must return Partial")
    }
}