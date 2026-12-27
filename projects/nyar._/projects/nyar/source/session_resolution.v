namespace nyar;

using nyar;
using std.collection.{ArrayList, HashMap};
using std.types.{Option, Some, None};

# The host supplies candidate identities and translates its manifest policy.
# No filesystem convention or implicit version ordering participates in selection.
structure PackageCandidate {
    name: utf8
    version: utf8
    abi: utf8
    origin: utf8
}

structure PackageRequirement {
    name: utf8
    version: Option<utf8>
    abi: Option<utf8>
}

unite PackageResolution {
    [constructor]
    PackageSelected { candidate: PackageCandidate }
    PackageAbsent
    PackageUnsatisfied
    [constructor]
    PackageAmbiguous { first: utf8, second: utf8 }
}

class PackageCandidates {
    _items: ArrayList<PackageCandidate>
    _by_name: HashMap<utf8, ArrayList<PackageCandidate>>
}

imply PackageCandidates {
    micro new() -> Self {
        return PackageCandidates { _items: ArrayList::new(0), _by_name: HashMap::new(0) }
    }

    micro add(mut self, candidate: PackageCandidate) -> unit {
        let existing: Option<ArrayList<PackageCandidate>> = self._by_name.get(candidate.name)
        if existing.is_some() {
            let mut bucket: ArrayList<PackageCandidate> = existing.unwrap()
            let mut index: usize = 0
            while index < bucket.length() {
                if bucket⁅index⁆.origin == candidate.origin { return }
                index = index + 1
            }
            bucket.push(candidate)
        }
        else {
            let mut bucket: ArrayList<PackageCandidate> = ArrayList::new(1)
            bucket.push(candidate)
            self._by_name.insert(candidate.name, bucket)
        }
        self._items.push(candidate)
    }

    micro extend(mut self, other: PackageCandidates) -> unit {
        let mut index: usize = 0
        while index < other._items.length() {
            self.add(other._items⁅index⁆)
            index = index + 1
        }
    }

    micro resolve(self, requirement: PackageRequirement) -> PackageResolution {
        let existing: Option<ArrayList<PackageCandidate>> = self._by_name.get(requirement.name)
        if existing.is_none() { return PackageAbsent }
        let bucket: ArrayList<PackageCandidate> = existing.unwrap()
        let mut selected: Option<PackageCandidate> = None
        let mut index: usize = 0
        while index < bucket.length() {
            let item: PackageCandidate = bucket⁅index⁆
            if (requirement.version.is_none() || item.version == requirement.version.unwrap())
                && (requirement.abi.is_none() || item.abi == requirement.abi.unwrap()) {
                if selected.is_some() {
                    return PackageAmbiguous { first: selected.unwrap().origin, second: item.origin }
                }
                selected = Some(item)
            }
            index = index + 1
        }
        if selected.is_none() { return PackageUnsatisfied }
        return PackageSelected { candidate: selected.unwrap() }
    }
}
