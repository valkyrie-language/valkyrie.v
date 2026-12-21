namespace nyar;

using nyar;

using std.collection.{ArrayList};
using std.types.{Option, Some, None};

structure SessionFileId {
    package_id: utf8
    path: utf8
}

structure SessionSource {
    file: SessionFileId
    version: u64
    text: utf8
}

structure SessionEdge {
    from_package: utf8
    local_name: utf8
    to_package: utf8
}

structure SessionOption {
    name: utf8
    value: utf8
}

structure SessionInput {
    revision: u64
    packages: [utf8]
    sources: [SessionSource]
    edges: [SessionEdge]
    options: [SessionOption]
}

structure SessionLocation {
    file: SessionFileId
    version: u64
    start: usize
    end: usize
    line: usize
    column: usize
}

enums SessionSeverity {
    Error
    Warning
    Information
    Hint
}

structure SessionDiagnostic {
    owner: utf8
    code: utf8
    stage: utf8
    severity: SessionSeverity
    arguments: [SessionOption]
    location: Option<SessionLocation>
    related: [SessionLocation]
}

micro session_same_file(left: SessionFileId, right: SessionFileId) -> bool {
    return left.package_id == right.package_id && left.path == right.path
}

micro session_source(input: SessionInput, file: SessionFileId) -> Option<SessionSource> {
    let mut index: usize = 0
    while index < input.sources.length() {
        let item: SessionSource = input.sources⁅index⁆
        if session_same_file(item.file, file) {
            return Some(item)
        }
        index = index + 1
    }
    return None
}

micro session_edge(input: SessionInput, from_package: utf8, local_name: utf8) -> Option<utf8> {
    let mut index: usize = 0
    while index < input.edges.length() {
        let edge: SessionEdge = input.edges⁅index⁆
        if edge.from_package == from_package && edge.local_name == local_name {
            return Some(edge.to_package)
        }
        index = index + 1
    }
    return None
}

micro session_option(input: SessionInput, name: utf8) -> Option<utf8> {
    let mut index: usize = 0
    while index < input.options.length() {
        let option: SessionOption = input.options⁅index⁆
        if option.name == name {
            return Some(option.value)
        }
        index = index + 1
    }
    return None
}

micro session_has_package(packages: [utf8], id: utf8) -> bool {
    let mut index: usize = 0
    while index < packages.length() {
        let item: utf8 = packages⁅index⁆
        if item == id {
            return true
        }
        index = index + 1
    }
    return false
}

# Reject ambiguous identities before any provider can observe the snapshot.
micro session_valid_input(input: SessionInput) -> bool {
    let mut packages: ArrayList<utf8> = ArrayList::new(0)
    let mut package_index: usize = 0
    while package_index < input.packages.length() {
        let id: utf8 = input.packages⁅package_index⁆
        if id == "" || session_has_package(packages.to_array(), id) {
            return false
        }
        packages.push(id)
        package_index = package_index + 1
    }
    let mut files: ArrayList<SessionFileId> = ArrayList::new(0)
    let mut source_index: usize = 0
    while source_index < input.sources.length() {
        let item: SessionSource = input.sources⁅source_index⁆
        if item.file.path == "" || !session_has_package(input.packages, item.file.package_id) {
            return false
        }
        let mut file_index: usize = 0
        while file_index < files.length() {
            let file: SessionFileId = files.to_array()⁅file_index⁆
            if session_same_file(file, item.file) {
                return false
            }
            file_index = file_index + 1
        }
        files.push(item.file)
        source_index = source_index + 1
    }
    let mut edges: ArrayList<SessionEdge> = ArrayList::new(0)
    let mut edge_index: usize = 0
    while edge_index < input.edges.length() {
        let edge: SessionEdge = input.edges⁅edge_index⁆
        if edge.local_name == "" || !session_has_package(input.packages, edge.from_package) || !session_has_package(input.packages, edge.to_package) {
            return false
        }
        let mut previous_index: usize = 0
        while previous_index < edges.length() {
            let previous: SessionEdge = edges.to_array()⁅previous_index⁆
            if previous.from_package == edge.from_package && previous.local_name == edge.local_name {
                return false
            }
            previous_index = previous_index + 1
        }
        edges.push(edge)
        edge_index = edge_index + 1
    }
    let mut options: ArrayList<utf8> = ArrayList::new(0)
    let mut option_index: usize = 0
    while option_index < input.options.length() {
        let option: SessionOption = input.options⁅option_index⁆
        if option.name == "" || session_has_package(options.to_array(), option.name) {
            return false
        }
        options.push(option.name)
        option_index = option_index + 1
    }
    return true
}
