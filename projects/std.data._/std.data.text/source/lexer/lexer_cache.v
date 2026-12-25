namespace std.data.text;

using std.types::{Option};
using std.diagnostic::{Span};

# Candidates are keyed by a source anchor within the cache's document scope.
# The lexer validates observations and incoming state before reusing one.
structure LexerCacheFragment<Token, State> {
    entry_state: State
    exit_state: State
    tokens: [Token]
    consumed: Span
    examined: Span
    observed_end_of_input: bool
}

trait LexerCache<Token, State> {
    micro lookup_lexer_fragment(self, anchor: usize) -> Option<LexerCacheFragment<Token, State>>
    micro store_lexer_fragment(mut self, anchor: usize, fragment: LexerCacheFragment<Token, State>) -> unit
}
