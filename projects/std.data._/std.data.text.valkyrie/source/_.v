namespace! std.data.text.valkyrie;

# Ownership freeze (2026-12-28):
# - one formal Valkyrie grammar graph serves whole files, declarations, types,
#   patterns, statements, expressions and bounded entry fragments.
# - K (`ValkyrieTokenKind`), N (`ValkyrieSyntaxKind`) and named rule identities
#   remain distinct; raw names, raise/tuple, interpolation and `<% ... %>` macro
#   syntax keep their original source ranges.
# - file parsing directly emits committed events / lossless CST; it never builds
#   a module AST first and then assembles CST from intervals.
# - no project-abbreviation runner/raw-token/diagnostic layer and no template-fragment
#   trivia shortcut; language binding and macro hygiene stay outside this
#   format package.

using std.types.{Option, Some, None, Result, Fine, Fail};
using std.collection.{ArrayList};
using std.data.text.valkyrie;

# Valkyrie source-text models — isomorphic to Rust `std-data::text::valkyrie`.
#
# Naming:
# - language name = **Valkyrie** (package: `std.data.text.valkyrie`)
# - source file suffix = **`.v`** (not a separate `std.data.text.v` package)
#
# Owns AST / CST / lexer / span models for Valkyrie. Language frontend consumes these.
# Do not reintroduce a parallel `std.data.text.v` crate.
