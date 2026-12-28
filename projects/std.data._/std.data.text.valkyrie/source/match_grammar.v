namespace std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.data.text::{Grammar, GrammarBuilder, GreenNode, GreenLeaf, GreenSyntax, GreenRule, ParserRuleIdentity, ParserSyntaxKind, ParserTokenView, ParseRunResult, empty_parser_grammar, parser_token_view, run_parser_from};
using std.data.text.valkyrie;

enums ValkyriePatternSyntaxKind {
    LITERAL
    VARIANT_NAME
    VARIANT_POSITIONAL
    VARIANT_RECORD
    BINDING
    RENAMED_BINDING
}

class ValkyriePatternGrammar {
    grammar: Grammar
    pattern: ParserRuleIdentity
}

micro empty_valkyrie_pattern_grammar() -> ValkyriePatternGrammar {
    return ValkyriePatternGrammar { grammar: empty_parser_grammar(), pattern: ParserRuleIdentity { index: 0 } }
}

micro valkyrie_pattern_syntax(kind: ValkyriePatternSyntaxKind) -> ParserSyntaxKind {
    match kind {
        case LITERAL: return ParserSyntaxKind { index: 0 }
        case VARIANT_NAME: return ParserSyntaxKind { index: 1 }
        case VARIANT_POSITIONAL: return ParserSyntaxKind { index: 2 }
        case VARIANT_RECORD: return ParserSyntaxKind { index: 3 }
        case BINDING: return ParserSyntaxKind { index: 4 }
        case RENAMED_BINDING: return ParserSyntaxKind { index: 5 }
    }
}

micro build_valkyrie_pattern_grammar() -> ValkyriePatternGrammar {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let identifier: i32 = builder.token_kind(valkyrie_pattern_token_kind(Identifier))
    let comma: i32 = builder.symbol(",")
    let colon: i32 = builder.symbol(":")
    let open_parenthesis: i32 = builder.symbol("(")
    let close_parenthesis: i32 = builder.symbol(")")
    let open_brace: i32 = builder.symbol("\{")
    let close_brace: i32 = builder.symbol("\}")
    let renamed_binding: i32 = builder.named(valkyrie_pattern_syntax(RENAMED_BINDING), builder.sequence([identifier, colon, identifier]))
    let plain_binding: i32 = builder.named(valkyrie_pattern_syntax(BINDING), identifier)
    let binding: i32 = builder.choose([renamed_binding, plain_binding])
    let positional_bindings: i32 = builder.delimited_by(builder.separated_by(binding, comma, false), open_parenthesis, close_parenthesis)
    let record_bindings: i32 = builder.delimited_by(builder.separated_by(binding, comma, true), open_brace, close_brace)
    let positional: i32 = builder.named(valkyrie_pattern_syntax(VARIANT_POSITIONAL), builder.sequence([identifier, positional_bindings]))
    let record: i32 = builder.named(valkyrie_pattern_syntax(VARIANT_RECORD), builder.sequence([identifier, record_bindings]))
    let name: i32 = builder.named(valkyrie_pattern_syntax(VARIANT_NAME), identifier)
    let integer: i32 = builder.token_kind(valkyrie_pattern_token_kind(Integer))
    let floating_point: i32 = builder.token_kind(valkyrie_pattern_token_kind(Float))
    let text: i32 = builder.token_kind(valkyrie_pattern_token_kind(Text))
    let character: i32 = builder.token_kind(valkyrie_pattern_token_kind(Character))
    let literal: i32 = builder.named(valkyrie_pattern_syntax(LITERAL), builder.choose([integer, floating_point, text, character]))
    let pattern: ParserRuleIdentity = builder.rule("pattern", builder.choose([literal, positional, record, name]))
    return ValkyriePatternGrammar { grammar: builder.build(), pattern: pattern }
}

micro valkyrie_pattern_token_kind(kind: ValkyrieTokenKind) -> usize {
    match kind {
        case Identifier: return 0
        case Integer: return 1
        case Float: return 2
        case Text: return 3
        case Character: return 4
        case Byte: return 5
        case Symbol: return 6
        case EndOfFile: return 7
        case RAISE_KEYWORD: return 8
        case Whitespace: return 9
        case LineComment: return 10
        case BlockComment: return 11
        case TemplateFragment: return 12
        case Invalid: return 13
    }
}

micro valkyrie_pattern_token_category(token: ValkyrieToken) -> usize {
    return valkyrie_pattern_token_kind(token.kind)
}

micro valkyrie_pattern_token_spelling(token: ValkyrieToken) -> utf8 {
    return valkyrie_token_text(token)
}

micro valkyrie_pattern_token_length(token: ValkyrieToken) -> usize {
    return token.span.stop - token.span.start
}

micro parse_valkyrie_pattern(grammar: ValkyriePatternGrammar, tokens: [ValkyrieToken], start: usize) -> ParseRunResult {
    let input: ParserTokenView<ValkyrieToken> = parser_token_view::<ValkyrieToken>(
        tokens, valkyrie_pattern_token_spelling, valkyrie_pattern_token_length,
        valkyrie_token_is_identifier, valkyrie_token_is_symbol, valkyrie_token_is_eof)
    return run_parser_from(grammar.grammar, input, valkyrie_pattern_token_category, grammar.pattern, start)
}

micro valkyrie_pattern_bindings(node: GreenNode, tokens: [ValkyrieToken], start: usize, names: ArrayList<utf8>, fields: ArrayList<utf8>) -> usize {
    match node.kind {
        case GreenLeaf:
            return start + 1
        case GreenSyntax(syntax):
            if syntax.index == valkyrie_pattern_syntax(BINDING).index {
                fields.push(valkyrie_token_text(tokens⁅start⁆))
                names.push(valkyrie_token_text(tokens⁅start⁆))
                return start + 1
            }
            if syntax.index == valkyrie_pattern_syntax(RENAMED_BINDING).index {
                fields.push(valkyrie_token_text(tokens⁅start⁆))
                names.push(valkyrie_token_text(tokens⁅start + 2⁆))
                return start + 3
            }
        case GreenRule(rule):
            ()
    }
    let mut index: usize = 0
    let mut position: usize = start
    while index < node.children.length() {
        position = valkyrie_pattern_bindings(node.children⁅index⁆, tokens, position, names, fields)
        index = index + 1
    }
    return position
}

micro extract_valkyrie_pattern(node: GreenNode, tokens: [ValkyrieToken], start: usize, stop: usize) -> ValkyriePattern {
    let first: ValkyrieToken = tokens⁅start⁆
    let mut pattern_kind: ValkyriePatternKind = VariantName
    match node.kind {
        case GreenSyntax(syntax):
            if syntax.index == valkyrie_pattern_syntax(LITERAL).index {
                pattern_kind = Literal
            }
            else if syntax.index == valkyrie_pattern_syntax(VARIANT_POSITIONAL).index {
                pattern_kind = VariantPositional
            }
            else if syntax.index == valkyrie_pattern_syntax(VARIANT_RECORD).index {
                pattern_kind = VariantRecord
            }
            else if valkyrie_token_text(first) == "true" || valkyrie_token_text(first) == "false" {
                pattern_kind = Literal
            }
            else if valkyrie_token_text(first) == "_" {
                pattern_kind = Wildcard
            }
        else:
            ()
    }
    let names: ArrayList<utf8> = ArrayList::new(0)
    let fields: ArrayList<utf8> = ArrayList::new(0)
    valkyrie_pattern_bindings(node, tokens, start, names, fields)
    return ValkyriePattern {
        kind: pattern_kind,
        token_kind: first.kind,
        text: valkyrie_token_text(first),
        bindings: names.to_array(),
        binding_fields: fields.to_array(),
        span: ValkyrieSpan { start: first.span.start, stop: tokens⁅stop - 1⁆.span.stop }
    }
}
