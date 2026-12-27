namespace legion.cli;

using legion;
using nyar;
using valkyrie.toolchain;

[main]
micro legion(args: [utf8]) -> i32 {
    let mut service: NyarSession = nyar_session_empty()
    if !valkyrie_install_services(service, false) { return 1 }
    return execute_legion(args, service)
}

# Only the CLI host supplies these imports.
[wasm("env", "cli_get_project")]
private micro cli_get_project(): utf8

[wasm("env", "cli_get_target")]
private micro cli_get_target(): utf8

[wasm("env", "cli_get_output")]
private micro cli_get_output(): utf8

[wasm("env", "cli_get_verbose")]
private micro cli_get_verbose(): bool

micro build_from_cli_state() -> i32 {
    let mut service: NyarSession = nyar_session_empty()
    let verbose: bool = cli_get_verbose()
    if !valkyrie_install_services(service, verbose) { return 1 }
    return execute_build_from_cli(cli_get_project(), cli_get_target(), cli_get_output(), verbose, "en-US", "", service)
}
