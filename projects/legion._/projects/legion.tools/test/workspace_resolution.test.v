namespace legion;

using legion;
using nyar;
using std.data.text.{TextSource, text_source_for_label};
using std.data.text.von;
using std.types.{Fine, Fail};

micro workspace_candidate_probe(reversed: bool) -> i64 {
    let source: utf8 = r"""{name: "root", artifact: "library", dependencies: {
        first: {package: "math", version: "workspace:1"},
        second: {package: "math", version: "2"},
        unpinned: {package: "math", version: "workspace"},
        missing: {package: "math", version: "3"}
    }, build: [{target: "node"}]}"""
    let document: VonValue = match parse_von(text_source_for_label("legion.workspace-test", 0, source)) {
        case Fine(value): value
        case Fail(error): return -1
    }
    let manifest: LegionProjectManifest = match legion_project_manifest_from_von(document, "", false, false, false, "en-US") {
        case Fine(value): value
        case Fail(error): return -2
    }
    let targets: [utf8] = legion_manifest_targets(manifest, "all")
    if targets.length() != 1 || targets⁅0⁆ != "node" { return -3 }
    let mut catalog: PackageCandidates = PackageCandidates::new()
    let left_candidate: PackageCandidate = PackageCandidate { name: "math", version: "1", abi: "", origin: "left" }
    let right_candidate: PackageCandidate = PackageCandidate { name: "math", version: "2", abi: "", origin: "right" }
    catalog.add(PackageCandidate { name: "different", version: "1", abi: "", origin: "math" })
    if reversed { catalog.add(right_candidate) }
    catalog.add(left_candidate)
    if !reversed { catalog.add(right_candidate) }
    let names: [utf8] = ["first", "second", "unpinned", "missing"]
    let mut index: usize = 0
    while index < names.length() {
        let dep: LegionDependency = legion_dependency_requirement(manifest, names⁅index⁆)
        if dep.name != names⁅index⁆ || dep.package_name != "math" { return -4 }
        match catalog.resolve(legion_workspace_requirement(dep)) {
            case PackageSelected { candidate }:
                if index >= 2 { return -5 }
                if index == 0 && candidate.origin != "left" { return -6 }
                if index == 1 && candidate.origin != "right" { return -7 }
            case PackageAmbiguous { first, second }:
                if index != 2 { return -8 }
            case PackageUnsatisfied:
                if index != 3 { return -9 }
            else: return -10
        }
        index = index + 1
    }
    let invalid: [utf8] = [
        r"""{old: {package: "math", version: "1"}, old: {package: "math", version: "2"}}""",
        r"""{old: {package: ""}}""",
        r"""{old: {package: "math", version: false}}""",
        r"""{old: {abi: "X", abi: "Y"}}""",
        r"""{old: true}""",
        "[]"
    ]
    let mut bad_index: usize = 0
    while bad_index < invalid.length() {
        let bad: VonValue = match parse_von(text_source_for_label("legion.workspace-test:invalid", 0, invalid⁅bad_index⁆)) {
            case Fine(value): value
            case Fail(error): return -11
        }
        match legion_collect_dependencies(bad, "en-US") {
            case Fine(values): return -12
            case Fail(error): ()
        }
        bad_index = bad_index + 1
    }
    return 42
}

[test]
micro test_workspace_dependencies_bind_by_declared_name_and_constraint() {
    if workspace_candidate_probe(false) != 42 || workspace_candidate_probe(true) != 42 {
        std::types::panic("workspace package identity changed with member order")
    }
}
