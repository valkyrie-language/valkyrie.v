namespace nyar;

using nyar;

using std.collection.{ArrayList};

structure SessionPackageFiles {
    package_id: utf8
    files: [SessionFileId]
}

structure SessionPackageEdges {
    package_id: utf8
    edges: [SessionEdge]
}

micro session_package_files(input: SessionInput, package_id: utf8) -> SessionPackageFiles {
    let mut files: ArrayList<SessionFileId> = ArrayList::new(0)
    let mut index: usize = 0
    while index < input.sources.length() {
        let file: SessionFileId = input.sources⁅index⁆.file
        if file.package_id == package_id {
            files.push(file)
        }
        index = index + 1
    }
    return SessionPackageFiles { package_id: package_id, files: files.to_array() }
}

micro session_package_edges(input: SessionInput, package_id: utf8) -> SessionPackageEdges {
    let mut edges: ArrayList<SessionEdge> = ArrayList::new(0)
    let mut index: usize = 0
    while index < input.edges.length() {
        let edge: SessionEdge = input.edges⁅index⁆
        if edge.from_package == package_id {
            edges.push(edge)
        }
        index = index + 1
    }
    return SessionPackageEdges { package_id: package_id, edges: edges.to_array() }
}

micro session_same_package_files(left: SessionPackageFiles, right: SessionPackageFiles) -> bool {
    if left.files.length() != right.files.length() {
        return false
    }
    let mut index: usize = 0
    while index < left.files.length() {
        if !session_same_file(left.files⁅index⁆, right.files⁅index⁆) {
            return false
        }
        index = index + 1
    }
    return true
}

micro session_same_package_edges(left: SessionPackageEdges, right: SessionPackageEdges) -> bool {
    if left.edges.length() != right.edges.length() {
        return false
    }
    let mut index: usize = 0
    while index < left.edges.length() {
        let a: SessionEdge = left.edges⁅index⁆
        let b: SessionEdge = right.edges⁅index⁆
        if a.local_name != b.local_name || a.to_package != b.to_package {
            return false
        }
        index = index + 1
    }
    return true
}

# Enumerate the dependency closure once per package instance. This preserves
# the edge lists; it does not assign language meaning or decide cycle legality.
micro session_project_packages(mut reads: SessionReads, root: utf8) -> [utf8] {
    let mut packages: ArrayList<utf8> = ArrayList::new(0)
    packages.push(root)
    let mut index: usize = 0
    while index < packages.length() {
        let edges: [SessionEdge] = reads.package_dependencies(packages⁅index⁆)
        let mut next: usize = 0
        while next < edges.length() {
            let target: utf8 = edges⁅next⁆.to_package
            if !session_has_package(packages.to_array(), target) {
                packages.push(target)
            }
            next = next + 1
        }
        index = index + 1
    }
    return packages.to_array()
}
