namespace std.data.text;

# Shared text input, lexing, parsing, and syntax tree infrastructure.
#
# Ownership freeze (2026-12-28):
# - `input/`: immutable snapshots, edits/edit mappings, bounded views, unit
#   conversion and retained storage.
# - `lexer/`: scanner primitives, optional cache, ordered token stream; no
#   authority to construct a second parse tree.
# - `parser/`: one rule-execution contract shared by combinators, hand rules and
#   Pratt; input may be characters or lexer units; outputs may be direct values,
#   committed events or a tree. No mandatory lexer/CST for direct-value entry.
# - `tree/`: the sole immutable structure and source/revision-bound located view.
# - `builder/`: one extraction contract from structure/events; no rescanning.
# - `incremental/`: edit remapping, observation verification, independent
#   lexer/parser/builder caches; safe fallback is full recomputation.
# - `writer/`: lossless replay, checked local replacement and model encoding are
#   separate operations. No concrete language/format/product dependency here.
