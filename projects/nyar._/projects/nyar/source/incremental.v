namespace nyar;

using nyar;

using std.collection.{ArrayList, HashMap};
using std.types.{Option, None};
using std.text.{Utf8Builder};

# Nyar 通用失效图：只记录查询读取了哪些结构化依赖身份，以及谁依赖它。
# 本文件不感知具体语言、包管理器或结果类型；语言/分析/目标各自拥有自己的结果、
# 等价性与诊断。失效沿实际读取的依赖边传播，禁止整库重算。
#
# 历史版本曾用 utf8 值 + utf8 依赖列表 + 线性包含扫描充当增量（字符串键伪增量），
# 已物理废除：查询结果不再是 utf8 载体，依赖身份是结构化的 DependencyId，
# 从属边经 HashMap 索引，失效不再线性扫描每条查询的依赖列表。

enums DependencyKind {
    Source
    Edge
    Option
    DeclSpace
    ChildQuery
    PackageFiles
    PackageEdges
}

# 结构化依赖身份。Nyar 只持有身份键，不持有依赖指向的语言事实。
# package_id 标识所属包实例；local 是包内可读名（路径、导入名、选项名、句柄名）；
# detail 区分同一 local 下的不同观测面（接收者、子查询阶段等）。
structure DependencyId {
    kind: DependencyKind
    package_id: utf8
    local: utf8
    detail: utf8
}

micro dependency_kind_code(kind: DependencyKind) -> u64 {
    match kind {
        case Source:
            return 1
        case Edge:
            return 2
        case Option:
            return 3
        case DeclSpace:
            return 4
        case ChildQuery:
            return 5
        case PackageFiles: return 6
        case PackageEdges: return 7
    }
}

micro dependency_equal(a: DependencyId, b: DependencyId) -> bool {
    if dependency_kind_code(a.kind) != dependency_kind_code(b.kind) {
        return false
    }
    return a.package_id == b.package_id && a.local == b.local && a.detail == b.detail
}

# Prefix variable fields by their byte length; package names and handles
# are opaque and may themselves contain separators.
micro dependency_key(id: DependencyId) -> utf8 {
    let mut builder: Utf8Builder = Utf8Builder::new(32)
    builder.append_u64(dependency_kind_code(id.kind))
    builder.append(':' as char)
    builder.append_u64(id.package_id.byte_length() as u64)
    builder.append(':' as char)
    builder.append(id.package_id)
    builder.append_u64(id.local.byte_length() as u64)
    builder.append(':' as char)
    builder.append(id.local)
    builder.append(id.detail)
    return builder.build()
}

structure InvalidationNode {
    deps: [DependencyId]
    output: DependencyId
    valid: bool
}

class InvalidationGraph {
    _nodes: HashMap<u64, InvalidationNode>
    _producers: HashMap<utf8, u64>
    _dependents: HashMap<utf8, ArrayList<u64>>
    _invalidated: usize
}

imply InvalidationGraph {
    micro new() -> Self {
        return InvalidationGraph {
            _nodes: HashMap::new(0), _producers: HashMap::new(0),
            _dependents: HashMap::new(0), _invalidated: 0
        }
    }

    micro invalidated_count(self) -> usize { return self._invalidated }

    micro is_valid(self, query_key: u64) -> bool {
        let existing: Option<InvalidationNode> = self._nodes.get(query_key)
        return existing.is_some() && existing.unwrap().valid
    }

    micro producer(self, output: DependencyId) -> Option<u64> {
        if output.local == "" { return None }
        return self._producers.get(dependency_key(output))
    }

    micro detach(mut self, query_key: u64, node: InvalidationNode) -> unit {
        let mut index: usize = 0
        while index < node.deps.length() {
            let key: utf8 = dependency_key(node.deps⁅index⁆)
            let readers: Option<ArrayList<u64>> = self._dependents.get(key)
            if readers.is_some() {
                let mut list: ArrayList<u64> = readers.unwrap()
                let mut pos: usize = 0
                while pos < list.length() {
                    if list⁅pos⁆ == query_key {
                        list.remove(pos + 1)
                        break
                    }
                    pos = pos + 1
                }
                if list.length() == 0 { self._dependents.remove(key) }
            }
            index = index + 1
        }
        if node.output.local != "" {
            self._producers.remove(dependency_key(node.output))
            self.invalidate(node.output)
        }
    }

    # Only committed result handles are legal child edges. Diagnostics with
    # no result may be memoized but cannot become another query's input.
    micro record(mut self, query_key: u64, output: DependencyId, deps: [DependencyId]) -> bool {
        let previous: Option<u64> = self.producer(output)
        if previous.is_some() && previous.unwrap() != query_key { return false }
        let existing: Option<InvalidationNode> = self._nodes.get(query_key)
        if existing.is_some() { self.detach(query_key, existing.unwrap()) }
        let mut index: usize = 0
        while index < deps.length() {
            let key: utf8 = dependency_key(deps⁅index⁆)
            let readers: Option<ArrayList<u64>> = self._dependents.get(key)
            if readers.is_some() {
                let mut list: ArrayList<u64> = readers.unwrap()
                if !list.contains(query_key) { list.push(query_key) }
            }
            else {
                let mut list: ArrayList<u64> = ArrayList::new(1)
                list.push(query_key)
                self._dependents.insert(key, list)
            }
            index = index + 1
        }
        if output.local != "" { self._producers.insert(dependency_key(output), query_key) }
        self._nodes.insert(query_key, InvalidationNode { deps: deps, output: output, valid: true })
        return true
    }

    # Follow outputs, never the other inputs of a reader. A query sharing
    # an unchanged input with an invalidated sibling remains valid.
    micro invalidate(mut self, dep: DependencyId) -> usize {
        let mut queue: ArrayList<DependencyId> = ArrayList::new(1)
        queue.push(dep)
        let mut newly: usize = 0
        let mut cursor: usize = 0
        while cursor < queue.length() {
            let readers: Option<ArrayList<u64>> = self._dependents.get(dependency_key(queue⁅cursor⁆))
            cursor = cursor + 1
            if readers.is_none() { continue }
            let list: ArrayList<u64> = readers.unwrap()
            let mut index: usize = 0
            while index < list.length() {
                let key: u64 = list⁅index⁆
                index = index + 1
                let existing: Option<InvalidationNode> = self._nodes.get(key)
                if existing.is_none() || !existing.unwrap().valid { continue }
                let node: InvalidationNode = existing.unwrap()
                self._nodes.insert(key, InvalidationNode { deps: node.deps, output: node.output, valid: false })
                newly = newly + 1
                if node.output.local != "" { queue.push(node.output) }
            }
        }
        self._invalidated = self._invalidated + newly
        return newly
    }

    micro clear(mut self) -> unit {
        self._nodes.clear()
        self._dependents.clear()
        self._producers.clear()
        self._invalidated = 0
    }
}
