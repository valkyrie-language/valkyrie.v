namespace std.data.text.json;

# RFC 8259 JSON text package.
#
# This package is the core of the JSON family (`json`, `jsonc`, `json5`): the
# shared value model, ordered member representation, duplicate-key strategy,
# queries and writer. Variant-specific grammar (comments, trailing commas,
# single quotes, identifier keys, hexadecimal numbers, Infinity/NaN) lives in
# the dedicated variant packages; this package accepts only strict JSON.
#
# Parsing retains member order, duplicate keys and original spellings; duplicate
# keys are kept on the member list and resolved only by an explicit strategy.
