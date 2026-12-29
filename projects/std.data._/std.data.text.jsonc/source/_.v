namespace std.data.text.jsonc;

# JSONC variant of the JSON family.
#
# Accepted extensions over strict JSON:
#   - `//` line comments and `/* */` block comments;
#   - an optional trailing comma in objects and arrays.
#
# Not accepted (kept out of this variant): single-quoted strings, unquoted or
# identifier keys, hexadecimal literals, leading/trailing decimal points,
# Infinity or NaN. Those belong to the JSON5 variant. The value model, ordered
# member representation, duplicate-key strategy and queries are shared with
# `std.data.text.json`.
