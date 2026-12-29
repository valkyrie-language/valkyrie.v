namespace! std.data;

# Shared source association and outcome contracts.
#
# Ownership freeze (2026-12-28, text/binary framework rebuild):
# - `source.v` owns source identity, revision, immutable content reference,
#   occurrence binding, unit-qualified half-open ranges and range validation.
# - `outcome.v` owns `DataOutcome<T>`, diagnostics association, severity queries,
#   structured diagnostic facts and output-sink partial-write contracts.
# - Edit mappings, snapshot lifetimes and bounded views belong to the format's
#   input module and consume these shared types; no project, file-system,
#   Nyar, Legion or format-specific policy enters std.data.
# - A content digest is never a source identity or revision. Empty, absent and
#   unknown are distinct states; invalid ranges are rejected, never clipped.
