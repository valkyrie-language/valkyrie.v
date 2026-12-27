namespace legion.node;

using legion.node;
using nyar;
using legion;
using std.types.{Fine, Fail};
using valkyrie.toolchain;

[export]
micro build_project(project: utf8, target: utf8, output: utf8, options: utf8) -> i64 {
    let settings: NodeBuildOptions = match node_build_options(options) {
        case Fine(value): value
        case Fail(error):
            std.io.error(error)
            return 1
    }
    let mut service: NyarSession = nyar_session_empty()
    if !valkyrie_install_services(service, settings.verbose) { return 1 }
    let language: utf8 = "en-US"
    let request: BuildRequest = BuildRequest {
        project: project, target: target, output: output, verbose: settings.verbose,
        language: language, build_host: settings.build_host, demand: settings.demand,
        language_options: settings.language_options
    }
    return legion.execute_build_from_request(request, service) as i64
}
