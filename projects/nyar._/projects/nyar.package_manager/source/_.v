namespace nyar.package_manager;

using nyar.package_manager;

using std.io;
using std.collection::{ArrayList};
using std.types::{Option, Result};
using std.data.text.{TextSource, text_source_for_label};
using std.data.text.von;
using nyar.package_registry;

# package 清单中的依赖项
structure PackageDependency {
    name: utf8
    version: utf8
    is_workspace: bool
}

# package 清单（面向安装/发布，独立于产物信道 publish[]）
structure PackageManifest {
    name: utf8
    version: utf8
    description: utf8
    homepage: utf8
    license: utf8
    registry: utf8
    access: utf8
    tag: utf8
    dependencies: [PackageDependency]
}

# lock 条目
structure LockEntry {
    name: utf8
    version: utf8
    registry: utf8
    resolved: utf8
    integrity: utf8
    is_workspace: bool
    install_path: utf8
}

# lock 文件
structure LockFile {
    version: utf8
    packages: [LockEntry]
    path: utf8
}

# 包管理器上下文
structure PackageManager {
    root: utf8
    registry: Registry
    lock_file: LockFile
    manifest: PackageManifest
    has_manifest: bool
    frozen_lockfile: bool
}

[tag(PmResultKind)]
unite PmResult<T> {
    [tag(0)]
    [constructor]
    Fine { value: T }
    [tag(1)]
    [constructor]
    Fail { error: utf8 }
}

structure PackageInstallAttempt {
    ok: bool
    package: Package
    error: utf8
}

structure CountInstallAttempt {
    ok: bool
    count: usize
    error: utf8
}

micro empty_manifest() -> PackageManifest {
    return PackageManifest {
        name: "",
        version: "0.1.0",
        description: "",
        homepage: "",
        license: "",
        registry: "npm",
        access: "public",
        tag: "latest",
        dependencies: []
    }
}

micro empty_lock(path: utf8) -> LockFile {
    return LockFile {
        version: "1",
        packages: [],
        path: path
    }
}

micro path_join(base: utf8, child: utf8) -> utf8 {
    let sep: utf8 = "\u005c"
    let left: utf8 = base.replace(sep, "/")
    let right: utf8 = child.replace(sep, "/")
    if left.length() == 0 {
        return right
    }
    if right.length() == 0 {
        return left
    }
    if left.ends_with("/") {
        return left ++ right
    }
    return left ++ "/" ++ right
}

micro manifest_path(root: utf8) -> utf8 {
    return path_join(root, "legion.von")
}

micro lock_path(root: utf8) -> utf8 {
    return path_join(root, "legion-lock.von")
}

micro vendors_path(root: utf8) -> utf8 {
    return path_join(root, "vendors")
}

micro parse_dependency_field(name: utf8, value: VonValue) -> PackageDependency {
    let mut version: utf8 = ""
    let mut is_workspace: bool = false
    if von_is_object(value) {
        version = von_as_text(von_find_field(value, "version"))
    }
    else {
        version = von_as_text(value)
    }
    if version == "workspace" || version.starts_with("workspace:") {
        is_workspace = true
    }
    return PackageDependency {
        name: name,
        version: version,
        is_workspace: is_workspace
    }
}

micro load_package_manifest(root: utf8) -> PmResult<PackageManifest> {
    let path: utf8 = manifest_path(root)
    if !std.io.file_exists(path) {
        return Fail { error: "missing legion.von" }
    }
    let source: Result<utf8, IoError> = std.io.read_file_text(path)
    match source {
        case Fine(text):
            return parse_package_manifest(path, text)
        case Fail(error):
            return Fail { error: "could not read legion.von: " ++ path }
    }
}

private micro parse_package_manifest(path: utf8, source: utf8) -> PmResult<PackageManifest> {
    let parsed: VonParseResult<VonValue> = parse_von(text_source_for_label("nyar.package-manager:manifest:" + path, 0, source))
    if von_parse_take_fail(parsed).is_some() {
        return Fail { error: "invalid legion.von" }
    }
    let document: VonValue = von_parse_take_fine(parsed).unwrap()
    let deps_value: VonValue = von_find_field(document, "dependencies")
    let fields: [VonField] = von_as_object(deps_value)
    let mut dependencies: ArrayList<PackageDependency> = ArrayList::new(fields.length())
    let mut i: usize = 0
    while i < fields.length() {
        let field: VonField = fields⁅i⁆
        dependencies.push(parse_dependency_field(field.name, field.value))
        i = i + 1
    }

    let publish_config: VonValue = von_find_field(document, "publishConfig")
    let mut registry: utf8 = "npm"
    let mut access: utf8 = "public"
    let mut tag: utf8 = "latest"
    if von_is_object(publish_config) {
        let registry_text: utf8 = von_as_text(von_find_field(publish_config, "registry"))
        if registry_text.length() > 0 {
            registry = registry_text
        }
        let access_text: utf8 = von_as_text(von_find_field(publish_config, "access"))
        if access_text.length() > 0 {
            access = access_text
        }
        let tag_text: utf8 = von_as_text(von_find_field(publish_config, "tag"))
        if tag_text.length() > 0 {
            tag = tag_text
        }
    }

    let manifest: PackageManifest = PackageManifest {
        name: von_as_text(von_find_field(document, "name")),
        version: von_as_text(von_find_field(document, "version")),
        description: von_as_text(von_find_field(document, "description")),
        homepage: von_as_text(von_find_field(document, "homepage")),
        license: von_as_text(von_find_field(document, "license")),
        registry: registry,
        access: access,
        tag: tag,
        dependencies: dependencies.to_array()
    }
    return Fine { value: manifest }
}

micro save_lock_file(lock: LockFile) -> bool {
    let q: utf8 = "\u0022"
    let mut content: utf8 = "\{\n    version: " ++ q ++ lock.version ++ q ++ ",\n    packages: \{\n"
    let mut i: usize = 0
    while i < lock.packages.length() {
        let entry: LockEntry = lock.packages⁅i⁆
        let key: utf8 = entry.name ++ "@" ++ entry.version
        content = content ++ "        " ++ q ++ key ++ q ++ ": \{\n"
        content = content ++ "            name: " ++ q ++ entry.name ++ q ++ ",\n"
        content = content ++ "            version: " ++ q ++ entry.version ++ q ++ ",\n"
        content = content ++ "            registry: " ++ q ++ entry.registry ++ q ++ ",\n"
        content = content ++ "            resolved: " ++ q ++ entry.resolved ++ q ++ ",\n"
        content = content ++ "            integrity: " ++ q ++ entry.integrity ++ q ++ ",\n"
        content = content ++ "            install_path: " ++ q ++ entry.install_path ++ q ++ ",\n"
        if entry.is_workspace {
            content = content ++ "            is_workspace: true,\n"
        }
        content = content ++ "        \},\n"
        i = i + 1
    }
    content = content ++ "    \},\n\}\n"
    let written: Result<usize, IoError> = std.io.write_file_text(lock.path, content)
    match written {
        case Fine(count):
            return true
        case Fail(error):
            return false
    }
}

micro load_lock_file(root: utf8) -> LockFile {
    let path: utf8 = lock_path(root)
    if !std.io.file_exists(path) {
        return empty_lock(path)
    }
    let source: Result<utf8, IoError> = std.io.read_file_text(path)
    match source {
        case Fine(text):
            return parse_lock_file(path, text)
        case Fail(error):
            return empty_lock(path)
    }
}

private micro parse_lock_file(path: utf8, source: utf8) -> LockFile {
    let mut lock: LockFile = empty_lock(path)
    let parsed: VonParseResult<VonValue> = parse_von(text_source_for_label("nyar.package-manager:lock:" + path, 0, source))
    if von_parse_take_fail(parsed).is_none() {
        let document: VonValue = von_parse_take_fine(parsed).unwrap()
        lock.version = von_as_text(von_find_field(document, "version"))
        let packages_value: VonValue = von_find_field(document, "packages")
        let fields: [VonField] = von_as_object(packages_value)
        let mut entries: ArrayList<LockEntry> = ArrayList::new(fields.length())
        let mut i: usize = 0
        while i < fields.length() {
            let field: VonField = fields⁅i⁆
            let entry_value: VonValue = field.value
            entries.push(LockEntry {
                name: von_as_text(von_find_field(entry_value, "name")),
                version: von_as_text(von_find_field(entry_value, "version")),
                registry: von_as_text(von_find_field(entry_value, "registry")),
                resolved: von_as_text(von_find_field(entry_value, "resolved")),
                integrity: von_as_text(von_find_field(entry_value, "integrity")),
                is_workspace: von_as_bool(von_find_field(entry_value, "is_workspace")),
                install_path: von_as_text(von_find_field(entry_value, "install_path"))
            })
            i = i + 1
        }
        lock.packages = entries.to_array()
    }
    return lock
}

micro lock_has_package(lock: LockFile, name: utf8, version: utf8) -> bool {
    let mut i: usize = 0
    while i < lock.packages.length() {
        let entry: LockEntry = lock.packages⁅i⁆
        if entry.name == name && (version == "latest" || entry.version == version) {
            return true
        }
        i = i + 1
    }
    return false
}

micro lock_remove_package(mut lock: LockFile, name: utf8) -> unit {
    lock.packages = lock_without_package(lock, name).to_array()
}

private micro lock_without_package(lock: LockFile, name: utf8) -> ArrayList<LockEntry> {
    let mut next: ArrayList<LockEntry> = ArrayList::new(lock.packages.length())
    let mut i: usize = 0
    while i < lock.packages.length() {
        if lock.packages⁅i⁆.name != name {
            next.push(lock.packages⁅i⁆)
        }
        i = i + 1
    }
    return next
}

micro lock_add_package(mut lock: LockFile, package: Package, registry_name: utf8, install_path: utf8) -> unit {
    let mut next: ArrayList<LockEntry> = lock_without_package(lock, package.name)
    next.push(LockEntry {
        name: package.name,
        version: package.version,
        registry: registry_name,
        resolved: package.dist_path,
        integrity: package.integrity,
        is_workspace: false,
        install_path: install_path
    })
    lock.packages = next.to_array()
}

micro open_package_manager(root: utf8, registry: Registry) -> PackageManager {
    let mut manager: PackageManager = PackageManager {
        root: root,
        registry: registry,
        lock_file: load_lock_file(root),
        manifest: empty_manifest(),
        has_manifest: false,
        frozen_lockfile: false
    }
    let loaded: PmResult<PackageManifest> = load_package_manifest(root)
    match loaded {
        case Fine(manifest):
            manager.manifest = manifest
            manager.has_manifest = true
        case Fail(error):
            return manager
    }
    return manager
}

micro manager_install_one_attempt(mut manager: PackageManager, package_name: utf8, version: utf8) -> PackageInstallAttempt {
    if manager.frozen_lockfile && version != "latest" && !lock_has_package(manager.lock_file, package_name, version) {
        return PackageInstallAttempt {
            ok: false,
            package: empty_package(),
            error: "frozen lockfile missing " ++ package_name ++ "@" ++ version
        }
    }

    let lookup: RegistryPackageAttempt = registry_get_package_attempt(manager.registry, package_name, version)
    if !lookup.ok {
        return PackageInstallAttempt {
            ok: false,
            package: empty_package(),
            error: lookup.error
        }
    }
    let package: Package = lookup.package
    let install_dir: utf8 = path_join(path_join(vendors_path(manager.root), manager.registry.name), package.name ++ "@" ++ package.version)
    std.io.create_directory(vendors_path(manager.root))
    std.io.create_directory(path_join(vendors_path(manager.root), manager.registry.name))
    let downloaded: RegistryResult<utf8> = registry_download(manager.registry, package, install_dir)
    match downloaded {
        case Fine(path):
            return record_package_install(manager, package, path)
        case Fail(error):
            return PackageInstallAttempt { ok: false, package: empty_package(), error: error }
    }
}

private micro record_package_install(mut manager: PackageManager, package: Package, path: utf8) -> PackageInstallAttempt {
    lock_add_package(manager.lock_file, package, manager.registry.name, path)
    if !save_lock_file(manager.lock_file) {
        return PackageInstallAttempt { ok: false, package: empty_package(), error: "could not save package lockfile" }
    }
    return PackageInstallAttempt {
        ok: true,
        package: package,
        error: ""
    }
}

micro manager_install_one(mut manager: PackageManager, package_name: utf8, version: utf8) -> PmResult<Package> {
    let attempt: PackageInstallAttempt = manager_install_one_attempt(manager, package_name, version)
    if attempt.ok {
        return Fine(attempt.package)
    }
    return Fail(attempt.error)
}

micro manager_install_dependencies_attempt(mut manager: PackageManager) -> CountInstallAttempt {
    if !manager.has_manifest {
        return CountInstallAttempt {
            ok: false,
            count: 0,
            error: "current directory is not a package"
        }
    }
    let mut count: usize = 0
    let mut i: usize = 0
    while i < manager.manifest.dependencies.length() {
        let dependency: PackageDependency = manager.manifest.dependencies⁅i⁆
        if dependency.is_workspace {
            i = i + 1
            continue
        }
        let mut version: utf8 = dependency.version
        if version.length() == 0 {
            version = "latest"
        }
        let install_attempt: PackageInstallAttempt = manager_install_one_attempt(manager, dependency.name, version)
        if !install_attempt.ok {
            return CountInstallAttempt {
                ok: false,
                count: 0,
                error: install_attempt.error
            }
        }
        let unused: utf8 = install_attempt.package.name
        count = count + 1
        i = i + 1
    }
    return CountInstallAttempt {
        ok: true,
        count: count,
        error: ""
    }
}

micro manager_install_dependencies(mut manager: PackageManager) -> PmResult<usize> {
    let attempt: CountInstallAttempt = manager_install_dependencies_attempt(manager)
    if attempt.ok {
        return Fine(attempt.count)
    }
    return Fail(attempt.error)
}

micro manager_search(manager: PackageManager, query: utf8) -> RegistryResult<[Package]> {
    return registry_search(manager.registry, query)
}

micro manager_info_attempt(manager: PackageManager, package_name: utf8) -> RegistryPackageAttempt {
    return registry_get_package_attempt(manager.registry, package_name, "latest")
}

micro manager_info(manager: PackageManager, package_name: utf8) -> PmResult<Package> {
    let attempt: RegistryPackageAttempt = manager_info_attempt(manager, package_name)
    if attempt.ok {
        return Fine(attempt.package)
    }
    return Fail(attempt.error)
}

micro manager_vendor_login(manager: PackageManager, token: utf8) -> TokenVerifyResult {
    return registry_verify_token(manager.registry, token)
}
