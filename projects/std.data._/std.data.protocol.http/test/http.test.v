namespace std.data.protocol.http;

using std.types.{Option, Some, None};

[test]
micro test_http_write_framing_rejects_duplicate_length_and_injection() -> unit {
    let request: HttpRequest = request_new(Post, "example.com", "/submit")
    let first: HttpRequest = request_add_header(request, "Content-Length", "4")
    let duplicate: HttpRequest = request_add_header(first, "Content-Length", "4")
    match validate_framing(duplicate.headers, 4) {
        case Some(_): ()
        case None: panic("duplicate Content-Length must be rejected")
    }
    let injected: HttpRequest = request_add_header(request, "X-Test", "a\r\nInjected: 1")
    match validate_framing(injected.headers, 0) {
        case Some(_): ()
        case None: panic("header CR/LF injection must be rejected")
    }
    let clean: HttpRequest = request_add_header(request, "Content-Length", "4")
    match validate_framing(clean.headers, 4) {
        case Some(_): panic("single exact Content-Length must be accepted")
        case None: ()
    }
}

[test]
micro test_http_body_eligibility_by_method_and_status() -> unit {
    if method_allows_body(Head) {
        panic("HEAD response carries no entity")
    }
    if !method_allows_body(Get) {
        panic("GET may carry an entity in this strict subset")
    }
    if status_allows_body(204) || status_allows_body(304) {
        panic("204/304 carry no entity")
    }
    if !status_allows_body(200) {
        panic("200 carries an entity")
    }
}