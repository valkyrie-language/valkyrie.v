namespace nyar;

using nyar;
using std.types.{Option};

# Host intent, not resolved symbols. Each language binds these requests in
# the root package using its own visibility, overload and attribute rules.
unite SessionDemand {
    UnspecifiedDemand
    FullCheck
    NoEntries
    LibraryExports
    ProgramEntry
    [constructor]
    NamedEntry { name: utf8 }
    AllTests
    [constructor]
    NamedTest { name: utf8 }
}

micro session_same_observed_demand(left: Option<SessionDemand>, right: Option<SessionDemand>) -> bool {
    if left.is_some() != right.is_some() { return false }
    return left.is_none() || session_same_demand(left.unwrap(), right.unwrap())
}

micro session_same_demand(left: SessionDemand, right: SessionDemand) -> bool {
    match left {
        case UnspecifiedDemand:
            match right { case UnspecifiedDemand: return true else: return false }
        case FullCheck:
            match right { case FullCheck: return true else: return false }
        case NoEntries:
            match right { case NoEntries: return true else: return false }
        case LibraryExports:
            match right { case LibraryExports: return true else: return false }
        case ProgramEntry:
            match right { case ProgramEntry: return true else: return false }
        case AllTests:
            match right { case AllTests: return true else: return false }
        case NamedEntry { name }:
            let requested: utf8 = name
            match right { case NamedEntry { name }: return name == requested else: return false }
        case NamedTest { name }:
            let selected: utf8 = name
            match right { case NamedTest { name }: return name == selected else: return false }
    }
}
