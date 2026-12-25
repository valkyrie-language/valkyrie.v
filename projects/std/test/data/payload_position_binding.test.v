namespace std.data;

using std.diagnostic::{Diagnostic, Span, new_span};

# `DataOutcome<T>` 的字段声明顺序：`Fine` 为 `value`；
# `Partial` 为 `value`、`diagnostics`；`Failed` 为 `diagnostics`。
micro probe_data_outcome_binding_types(outcome: DataOutcome<i32>) -> unit {
    match outcome {
        case Fine(value):
            let value_field: i32 = value
        case Partial(value, diagnostics):
            let value_field: i32 = value
            let diagnostics_field: [Diagnostic] = diagnostics
        case Failed(diagnostics):
            let diagnostics_field: [Diagnostic] = diagnostics
    }
}

[test]
micro test_payload_position_binding_types() -> unit {
    probe_data_outcome_binding_types(data_outcome_of::<i32>(7))
    probe_data_outcome_binding_types(data_outcome_failed::<i32>([]))
}
