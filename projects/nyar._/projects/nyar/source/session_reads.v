namespace nyar;

using nyar;

using std.collection.{ArrayList};
using std.types.{Option, Some, None};

structure SessionSourceRead {
    file: SessionFileId
    observed: Option<SessionSource>
}

structure SessionEdgeRead {
    from_package: utf8
    local_name: utf8
    observed: Option<utf8>
}

structure SessionOptionRead {
    name: utf8
    observed: Option<utf8>
}

# 声明/成员候选空间读取记录。`observed` 为 None 表示本次查询观测到该空间内不存在
# 任何可绑定声明（负依赖）；新增同名/不可见声明后，本记录在复用核验时必须判定变化。
# 句柄是 owner 分配的不透明身份，Nyar 不解释其内容。
structure SessionDeclRead {
    scope: utf8
    name: utf8
    receiver: utf8
    observed: Option<[utf8]>
    index_result: Option<StageResultRef>
}

# Providers observe immutable inputs only through these accessors. Missing
# inputs are dependencies too. Providers must not read ambient mutable state.
class SessionReads {
    _input: SessionInput
    _demand: Option<SessionDemand>
    _sources: ArrayList<SessionSourceRead>
    _edges: ArrayList<SessionEdgeRead>
    _options: ArrayList<SessionOptionRead>
    _decls: ArrayList<SessionDeclRead>
    _package_files: ArrayList<SessionPackageFiles>
    _package_edges: ArrayList<SessionPackageEdges>
    _files: SessionSourceIndex
}

imply SessionReads {
    micro new(input: SessionInput, files: SessionSourceIndex) -> Self {
        return SessionReads {
            _input: input, _demand: None,
            _sources: ArrayList::new(0),
            _edges: ArrayList::new(0),
            _options: ArrayList::new(0),
            _decls: ArrayList::new(0),
            _package_files: ArrayList::new(0),
            _package_edges: ArrayList::new(0),
            _files: files
        }
    }

    micro demand(mut self) -> SessionDemand {
        self._demand = Some(self._input.demand)
        return self._input.demand
    }

    micro source(mut self, file: SessionFileId) -> Option<SessionSource> {
        let observed: Option<SessionSource> = self._files.lookup(file)
        self._sources.push(SessionSourceRead { file: file, observed: observed })
        return observed
    }

    micro dependency(mut self, from_package: utf8, local_name: utf8) -> Option<utf8> {
        let observed: Option<utf8> = self._files.dependency(from_package, local_name)
        self._edges.push(SessionEdgeRead { from_package: from_package, local_name: local_name, observed: observed })
        return observed
    }

    micro option(mut self, name: utf8) -> Option<utf8> {
        let observed: Option<utf8> = self._files.option(name)
        self._options.push(SessionOptionRead { name: name, observed: observed })
        return observed
    }

    # Record a read of a declaration / member candidate space. `observed` is None
    # when the query observed that no bindable declaration existed; that absence
    # is itself a dependency and must invalidate the query when a declaration appears.
    micro read_decl_space(mut self, scope: utf8, name: utf8, receiver: utf8, observed: Option<[utf8]>) -> unit {
        self._decls.push(SessionDeclRead { scope: scope, name: name, receiver: receiver, observed: observed, index_result: None })
    }

    # The same evidence is required for both a hit and an absent declaration.
    micro read_indexed_decl_space(mut self, scope: utf8, name: utf8, receiver: utf8, observed: Option<[utf8]>, index_result: StageResultRef) -> unit {
        self._decls.push(SessionDeclRead {
            scope: scope, name: name, receiver: receiver, observed: observed, index_result: Some(index_result)
        })
    }

    # Propagate the exact inputs of a completed child, including absent entries.
    micro observe_child(mut self, observations: SessionObservations) -> bool {
        if observations.decls.length() != 0 || !observations.matches_inputs(self._input, self._files) {
            return false
        }
        if observations.demand.is_some() { self._demand = observations.demand }
        let mut sources_index: usize = 0
        while sources_index < observations.sources.length() {
            self._sources.push(observations.sources⁅sources_index⁆)
            sources_index = sources_index + 1
        }
        let mut edges_index: usize = 0
        while edges_index < observations.edges.length() {
            self._edges.push(observations.edges⁅edges_index⁆)
            edges_index = edges_index + 1
        }
        let mut options_index: usize = 0
        while options_index < observations.options.length() {
            self._options.push(observations.options⁅options_index⁆)
            options_index = options_index + 1
        }
        let mut decls_index: usize = 0
        while decls_index < observations.decls.length() {
            self._decls.push(observations.decls⁅decls_index⁆)
            decls_index = decls_index + 1
        }
        let mut package_files_index: usize = 0
        while package_files_index < observations.package_files.length() {
            self._package_files.push(observations.package_files⁅package_files_index⁆)
            package_files_index = package_files_index + 1
        }
        let mut package_edges_index: usize = 0
        while package_edges_index < observations.package_edges.length() {
            self._package_edges.push(observations.package_edges⁅package_edges_index⁆)
            package_edges_index = package_edges_index + 1
        }
        return true
    }

    micro observations(self) -> SessionObservations {
        return SessionObservations {
            demand: self._demand, sources: self._sources.to_array(),
            edges: self._edges.to_array(),
            options: self._options.to_array(),
            decls: self._decls.to_array(),
            package_files: self._package_files.to_array(),
            package_edges: self._package_edges.to_array()
        }
    }

    # These lists are observations in their own right, including empty lists.
    # Reading file identities does not read their text or versions.
    micro package_files(mut self, package_id: utf8) -> [SessionFileId] {
        let observed: SessionPackageFiles = self._files.package_files(package_id)
        self._package_files.push(observed)
        return observed.files
    }

    micro package_dependencies(mut self, package_id: utf8) -> [SessionEdge] {
        let observed: SessionPackageEdges = self._files.package_edges(package_id)
        self._package_edges.push(observed)
        return observed.edges
    }
}

structure SessionObservations {
    demand: Option<SessionDemand>
    sources: [SessionSourceRead]
    edges: [SessionEdgeRead]
    options: [SessionOptionRead]
    decls: [SessionDeclRead]
    package_files: [SessionPackageFiles]
    package_edges: [SessionPackageEdges]
}

imply SessionObservations {
    micro matches(self, input: SessionInput) -> bool {
        # A raw snapshot cannot validate language-owned declaration facts.
        let mut files: SessionSourceIndex = SessionSourceIndex::new()
        return session_index_input(input, files) && self.matches_indexed(input, files)
    }

    micro matches_indexed(self, input: SessionInput, files: SessionSourceIndex) -> bool {
        return self.decls.length() == 0 && self.matches_inputs(input, files)
    }

    micro matches_inputs(self, input: SessionInput, files: SessionSourceIndex) -> bool {
        if self.demand.is_some() && !session_same_demand(self.demand.unwrap(), input.demand) { return false }
        let _items_sources: [SessionSourceRead] = self.sources
        let mut _index_sources: usize = 0
        while _index_sources < _items_sources.length() {
            let read: SessionSourceRead = _items_sources⁅_index_sources⁆
            let current: Option<SessionSource> = files.lookup(read.file)
            if current.is_some() != read.observed.is_some() {
                return false
            }
            if current.is_some() {
                let next: SessionSource = current.unwrap()
                let previous: SessionSource = read.observed.unwrap()
                if next.version != previous.version || next.text != previous.text {
                    return false
                }
            }
            _index_sources = _index_sources + 1
        }
        let _items_edges: [SessionEdgeRead] = self.edges
        let mut _index_edges: usize = 0
        while _index_edges < _items_edges.length() {
            let read: SessionEdgeRead = _items_edges⁅_index_edges⁆
            if !session_same_optional_text(read.observed, files.dependency(read.from_package, read.local_name)) {
                return false
            }
            _index_edges = _index_edges + 1
        }
        let _items_options: [SessionOptionRead] = self.options
        let mut _index_options: usize = 0
        while _index_options < _items_options.length() {
            let read: SessionOptionRead = _items_options⁅_index_options⁆
            if !session_same_optional_text(read.observed, files.option(read.name)) {
                return false
            }
            _index_options = _index_options + 1
        }
        let mut file_index: usize = 0
        while file_index < self.package_files.length() {
            let read: SessionPackageFiles = self.package_files⁅file_index⁆
            if !session_same_package_files(read, files.package_files(read.package_id)) {
                return false
            }
            file_index = file_index + 1
        }
        let mut edge_index: usize = 0
        while edge_index < self.package_edges.length() {
            let read: SessionPackageEdges = self.package_edges⁅edge_index⁆
            if !session_same_package_edges(read, files.package_edges(read.package_id)) {
                return false
            }
            edge_index = edge_index + 1
        }
        return true
    }
}

micro session_same_optional_text(left: Option<utf8>, right: Option<utf8>) -> bool {
    if left.is_some() != right.is_some() {
        return false
    }
    if left.is_some() {
        return left.unwrap() == right.unwrap()
    }
    return true
}
