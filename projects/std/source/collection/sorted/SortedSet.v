namespace std.collection;

using std.collection;

class SortedSet<T> {
    _impl: BTreeSet<T>
}

imply SortedSet<T>: Set<T> {
    micro insert(mut self, value: T): bool
        where T: Equal & std::operator::Comparable
    {
        return self._impl.insert(value)
    }

    micro remove(mut self, value: T): bool
        where T: Equal & std::operator::Comparable
    {
        return self._impl.remove(value)
    }

    micro contains(self, value: T): bool
        where T: Equal & std::operator::Comparable
    {
        return self._impl.contains(value)
    }

    micro length(self): usize {
        return self._impl.length()
    }

    micro is_empty(self): bool {
        return self.length() == 0
    }

    micro clear(mut self) -> unit {
        self._impl.clear()
    }

    micro iter(self, f: micro(T) -> unit) -> unit {
        let items: ArrayList<T> = self.to_list()
        loop item in items {
            f(item)
        }
    }

    micro to_list(self): ArrayList<T> {
        return self._impl.to_list()
    }

    micro from_list(list: ArrayList<T>): Self
        where T: Equal & std::operator::Comparable
    {
        let mut result: Self = Self::new()
        list.iter(micro(value: T) -> unit { result.insert(value) })
        return result
    }
}

imply SortedSet<T> {
    micro new(): Self {
        return Self { _impl: BTreeSet::new() }
    }
}
