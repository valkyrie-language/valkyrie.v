namespace std.collection;

using std.collection;

class SortedMap<K, V> {
    _impl: BTreeMap<K, V>
}

imply SortedMap<K, V>: Map<K, V> {
    micro `get`(self, key: K): Option<V>
        where K: Equal & std::operator::Comparable
    {
        return self._impl.get(key)
    }

    micro insert(mut self, key: K, value: V): Option<V>
        where K: Equal & std::operator::Comparable
    {
        return self._impl.insert(key, value)
    }

    micro remove(mut self, key: K): Option<V>
        where K: Equal & std::operator::Comparable
    {
        return self._impl.remove(key)
    }

    micro contains_key(self, key: K): bool
        where K: Equal & std::operator::Comparable
    {
        return self._impl.contains_key(key)
    }

    micro keys(self): ArrayList<K> {
        return self._impl.keys()
    }

    micro values(self): ArrayList<V> {
        return self._impl.values()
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

    micro iterator(self, f: micro(K, V) -> unit) -> unit
        where K: Equal & std::operator::Comparable
    {
        let keys: ArrayList<K> = self.keys()
        loop key in keys {
            f(key, self.get(key).unwrap())
        }
    }
}

imply SortedMap<K, V> {
    micro new(capacity: usize): Self {
        return Self {
            _impl: BTreeMap::new(capacity),
        }
    }
}
