namespace std.data.text;

using std.data.text.{new_data_settings, data_settings_fingerprint};

[test]
micro test_settings_fingerprint_changes_with_fields() -> unit {
    let base: usize = data_settings_fingerprint(new_data_settings(64, 7))
    if base != data_settings_fingerprint(new_data_settings(64, 7)) {
        panic("same settings must give same fingerprint")
    }
    if base == data_settings_fingerprint(new_data_settings(32, 7)) {
        panic("max_depth must participate in fingerprint")
    }
    if base == data_settings_fingerprint(new_data_settings(64, 8)) {
        panic("extension fingerprint must participate in fingerprint")
    }
}
