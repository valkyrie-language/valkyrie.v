namespace legion.node;

using nyar;
using std.data.text.von;
using std.types.{Result, Fine, Fail};

structure NodeBuildOptions {
    demand: SessionDemand
    build_host: utf8
    verbose: bool
}

micro node_build_options(options: utf8) -> Result<NodeBuildOptions, utf8> {
    match parse_von(options) {
        case Fail(error): return Fail(error.message)
        case Fine(value):
            if !von_is_object(value) { return Fail("invalid build options") }
            let host: utf8 = von_as_text(von_find_field(value, "buildHost"))
            if host.length() == 0 { return Fail("missing buildHost") }
            let entry: utf8 = von_as_text(von_find_field(value, "entry")).trim()
            let tests: bool = von_as_bool(von_find_field(value, "tests"))
            let mut demand: SessionDemand = UnspecifiedDemand
            if tests {
                if entry != "" { demand = NamedTest { name: entry } }
                else { demand = AllTests }
            }
            else if entry != "" { demand = NamedEntry { name: entry } }
            return Fine(NodeBuildOptions { build_host: host, demand: demand, verbose: von_as_bool(von_find_field(value, "verbose")) })
    }
}
