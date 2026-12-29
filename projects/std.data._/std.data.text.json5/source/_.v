namespace std.data.text.json5;

# JSON5 variant of the JSON family.
#
# Accepted over strict JSON (and the JSONC comment/trailing-comma extensions):
#   - single-quoted strings;
#   - unquoted identifier object keys;
#   - hexadecimal integer literals (`0x`/`0X`);
#   - leading or trailing decimal point (`.5`, `5.`);
#   - `Infinity`, `-Infinity` and `NaN` as number spellings;
#   - `//` line and `/* */` block comments; optional trailing commas.
#
# The value model, ordered members, duplicate-key strategy and queries are
# shared with `std.data.text.json`. The JSON5 read side accepts the listed
# spellings; encoding to strict JSON still rejects NaN/Infinity through the
# shared writer.
