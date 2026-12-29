namespace std.data.text;

using std.data.{DataOutcome, data_outcome_of, data_outcome_value_or, new_data_source_identity};
using std.data.text.{
    TextSource,
    DataToken,
    new_data_token,
    SyntaxNode,
    SyntaxTree,
    SyntaxTreeView,
    BuilderCache,
    DisabledBuilderCache,
    new_data_settings,
    DataSettings,
    text_source_new,
    new_syntax_node,
    new_syntax_token,
    new_syntax_tree,
    new_syntax_tree_view,
    syntax_tree_with_source,
    Builder,
    Lexer,
    Parser
};
using std.types.{Option, None};

# 三段独立 trait 的最小探针（DataFormat 抽象的语言前置）。
# 验证：关联类型声明与引用、impl 侧关联类型绑定、where bound 静态派发。
# trait 层不约束 Settings/Cache 相等：情形 A 绑同一类型，情形 B 绑不同类型，两者都必须成立。

trait ProbeLexer {
    type TokenKind;
    type Settings;
    type Cache;

    micro lex(self, source: TextSource, settings: Settings, cache: Option<Cache>) -> DataOutcome<[DataToken<TokenKind>]>
}

trait ProbeParser {
    type TokenKind;
    type Settings;

    micro parse(self, tokens: [DataToken<TokenKind>], settings: Settings) -> DataOutcome<SyntaxTree<TokenKind, TokenKind>>
}

trait ProbeBuilder {
    type TokenKind;
    type SyntaxKind;
    type Ast;
    type Settings;
    type StructuralKey;
    type Cache: BuilderCache<Self::StructuralKey, Self::Ast>;

    micro build(self, view: SyntaxTreeView<TokenKind, SyntaxKind>, settings: Settings, cache: Option<Cache>) -> DataOutcome<Ast>
}

# 探针共用的 token kind：root 容器复用 `Word` 作 kind 占位。
unite ProbeTokenKind {
    Word
    Mark
}

# ---- 情形 A：三段 Settings/Cache 绑同一具体类型（正常工程形态） ----

structure ProbeSettingsA {
    base: DataSettings
}

structure ProbeAstA {
    token_count: usize
}

structure ProbeFormatA {
}

imply ProbeFormatA: ProbeLexer {
    type TokenKind = ProbeTokenKind;
    type Settings = ProbeSettingsA;
    type Cache = DisabledBuilderCache<u64, ProbeAstA>;

    micro lex(self, source: TextSource, settings: ProbeSettingsA, cache: Option<DisabledBuilderCache<u64, ProbeAstA>>) -> DataOutcome<[DataToken<ProbeTokenKind>]> {
        let tokens: [DataToken<ProbeTokenKind>] = [
            new_data_token::<ProbeTokenKind>(Word, 0, 1),
            new_data_token::<ProbeTokenKind>(Mark, 1, 2)
        ]
        return data_outcome_of(tokens)
    }
}

imply ProbeFormatA: ProbeParser {
    type TokenKind = ProbeTokenKind;
    type Settings = ProbeSettingsA;

    micro parse(self, tokens: [DataToken<ProbeTokenKind>], settings: ProbeSettingsA) -> DataOutcome<SyntaxTree<ProbeTokenKind, ProbeTokenKind>> {
        let leaf1: SyntaxNode<ProbeTokenKind, ProbeTokenKind> = new_syntax_token::<ProbeTokenKind, ProbeTokenKind>(Word, 1)
        let leaf2: SyntaxNode<ProbeTokenKind, ProbeTokenKind> = new_syntax_token::<ProbeTokenKind, ProbeTokenKind>(Mark, 1)
        let root: SyntaxNode<ProbeTokenKind, ProbeTokenKind> = new_syntax_node::<ProbeTokenKind, ProbeTokenKind>(Word, 2, [leaf1, leaf2])
        return data_outcome_of(new_syntax_tree::<ProbeTokenKind, ProbeTokenKind>(root))
    }
}

imply ProbeFormatA: ProbeBuilder {
    type TokenKind = ProbeTokenKind;
    type SyntaxKind = ProbeTokenKind;
    type Ast = ProbeAstA;
    type Settings = ProbeSettingsA;
    type StructuralKey = u64;
    type Cache = DisabledBuilderCache<u64, ProbeAstA>;

    micro build(self, view: SyntaxTreeView<ProbeTokenKind, ProbeTokenKind>, settings: ProbeSettingsA, cache: Option<DisabledBuilderCache<u64, ProbeAstA>>) -> DataOutcome<ProbeAstA> {
        match view.tree.root {
            case Node(kind, text_length, children):
                return data_outcome_of(ProbeAstA { token_count: children.length() })
            case Token(kind, text_length):
                return data_outcome_of(ProbeAstA { token_count: 0 })
            case Missing(text_length, reason):
                return data_outcome_of(ProbeAstA { token_count: 0 })
            case Poison(text_length, children, reason):
                return data_outcome_of(ProbeAstA { token_count: children.length() })
        }
    }
}

# ---- 情形 B：三段绑不同类型（证明 trait 不假设同一） ----

structure ProbeLexSettingsB {
    gap: usize
}

structure ProbeParseSettingsB {
    width: usize
}

structure ProbeBuildSettingsB {
    flag: usize
}

structure ProbeCacheB {
}

structure ProbeAstB {
    token_count: usize
}

structure ProbeLexerB {
}

structure ProbeParserB {
}

structure ProbeBuilderB {
}

imply ProbeLexerB: ProbeLexer {
    type TokenKind = ProbeTokenKind;
    type Settings = ProbeLexSettingsB;
    type Cache = ProbeCacheB;

    micro lex(self, source: TextSource, settings: ProbeLexSettingsB, cache: Option<ProbeCacheB>) -> DataOutcome<[DataToken<ProbeTokenKind>]> {
        let tokens: [DataToken<ProbeTokenKind>] = [
            new_data_token::<ProbeTokenKind>(Word, 0, 1),
            new_data_token::<ProbeTokenKind>(Mark, 1, 2)
        ]
        return data_outcome_of(tokens)
    }
}

imply ProbeParserB: ProbeParser {
    type TokenKind = ProbeTokenKind;
    type Settings = ProbeParseSettingsB;

    micro parse(self, tokens: [DataToken<ProbeTokenKind>], settings: ProbeParseSettingsB) -> DataOutcome<SyntaxTree<ProbeTokenKind, ProbeTokenKind>> {
        let leaf1: SyntaxNode<ProbeTokenKind, ProbeTokenKind> = new_syntax_token::<ProbeTokenKind, ProbeTokenKind>(Word, 1)
        let leaf2: SyntaxNode<ProbeTokenKind, ProbeTokenKind> = new_syntax_token::<ProbeTokenKind, ProbeTokenKind>(Mark, 1)
        let root: SyntaxNode<ProbeTokenKind, ProbeTokenKind> = new_syntax_node::<ProbeTokenKind, ProbeTokenKind>(Word, 2, [leaf1, leaf2])
        return data_outcome_of(new_syntax_tree::<ProbeTokenKind, ProbeTokenKind>(root))
    }
}

imply ProbeBuilderB: ProbeBuilder {
    type TokenKind = ProbeTokenKind;
    type SyntaxKind = ProbeTokenKind;
    type Ast = ProbeAstB;
    type Settings = ProbeBuildSettingsB;
    type StructuralKey = u64;
    type Cache = DisabledBuilderCache<u64, ProbeAstB>;

    micro build(self, view: SyntaxTreeView<ProbeTokenKind, ProbeTokenKind>, settings: ProbeBuildSettingsB, cache: Option<DisabledBuilderCache<u64, ProbeAstB>>) -> DataOutcome<ProbeAstB> {
        match view.tree.root {
            case Node(kind, text_length, children):
                return data_outcome_of(ProbeAstB { token_count: children.length() })
            case Token(kind, text_length):
                return data_outcome_of(ProbeAstB { token_count: 0 })
            case Missing(text_length, reason):
                return data_outcome_of(ProbeAstB { token_count: 0 })
            case Poison(text_length, children, reason):
                return data_outcome_of(ProbeAstB { token_count: children.length() })
        }
    }
}

# ---- 带 trait bound 的泛型调用面 ----

micro probe_lex_run<L>(lexer: L, source: TextSource, settings: L::Settings, cache: Option<L::Cache>) -> DataOutcome<[DataToken<L::TokenKind>]>
    where L: ProbeLexer
{
    return lexer.lex(source, settings, cache)
}

micro probe_parse_run<P>(parser: P, tokens: [DataToken<P::TokenKind>], settings: P::Settings) -> DataOutcome<SyntaxTree<P::TokenKind, P::TokenKind>>
    where P: ProbeParser
{
    return parser.parse(tokens, settings)
}

micro probe_build_run<B>(builder: B, view: SyntaxTreeView<B::TokenKind, B::SyntaxKind>, settings: B::Settings, cache: Option<B::Cache>) -> DataOutcome<B::Ast>
    where B: ProbeBuilder
{
    return builder.build(view, settings, cache)
}

[test]
micro test_probe_shared_settings_binding() -> unit {
    let format: ProbeFormatA = ProbeFormatA {}
    let settings: ProbeSettingsA = ProbeSettingsA { base: new_data_settings(64, 7) }
    let source: TextSource = text_source_new(new_data_source_identity(41, "probe.md"), 0, "ab")

    let lex_cache: Option<DisabledBuilderCache<u64, ProbeAstA>> = None
    let lexed: DataOutcome<[DataToken<ProbeTokenKind>]> = probe_lex_run(format, source, settings, lex_cache)
    let tokens: [DataToken<ProbeTokenKind>] = data_outcome_value_or(lexed, [])
    let parsed: DataOutcome<SyntaxTree<ProbeTokenKind, ProbeTokenKind>> = probe_parse_run(format, tokens, settings)
    let tree: SyntaxTree<ProbeTokenKind, ProbeTokenKind> = data_outcome_value_or(
        parsed,
        new_syntax_tree::<ProbeTokenKind, ProbeTokenKind>(new_syntax_node::<ProbeTokenKind, ProbeTokenKind>(Word, 0, []))
    )
    let view: SyntaxTreeView<ProbeTokenKind, ProbeTokenKind> = new_syntax_tree_view(syntax_tree_with_source(tree, source), source).unwrap()
    let build_cache: Option<DisabledBuilderCache<u64, ProbeAstA>> = None
    let built: DataOutcome<ProbeAstA> = probe_build_run(format, view, settings, build_cache)
    let ast: ProbeAstA = data_outcome_value_or(built, ProbeAstA { token_count: 0 })
    if ast.token_count != 2 {
        panic("shared-settings pipeline should yield two tokens")
    }
}

[test]
micro test_probe_distinct_settings_binding() -> unit {
    let lexer: ProbeLexerB = ProbeLexerB {}
    let parser: ProbeParserB = ProbeParserB {}
    let builder: ProbeBuilderB = ProbeBuilderB {}

    let source: TextSource = text_source_new(new_data_source_identity(41, "probe.md"), 0, "ab")
    let lex_cache_b: Option<ProbeCacheB> = None
    let lexed: DataOutcome<[DataToken<ProbeTokenKind>]> = probe_lex_run(lexer, source, ProbeLexSettingsB { gap: 1 }, lex_cache_b)
    let tokens: [DataToken<ProbeTokenKind>] = data_outcome_value_or(lexed, [])
    let parsed: DataOutcome<SyntaxTree<ProbeTokenKind, ProbeTokenKind>> = probe_parse_run(parser, tokens, ProbeParseSettingsB { width: 2 })
    let tree: SyntaxTree<ProbeTokenKind, ProbeTokenKind> = data_outcome_value_or(
        parsed,
        new_syntax_tree::<ProbeTokenKind, ProbeTokenKind>(new_syntax_node::<ProbeTokenKind, ProbeTokenKind>(Word, 0, []))
    )
    let view: SyntaxTreeView<ProbeTokenKind, ProbeTokenKind> = new_syntax_tree_view(syntax_tree_with_source(tree, source), source).unwrap()
    let build_cache_b: Option<DisabledBuilderCache<u64, ProbeAstB>> = None
    let built: DataOutcome<ProbeAstB> = probe_build_run(builder, view, ProbeBuildSettingsB { flag: 3 }, build_cache_b)
    let ast: ProbeAstB = data_outcome_value_or(built, ProbeAstB { token_count: 0 })
    if ast.token_count != 2 {
        panic("distinct-settings pipeline should yield two tokens")
    }
}
