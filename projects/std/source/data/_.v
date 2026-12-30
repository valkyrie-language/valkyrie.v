namespace! std.data;

using std.data.{DataSourceIdentity, DataRevision, DataRange, DataRangeUnit, DataOrigin, DataOutcome, DataDiagnostic, DataWriteResult, DataSink, DataLocalScope, DataLocalHandle, DataStableIdentity, DataContractVersion, DataMigrationStep, DataMappingDirection, DataMappingBinding, DataBindingCandidate, DataFieldSet, DataVersionReadPolicy, DataVersionMatch, DataFieldFacts, DataFieldObservation, DataFieldOccurrence, DataFieldValidity, DataFieldRequirement, DataUpdateIntent, DataAdvanceReport, DataBorrowLease, DataWaitKind, DataAdvanceSession, DataStreamProjector, DataStreamRestorer, DataBorrowingProjector, DataBatchProjector, DataProjectionRequest, DataProjector, DataPathSegment, DataRestorePath, DataErrorLocation, DataRestoreError, DataRestoreStage, DataMappingFailure, DataRestoreRequest, DataRestorer, DataCommittedItem, DataItemProblem, DataBatchDelivery, DataBatchTerminal, DataBatchReceipt, DataBatchRestorer};

# Shared source association and outcome contracts.
#
# Ownership freeze (updated 2026-12-29, object mapping P0 rectification):
# - `source.v` owns source identity, revision, immutable content reference,
#   occurrence binding, unit-qualified half-open ranges and range validation.
# - `outcome.v` owns `DataOutcome<T>`, diagnostics association, severity queries,
#   structured diagnostic facts and output-sink partial-write contracts.
# - `identity.v` owns the three identity kinds: scoped local handles, exchanged
#   contract identity/version (with directed version matching and bounded
#   migration steps) and mapping binding selection by stable purpose identity.
# - `field_facts.v` owns orthogonal field facts: observation, occurrence,
#   validity, requirement and patch update intent; value kinds stay in concrete
#   value domains.
# - `execution.v` owns execution shapes as separate capabilities: single,
#   streaming advance reports with wait/backpressure/cancel, borrowed view
#   leases and batch projection; no state machine is forced on scalars.
# - `projection.v` and `restoration.v` own the format-independent Project /
#   Restore declarations, structured restore error returned directly from the
#   restore entry, and batch delivery receipts that distinguish prefix,
#   per-item/unordered committed sets and atomic zero publication.
# - Mapping policy follows the object module or an external adapter; no
#   concrete format, unified value tree, registry, global last error or
#   reflection enters std.data.
# - Edit mappings, snapshot lifetimes and bounded views belong to the format's
#   input module and consume these shared types; no project, file-system,
#   Nyar, Legion or format-specific policy enters std.data.
# - A content digest is never a source identity or revision. Empty, absent and
#   unknown are distinct states; invalid ranges are rejected, never clipped.