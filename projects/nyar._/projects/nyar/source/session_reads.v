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

# Providers observe immutable inputs only through these accessors. Missing
# inputs are dependencies too. Providers must not read ambient mutable state.
class SessionReads {
    _input: SessionInput
    _sources: ArrayList<SessionSourceRead>
    _edges: ArrayList<SessionEdgeRead>
    _options: ArrayList<SessionOptionRead>
    _package_files: ArrayList<SessionPackageFiles>
    _package_edges: ArrayList<SessionPackageEdges>
}

imply SessionReads {
    micro new(input: SessionInput) -> Self {
        return SessionReads {
            _input: input,
            _sources: ArrayList::new(0),
            _edges: ArrayList::new(0),
            _options: ArrayList::new(0),
            _package_files: ArrayList::new(0),
            _package_edges: ArrayList::new(0)
        }
    }

    micro source(mut self, file: SessionFileId) -> Option<SessionSource> {
        let observed: Option<SessionSource> = session_source(self._input, file)
        self._sources.push(SessionSourceRead { file: file, observed: observed })
        return observed
    }

    micro dependency(mut self, from_package: utf8, local_name: utf8) -> Option<utf8> {
        let observed: Option<utf8> = session_edge(self._input, from_package, local_name)
        self._edges.push(SessionEdgeRead { from_package: from_package, local_name: local_name, observed: observed })
        return observed
    }

    micro option(mut self, name: utf8) -> Option<utf8> {
        let observed: Option<utf8> = session_option(self._input, name)
        self._options.push(SessionOptionRead { name: name, observed: observed })
        return observed
    }

    micro observations(self) -> SessionObservations {
        return SessionObservations {
            sources: self._sources.to_array(),
            edges: self._edges.to_array(),
            options: self._options.to_array(),
            package_files: self._package_files.to_array(),
            package_edges: self._package_edges.to_array()
        }
    }

    # These lists are observations in their own right, including empty lists.
    # Reading file identities does not read their text or versions.
    micro package_files(mut self, package_id: utf8) -> [SessionFileId] {
        let observed: SessionPackageFiles = session_package_files(self._input, package_id)
        self._package_files.push(observed)
        return observed.files
    }

    micro package_dependencies(mut self, package_id: utf8) -> [SessionEdge] {
        let observed: SessionPackageEdges = session_package_edges(self._input, package_id)
        self._package_edges.push(observed)
        return observed.edges
    }
}

structure SessionObservations {
    sources: [SessionSourceRead]
    edges: [SessionEdgeRead]
    options: [SessionOptionRead]
    package_files: [SessionPackageFiles]
    package_edges: [SessionPackageEdges]
}

imply SessionObservations {
    micro matches(self, input: SessionInput) -> bool {
        let _items_sources: [SessionSourceRead] = self.sources
        let mut _index_sources: usize = 0
        while _index_sources < _items_sources.length() {
            let read: SessionSourceRead = _items_sources⁅_index_sources⁆
            let current: Option<SessionSource> = session_source(input, read.file)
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
            if !session_same_optional_text(read.observed, session_edge(input, read.from_package, read.local_name)) {
                return false
            }
            _index_edges = _index_edges + 1
        }
        let _items_options: [SessionOptionRead] = self.options
        let mut _index_options: usize = 0
        while _index_options < _items_options.length() {
            let read: SessionOptionRead = _items_options⁅_index_options⁆
            if !session_same_optional_text(read.observed, session_option(input, read.name)) {
                return false
            }
            _index_options = _index_options + 1
        }
        let mut file_index: usize = 0
        while file_index < self.package_files.length() {
            let read: SessionPackageFiles = self.package_files⁅file_index⁆
            if !session_same_package_files(read, session_package_files(input, read.package_id)) {
                return false
            }
            file_index = file_index + 1
        }
        let mut edge_index: usize = 0
        while edge_index < self.package_edges.length() {
            let read: SessionPackageEdges = self.package_edges⁅edge_index⁆
            if !session_same_package_edges(read, session_package_edges(input, read.package_id)) {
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
