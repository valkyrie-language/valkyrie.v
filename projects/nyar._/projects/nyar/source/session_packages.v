namespace nyar;

using nyar;

using std.collection.{ArrayList, HashMap};

structure SessionPackageFiles {
    package_id: utf8
    files: [SessionFileId]
}

structure SessionPackageEdges {
    package_id: utf8
    edges: [SessionEdge]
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
    let mut seen: HashMap<utf8, usize> = HashMap::new(0)
    seen.insert(root, 0)
    packages.push(root)
    let mut index: usize = 0
    while index < packages.length() {
        let edges: [SessionEdge] = reads.package_dependencies(packages⁅index⁆)
        let mut next: usize = 0
        while next < edges.length() {
            let target: utf8 = edges⁅next⁆.to_package
            if !seen.contains_key(target) {
                seen.insert(target, packages.length())
                packages.push(target)
            }
            next = next + 1
        }
        index = index + 1
    }
    return packages.to_array()
}
