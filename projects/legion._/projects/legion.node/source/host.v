namespace legion.node;

using nyar;
using std.collection.{ArrayList};
using std.data.text.{TextSource, text_source_for_label};
using std.data.text.von;
using std.types.{Result, Fine, Fail};

structure NodeBuildOptions {
    language_options: [SessionOption]
    demand: SessionDemand
    build_host: utf8
    verbose: bool
}

micro node_build_options(options: utf8) -> Result<NodeBuildOptions, utf8> {
    match parse_von(text_source_for_label("legion.node:build-options", 0, options)) {
        case Fail(error): return Fail(error.message)
        case Fine(value):
            if !von_is_object(value) { return Fail("invalid build options") }
            let host: utf8 = von_as_text(von_find_field(value, "buildHost"))
            if host.length() == 0 { return Fail("missing buildHost") }
            let mut options_list: ArrayList<SessionOption> = ArrayList::new(0)
            let mut found: bool = false
            let fields: [VonField] = von_as_object(value)
            let mut index: usize = 0
            while index < fields.length() {
                let field: VonField = fields⁅index⁆
                index = index + 1
                if field.name != "languageOptions" {
                    if field.name == "buildHost" || field.name == "entry" || field.name == "tests" || field.name == "verbose" {
                        continue
                    }
                    return Fail("Unsupported Node build option")
                }
                if found || !von_is_object(field.value) { return Fail("invalid languageOptions") }
                found = true
                let entries: [VonField] = von_as_object(field.value)
                let mut i: usize = 0
                while i < entries.length() {
                    let item: VonField = entries⁅i⁆
                    let key: utf8 = item.name
                    if key == "" || key.contains(":") || key.contains("\n") || key.contains("\r") { return Fail("invalid language option name") }
                    let mut j: usize = 0
                    while j < i {
                        if entries⁅j⁆.name == key { return Fail("duplicate language option") }
                        j = j + 1
                    }
                    match item.value {
                        case Text(text):
                            if text.contains("\n") || text.contains("\r") { return Fail("invalid language option value") }
                            options_list.push(SessionOption { name: key, value: text })
                        else: return Fail("language option must be a string")
                    }
                    i = i + 1
                }
            }
            let entry: utf8 = von_as_text(von_find_field(value, "entry")).trim()
            let tests: bool = von_as_bool(von_find_field(value, "tests"))
            let mut demand: SessionDemand = UnspecifiedDemand
            if tests {
                if entry != "" { demand = NamedTest { name: entry } }
                else { demand = AllTests }
            }
            else if entry != "" { demand = NamedEntry { name: entry } }
            return Fine(NodeBuildOptions { language_options: options_list.to_array(), build_host: host, demand: demand, verbose: von_as_bool(von_find_field(value, "verbose")) })
    }
}
