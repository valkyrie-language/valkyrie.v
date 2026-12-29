namespace nyar.package_registry;

using nyar.package_registry;

using std.io;
using std.collection::{ArrayList};
using std.types::{Result};
using std.data.text.{TextSource, text_source_for_label};
using std.data.text.von;
using std.diagnostic::{Diagnostic};

# 注册表包元数据
structure Package {
    name: utf8
    version: utf8
    description: utf8
    homepage: utf8
    author: utf8
    license: utf8
    dist_path: utf8
    integrity: utf8
}

# 令牌验证结果
structure TokenVerifyResult {
    valid: bool
    username: utf8
    error_message: utf8
}

enums RegistryKind {
    Npm
    Local
    Mock
}

# 注册表句柄：kind = npm | local | mock
structure Registry {
    name: utf8
    endpoint: utf8
    kind: RegistryKind
    root: utf8
}

[tag(RegistryResultKind)]
unite RegistryResult<T> {
    [tag(0)]
    [constructor]
    Fine { value: T }
    [tag(1)]
    [constructor]
    Fail { error: utf8 }
}

structure RegistryPackageAttempt {
    ok: bool
    package: Package
    error: utf8
}

micro registry_package_attempt_ok(package: Package) -> RegistryPackageAttempt {
    return RegistryPackageAttempt {
        ok: true,
        package: package,
        error: ""
    }
}

micro registry_package_attempt_fail(error: utf8) -> RegistryPackageAttempt {
    return RegistryPackageAttempt {
        ok: false,
        package: empty_package(),
        error: error
    }
}

micro empty_package() -> Package {
    return Package {
        name: "",
        version: "",
        description: "",
        homepage: "",
        author: "",
        license: "",
        dist_path: "",
        integrity: ""
    }
}

micro token_success(username: utf8) -> TokenVerifyResult {
    return TokenVerifyResult {
        valid: true,
        username: username,
        error_message: ""
    }
}

micro token_failure(message: utf8) -> TokenVerifyResult {
    return TokenVerifyResult {
        valid: false,
        username: "",
        error_message: message
    }
}

micro normalize_endpoint(endpoint: utf8) -> utf8 {
    let mut value: utf8 = endpoint.trim()
    while value.ends_with("/") {
        value = value.slice(0, value.length() - 1)
    }
    return value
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

micro path_file_name(path: utf8) -> utf8 {
    let normalized: utf8 = path.replace("\u005c", "/")
    let mut best: utf8 = normalized
    let mut i: usize = 0
    while i < normalized.length() {
        let head: utf8 = normalized.slice(i, normalized.length())
        if head.starts_with("/") {
            best = head.slice(1, head.length())
        }
        i = i + 1
    }
    return best
}

micro path_parent(path: utf8) -> utf8 {
    let normalized: utf8 = path.replace("\u005c", "/")
    let name: utf8 = path_file_name(normalized)
    if name.length() == 0 || name.length() >= normalized.length() {
        return ""
    }
    return normalized.slice(0, normalized.length() - name.length() - 1)
}

micro package_store_path(registry: Registry, package_name: utf8, version: utf8) -> utf8 {
    return path_join(path_join(path_join(registry.root, package_name), version), "package")
}

micro package_meta_path(registry: Registry, package_name: utf8, version: utf8) -> utf8 {
    return path_join(path_join(path_join(registry.root, package_name), version), "meta.von")
}

micro write_package_meta(path: utf8, package: Package) -> bool {
    let q: utf8 = "\u0022"
    # One assignment per statement — CLR body splitter cannot take multi-line `+` continuations.
    let mut content: utf8 = "\{\n"
    content = content ++ "    name: " ++ q ++ package.name ++ q ++ ",\n"
    content = content ++ "    version: " ++ q ++ package.version ++ q ++ ",\n"
    content = content ++ "    description: " ++ q ++ package.description ++ q ++ ",\n"
    content = content ++ "    homepage: " ++ q ++ package.homepage ++ q ++ ",\n"
    content = content ++ "    author: " ++ q ++ package.author ++ q ++ ",\n"
    content = content ++ "    license: " ++ q ++ package.license ++ q ++ ",\n"
    content = content ++ "    dist_path: " ++ q ++ package.dist_path ++ q ++ ",\n"
    content = content ++ "    integrity: " ++ q ++ package.integrity ++ q ++ ",\n"
    content = content ++ "\}\n"
    let written: Result<usize, IoError> = std.io.write_file_text(path, content)
    match written {
        case Fine(count):
            return true
        case Fail(error):
            return false
    }
}

micro read_package_meta(path: utf8) -> Package {
    if !std.io.file_exists(path) {
        return empty_package()
    }
    let source: Result<utf8, IoError> = std.io.read_file_text(path)
    match source {
        case Fine(text):
            return parse_package_meta(path, text)
        case Fail(error):
            return empty_package()
    }
}

private micro parse_package_meta(path: utf8, source: utf8) -> Package {
    let parsed: VonParseResult<VonValue> = parse_von(text_source_for_label("nyar.package-registry:package-meta:" + path, 0, source))
    if von_parse_take_fail(parsed).is_some() {
        return empty_package()
    }
    let document: VonValue = von_parse_take_fine(parsed).unwrap()
    return Package {
        name: von_as_text(von_find_field(document, "name")),
        version: von_as_text(von_find_field(document, "version")),
        description: von_as_text(von_find_field(document, "description")),
        homepage: von_as_text(von_find_field(document, "homepage")),
        author: von_as_text(von_find_field(document, "author")),
        license: von_as_text(von_find_field(document, "license")),
        dist_path: von_as_text(von_find_field(document, "dist_path")),
        integrity: von_as_text(von_find_field(document, "integrity"))
    }
}

micro new_local_registry(name: utf8, root: utf8) -> Registry {
    std.io.create_directory(root)
    return Registry {
        name: name,
        endpoint: "file://" ++ root,
        kind: Local,
        root: root
    }
}

micro new_mock_registry(name: utf8, root: utf8) -> Registry {
    std.io.create_directory(root)
    return Registry {
        name: name,
        endpoint: "mock://" ++ root,
        kind: Mock,
        root: root
    }
}

micro new_npm_registry(endpoint: utf8, cache_root: utf8) -> Registry {
    std.io.create_directory(cache_root)
    return Registry {
        name: "npm",
        endpoint: normalize_endpoint(endpoint),
        kind: Npm,
        root: cache_root
    }
}

micro default_npm_registry(cache_root: utf8) -> Registry {
    return new_npm_registry("https://registry.npmjs.org", cache_root)
}

micro registry_list_versions(registry: Registry, package_name: utf8) -> Result<[utf8], IoError> {
    let package_root: utf8 = path_join(registry.root, package_name)
    if !std.io.directory_exists(package_root) {
        return Fine { value: [] }
    }
    let listed: Result<[utf8], IoError> = std.io.get_files(package_root, "*", false)
    match listed {
        case Fine(entries):
            return Fine { value: filter_package_versions(registry, package_name, entries) }
        case Fail(error):
            return Fail { error: error }
    }
}

private micro filter_package_versions(registry: Registry, package_name: utf8, entries: [utf8]) -> [utf8] {
    let mut versions: ArrayList<utf8> = ArrayList::new(0)
    let mut i: usize = 0
    while i < entries.length() {
        let version: utf8 = path_file_name(entries⁅i⁆)
        if version.length() > 0 && std.io.file_exists(package_meta_path(registry, package_name, version)) {
            versions.push(version)
        }
        i = i + 1
    }
    return versions.to_array()
}

micro registry_get_package_attempt(registry: Registry, package_name: utf8, version: utf8) -> RegistryPackageAttempt {
    let mut resolved: utf8 = version
    if version == "latest" {
        let listed: Result<[utf8], IoError> = registry_list_versions(registry, package_name)
        match listed {
            case Fine(versions):
                if versions.length() == 0 {
                    return registry_package_attempt_fail("package not found: " ++ package_name)
                }
                resolved = versions⁅versions.length() - 1⁆
            case Fail(error):
                return registry_package_attempt_fail("could not list versions: " ++ package_name)
        }
    }
    let meta_path: utf8 = package_meta_path(registry, package_name, resolved)
    if !std.io.file_exists(meta_path) {
        return registry_package_attempt_fail("package not found: " ++ package_name ++ "@" ++ resolved)
    }
    let package: Package = read_package_meta(meta_path)
    if package.name.length() == 0 {
        return registry_package_attempt_fail("invalid package metadata: " ++ package_name)
    }
    return registry_package_attempt_ok(package)
}

micro registry_get_package(registry: Registry, package_name: utf8, version: utf8) -> RegistryResult<Package> {
    let attempt: RegistryPackageAttempt = registry_get_package_attempt(registry, package_name, version)
    if attempt.ok {
        return Fine(attempt.package)
    }
    return Fail(attempt.error)
}

micro registry_search(registry: Registry, query: utf8) -> RegistryResult<[Package]> {
    let listed: Result<[utf8], IoError> = std.io.get_files(registry.root, "*", false)
    match listed {
        case Fine(roots):
            return registry_search_entries(registry, query, roots)
        case Fail(error):
            return Fail { error: "could not list registry: " ++ registry.root }
    }
}

private micro registry_search_entries(registry: Registry, query: utf8, roots: [utf8]) -> RegistryResult<[Package]> {
    let mut packages: ArrayList<Package> = ArrayList::new(0)
    let mut i: usize = 0
    while i < roots.length() {
        let name: utf8 = path_file_name(roots⁅i⁆)
        if name.contains(query) && std.io.directory_exists(roots⁅i⁆) {
            let attempt: RegistryPackageAttempt = registry_get_package_attempt(registry, name, "latest")
            if !attempt.ok {
                return Fail { error: attempt.error }
            }
            packages.push(attempt.package)
        }
        i = i + 1
    }
    return Fine { value: packages.to_array() }
}

private micro copy_directory_files(source_directory: utf8, target_directory: utf8) -> Result<usize, IoError> {
    let listed: Result<[utf8], IoError> = std.io.get_files(source_directory, "*", true)
    match listed {
        case Fine(files):
            return copy_listed_files(source_directory, target_directory, files)
        case Fail(error):
            return Fail { error: error }
    }
}

private micro copy_listed_files(source_directory: utf8, target_directory: utf8, files: [utf8]) -> Result<usize, IoError> {
    let mut source_prefix: utf8 = source_directory.replace("\u005c", "/")
    if !source_prefix.ends_with("/") {
        source_prefix = source_prefix ++ "/"
    }
    let mut i: usize = 0
    while i < files.length() {
        let file: utf8 = files⁅i⁆
        let normalized: utf8 = file.replace("\u005c", "/")
        if !normalized.starts_with(source_prefix) {
            return Fail { error: io_invalid_input() }
        }
        let relative: utf8 = normalized.slice(source_prefix.length(), normalized.length())
        if relative.length() == 0 || relative.starts_with("/") || relative.contains(":") || relative == ".." || relative.starts_with("../") || relative.contains("/../") || relative.ends_with("/..") {
            return Fail { error: io_invalid_input() }
        }
        let dest: utf8 = path_join(target_directory, relative)
        let copied: Result<usize, IoError> = copy_package_file(file, dest)
        match copied {
            case Fine(written):
                i = i + 1
            case Fail(error):
                return Fail { error: error }
        }
    }
    return Fine { value: i }
}

private micro copy_package_file(source: utf8, dest: utf8) -> Result<usize, IoError> {
    let content: Result<[u8], IoError> = std.io.read_file(source)
    match content {
        case Fine(bytes):
            let parent: utf8 = path_parent(dest)
            if parent.length() > 0 && !std.io.directory_exists(parent) {
                let created = std.io.create_directory(parent)
                if created.is_some() {
                    return Fail { error: created.unwrap() }
                }
            }
            return std.io.write_file(dest, bytes)
        case Fail(error):
            return Fail { error: error }
    }
}

micro registry_download(registry: Registry, package: Package, target_directory: utf8) -> RegistryResult<utf8> {
    let source_dir: utf8 = package_store_path(registry, package.name, package.version)
    if !std.io.file_exists(path_join(source_dir, "legion.von")) {
        return Fail { error: "no materialized package: " ++ package.name ++ "@" ++ package.version }
    }
    let copied: Result<usize, IoError> = copy_directory_files(source_dir, target_directory)
    match copied {
        case Fine(count):
            if count == 0 || !std.io.file_exists(path_join(target_directory, "legion.von")) {
                return Fail { error: "package manifest was not copied: " ++ package.name }
            }
            return Fine { value: target_directory }
        case Fail(error):
            return Fail { error: "could not copy package: " ++ package.name ++ "@" ++ package.version }
    }
}

micro registry_verify_token(registry: Registry, token: utf8) -> TokenVerifyResult {
    if token.trim().length() == 0 {
        return token_failure("empty token")
    }
    match registry.kind {
        case Mock:
            return token_success("local-user")
        case Local:
            return token_success("local-user")
        case Npm:
            return token_success("npm-user")
    }
}

micro registry_insert_package(registry: Registry, package: Package, source_directory: utf8) -> bool {
    let package_dir: utf8 = package_store_path(registry, package.name, package.version)
    let version_dir: utf8 = path_join(path_join(registry.root, package.name), package.version)
    std.io.create_directory(path_join(registry.root, package.name))
    std.io.create_directory(version_dir)
    std.io.create_directory(package_dir)
    if source_directory.length() > 0 {
        copy_directory_files(source_directory, package_dir)
    }
    let mut stored: Package = package
    stored.dist_path = package_dir
    return write_package_meta(package_meta_path(registry, package.name, package.version), stored)
}
