namespace legion.node;

using legion.node;

using legion;

[export]
micro build_project(project: utf8, target: utf8, output: utf8, verbose: bool) -> i64 {
    return i64(legion.execute_build_from_cli(project, target, output, verbose, "en-US"))
}
