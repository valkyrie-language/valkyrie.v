namespace std.collection;

using std.collection;

class OrderedSet<T> {
    map: OrderedMap<T, bool>
}

imply OrderedSet<T>: Set<T> {
    micro insert(mut self, value: T): bool
        where T: Equal & Hash
    {
        if self.map.contains_key(value) {
            return false
        }

        self.map.insert(value, true)
        return true
    }

    micro remove(mut self, value: T): bool
        where T: Equal & Hash
    {
        return self.map.remove(value).is_some()
    }

    micro contains(self, value: T): bool
        where T: Equal & Hash
    {
        return self.map.contains_key(value)
    }

    micro length(self): usize {
        return self.map.length()
    }

    micro is_empty(self): bool {
        return self.length() == 0
    }

    micro clear(mut self) -> unit {
        self.map.clear()
    }

    micro iter(self, f: micro(T) -> unit) -> unit {
        let items: ArrayList<T> = self.to_list()
        loop item in items {
            f(item)
        }
    }

    micro to_list(self): ArrayList<T> {
        return self.map.keys()
    }

    micro from_list(list: ArrayList<T>): Self
        where T: Equal & Hash
    {
        let mut result: Self = Self::new()
        list.iter(micro(value: T) -> unit { result.insert(value) })
        return result
    }
}

imply OrderedSet<T> {
    micro new(): Self {
        return Self { map: OrderedMap::new(16) }
    }
}
