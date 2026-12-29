namespace std.data.text;

using std.data;
using std.data.text.{TextSource, data_text_fingerprint, data_bytes_fingerprint, text_source_new};

[test]
micro test_data_text_fingerprint_is_stable_and_sensitive() -> unit {
    let first: usize = data_text_fingerprint("# Title\n")
    let second: usize = data_text_fingerprint("# Title\n")
    if first != second {
        panic("same content must give same fingerprint")
    }
    let different: usize = data_text_fingerprint("# Title!\n")
    if first == different {
        panic("different content must give different fingerprint")
    }
}

[test]
micro test_data_bytes_fingerprint_is_stable_and_sensitive() -> unit {
    let bytes: [u8] = [77, 97, 114, 107]
    let first: usize = data_bytes_fingerprint(bytes)
    let second: usize = data_bytes_fingerprint([77, 97, 114, 107])
    if first != second {
        panic("same bytes must give same fingerprint")
    }
    let different: usize = data_bytes_fingerprint([77, 97, 114, 33])
    if first == different {
        panic("different bytes must give different fingerprint")
    }
}

[test]
micro test_text_source_identity_is_separate_from_fingerprint() -> unit {
    let first: TextSource = text_source_new(new_data_source_identity(41, "example.md"), 0, "hello")
    let second: TextSource = text_source_new(new_data_source_identity(42, "example.md"), 0, "hello")
    if first.byte_length != 5 {
        panic("text source length should count UTF-8 bytes")
    }
    if first.revision.source.serial == second.revision.source.serial {
        panic("separate source creations must keep separate identities")
    }
    if first.fingerprint != second.fingerprint {
        panic("equal content may share a cache fingerprint")
    }
    if first.revision.generation != 0 {
        panic("initial revision must stay at generation zero")
    }
}