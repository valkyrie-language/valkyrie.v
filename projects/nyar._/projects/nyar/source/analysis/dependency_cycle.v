namespace nyar.analysis.dependencies;

using std.collection.{ArrayList};

unite DependencyVisit { Unvisited, Visiting, Complete }

# Owners supply a closed graph of local slots. A witness repeats the first
# slot at its end; an empty path means every dependency can be discharged.
micro dependency_cycle(dependencies: [[usize]]) -> [usize] {
    let count: usize = dependencies.length()
    let mut states: ArrayList<DependencyVisit> = ArrayList::new(count)
    let mut stack: ArrayList<usize> = ArrayList::new(count)
    let mut next_edge: ArrayList<usize> = ArrayList::new(count)
    let mut i: usize = 0
    while i < count {
        states.push(Unvisited)
        next_edge.push(0)
        i = i + 1
    }
    i = 0
    while i < count {
        match states⁅i⁆ {
            case Unvisited:
                stack.push(i)
                states⁅i⁆ = Visiting
            else: ()
        }
        while stack.length() > 0 {
            let last: usize = stack.length() - 1
            let current: usize = stack⁅last⁆
            let edges: [usize] = dependencies⁅current⁆
            let index: usize = next_edge⁅current⁆
            if index == edges.length() {
                states⁅current⁆ = Complete
                stack.truncate(last)
            }
            else {
                let target: usize = edges⁅index⁆
                next_edge⁅current⁆ = index + 1
                match states⁅target⁆ {
                    case Visiting:
                        let mut cycle: ArrayList<usize> = ArrayList::new(0)
                        let mut first: usize = 0
                        while stack⁅first⁆ != target { first = first + 1 }
                        while first < stack.length() {
                            cycle.push(stack⁅first⁆)
                            first = first + 1
                        }
                        cycle.push(target)
                        return cycle.to_array()
                    case Unvisited:
                        states⁅target⁆ = Visiting
                        stack.push(target)
                    case Complete: ()
                }
            }
        }
        i = i + 1
    }
    return []
}
