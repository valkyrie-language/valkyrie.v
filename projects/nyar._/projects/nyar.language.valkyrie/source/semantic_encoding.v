namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar;
using std.collection.{ArrayList, HashMap, sort};
using std.data.digest.{digest_hex_text, digest_sha256};
using std.text.{Utf8Builder};
using std.types.{Result, Fine, Fail, Some, None};

# Length-delimited UTF-8 atoms are a wire encoding only. No selector or
# symbol lookup consumes a serialized identity.
class SemanticEncoding {
    bytes: Utf8Builder
    valid: bool
}

imply SemanticEncoding {
    micro new() -> Self {
        return SemanticEncoding { bytes: Utf8Builder::new(128), valid: true }
    }

    micro atom(mut self, text: utf8) -> unit {
        self.bytes.append_u64(text.byte_length() as u64)
        let delimiter: char = ':'
        self.bytes.append(delimiter)
        self.bytes.append(text)
    }

    micro number(mut self, value: usize) -> unit {
        self.atom("{value}")
    }

    micro flag(mut self, value: bool) -> unit {
        if value { self.atom("true") } else { self.atom("false") }
    }

    micro digest(self) -> Result<utf8, utf8> {
        if !self.valid { return Fail("incomplete semantic encoding") }
        return Fine(digest_hex_text(digest_sha256(self.bytes.build().bytes())))
    }
}

# Traverse sorted dependency aliases breadth first. The first route to a
# package is unique even for diamonds or multiple versions with one name.
# Never parse the build system's opaque, possibly absolute package id.
private micro evidence_routes(index: SessionSourceIndex, root: utf8) -> Result<HashMap<utf8, utf8>, utf8> {
    let mut routes: HashMap<utf8, utf8> = HashMap::new(0)
    let mut queue: ArrayList<utf8> = ArrayList::new(1)
    queue.push(root)
    routes.insert(root, "")
    let mut i: usize = 0
    while i < queue.length() {
        let parent: utf8 = queue⁅i⁆
        let edges: [SessionEdge] = index.package_edges(parent).edges
        let mut names: ArrayList<utf8> = ArrayList::new(edges.length())
        let mut j: usize = 0
        while j < edges.length() {
            names.push(edges⁅j⁆.local_name)
            j = j + 1
        }
        let mut ordered: [utf8] = names.to_array()
        sort(ordered)
        j = 0
        while j < ordered.length() {
            let name: utf8 = ordered⁅j⁆
            let child: utf8 = match index.dependency(parent, name) {
                case Some(value): value
                case None: return Fail("missing package edge")
            }
            if routes.get(child).is_none() {
                let mut route: SemanticEncoding = SemanticEncoding::new()
                route.atom(routes.get(parent).unwrap())
                route.atom(name)
                routes.insert(child, route.digest().unwrap())
                queue.push(child)
            }
            j = j + 1
        }
        i = i + 1
    }
    return Fine(routes)
}

micro evidence_files(snapshot: SessionInput, root: utf8, origins: DeclarationOrigins) -> Result<[utf8], utf8> {
    let mut index: SessionSourceIndex = SessionSourceIndex::new()
    if !session_index_input(snapshot, index) || !index.has_package(root) { return Fail("invalid source snapshot") }
    let routes: HashMap<utf8, utf8> = match evidence_routes(index, root) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut files: ArrayList<utf8> = ArrayList::new(origins.files.length())
    let mut i: usize = 0
    while i < origins.files.length() {
        let file: SessionFileId = origins.files⁅i⁆
        if index.lookup(file).is_none() { return Fail("unobserved declaration file") }
        let route: utf8 = match routes.get(file.package_id) {
            case Some(value): value
            case None: return Fail("unreachable package")
        }
        let prefix: utf8 = match index.option("package_dir." ++ file.package_id) {
            case Some(dir): if dir.ends_with("/") { dir } else { dir ++ "/" }
            case None: return Fail("missing package root")
        }
        if !file.path.starts_with(prefix) || file.path.length() <= prefix.length() { return Fail("file outside package") }
        let mut encoded: SemanticEncoding = SemanticEncoding::new()
        encoded.atom(route)
        encoded.atom(file.path.slice(prefix.length(), file.path.length() - prefix.length()))
        files.push(encoded.digest().unwrap())
        i = i + 1
    }
    return Fine(files.to_array())
}
