namespace! std.data;

# Shared source association and outcome contracts.
#
# Ownership freeze (2026-12-28, text/binary framework rebuild):
# - `source.v` owns source identity, revision, immutable content reference,
#   occurrence binding, unit-qualified half-open ranges and range validation.
# - `outcome.v` owns `DataOutcome<T>`, diagnostics association, severity queries,
#   structured diagnostic facts and output-sink partial-write contracts.
# - `projection.v` and `restoration.v` own the format-independent minimal
#   Project / Restore capability declarations: contract identity and version,
#   projection request, field presence vocabulary, restore stages, object path
#   and restore errors. Mapping policy follows the object module or an external
#   adapter; no concrete format, unified value tree, registry or reflection
#   enters std.data.
# - Edit mappings, snapshot lifetimes and bounded views belong to the format's
#   input module and consume these shared types; no project, file-system,
#   Nyar, Legion or format-specific policy enters std.data.
# - A content digest is never a source identity or revision. Empty, absent and
#   unknown are distinct states; invalid ranges are rejected, never clipped.
