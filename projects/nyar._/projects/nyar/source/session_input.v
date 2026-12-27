namespace nyar;

using nyar;

using std.collection.{ArrayList, HashMap};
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

structure SessionLinkSource {
    file: SessionFileId
    digest: utf8
    text: utf8
}

structure SessionInput {
    link_sources: [SessionLinkSource]
    demand: SessionDemand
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

# Keep the two identity components separate. Equal paths in different
# package instances must never address the same document.
class SessionPackageIndex {
    files: HashMap<utf8, SessionSource>
    members: ArrayList<SessionFileId>
    dependencies: HashMap<utf8, utf8>
    edges: ArrayList<SessionEdge>
}

class SessionSourceIndex {
    _packages: HashMap<utf8, SessionPackageIndex>
    _options: HashMap<utf8, utf8>
}

imply SessionSourceIndex {
    micro new() -> Self {
        return SessionSourceIndex { _packages: HashMap::new(0), _options: HashMap::new(0) }
    }

    micro add_package(mut self, id: utf8) -> bool {
        if id == "" || self._packages.contains_key(id) { return false }
        self._packages.insert(id, SessionPackageIndex {
            files: HashMap::new(0), members: ArrayList::new(0),
            dependencies: HashMap::new(0), edges: ArrayList::new(0)
        })
        return true
    }

    micro insert(mut self, source: SessionSource) -> bool {
        let file: SessionFileId = source.file
        let existing: Option<SessionPackageIndex> = self._packages.get(file.package_id)
        if file.path == "" || existing.is_none() { return false }
        let mut bucket: SessionPackageIndex = existing.unwrap()
        if bucket.files.contains_key(file.path) { return false }
        bucket.files.insert(file.path, source)
        bucket.members.push(file)
        return true
    }

    micro add_edge(mut self, edge: SessionEdge) -> bool {
        let existing: Option<SessionPackageIndex> = self._packages.get(edge.from_package)
        if edge.local_name == "" || existing.is_none() || !self._packages.contains_key(edge.to_package) { return false }
        let mut bucket: SessionPackageIndex = existing.unwrap()
        if bucket.dependencies.contains_key(edge.local_name) { return false }
        bucket.dependencies.insert(edge.local_name, edge.to_package)
        bucket.edges.push(edge)
        return true
    }

    micro add_option(mut self, option: SessionOption) -> bool {
        if option.name == "" || self._options.contains_key(option.name) { return false }
        self._options.insert(option.name, option.value)
        return true
    }

    micro has_package(self, id: utf8) -> bool {
        return self._packages.contains_key(id)
    }

    micro lookup(self, file: SessionFileId) -> Option<SessionSource> {
        let existing: Option<SessionPackageIndex> = self._packages.get(file.package_id)
        if existing.is_none() { return None }
        return existing.unwrap().files.get(file.path)
    }

    micro dependency(self, from_package: utf8, local_name: utf8) -> Option<utf8> {
        let existing: Option<SessionPackageIndex> = self._packages.get(from_package)
        if existing.is_none() { return None }
        return existing.unwrap().dependencies.get(local_name)
    }

    micro option(self, name: utf8) -> Option<utf8> {
        return self._options.get(name)
    }

    # Enumerations retain snapshot order, including an empty observation.
    micro package_files(self, package_id: utf8) -> SessionPackageFiles {
        let existing: Option<SessionPackageIndex> = self._packages.get(package_id)
        if existing.is_none() { return SessionPackageFiles { package_id: package_id, files: [] } }
        return SessionPackageFiles { package_id: package_id, files: existing.unwrap().members.to_array() }
    }

    micro package_edges(self, package_id: utf8) -> SessionPackageEdges {
        let existing: Option<SessionPackageIndex> = self._packages.get(package_id)
        if existing.is_none() { return SessionPackageEdges { package_id: package_id, edges: [] } }
        return SessionPackageEdges { package_id: package_id, edges: existing.unwrap().edges.to_array() }
    }
}

# Reject ambiguous identities before any provider can observe the snapshot.
micro session_index_input(input: SessionInput, mut files: SessionSourceIndex) -> bool {
    let mut package_index: usize = 0
    while package_index < input.packages.length() {
        if !files.add_package(input.packages⁅package_index⁆) { return false }
        package_index = package_index + 1
    }
    let mut source_index: usize = 0
    while source_index < input.sources.length() {
        if !files.insert(input.sources⁅source_index⁆) { return false }
        source_index = source_index + 1
    }
    let mut link_index: usize = 0
    while link_index < input.link_sources.length() {
        let item: SessionLinkSource = input.link_sources⁅link_index⁆
        if !files.has_package(item.file.package_id) || item.file.path == "" || item.digest == "" { return false }
        let mut previous: usize = 0
        while previous < link_index {
            if session_same_file(input.link_sources⁅previous⁆.file, item.file) { return false }
            previous = previous + 1
        }
        link_index = link_index + 1
    }
    let mut edge_index: usize = 0
    while edge_index < input.edges.length() {
        if !files.add_edge(input.edges⁅edge_index⁆) { return false }
        edge_index = edge_index + 1
    }
    let mut option_index: usize = 0
    while option_index < input.options.length() {
        if !files.add_option(input.options⁅option_index⁆) { return false }
        option_index = option_index + 1
    }
    return true
}
