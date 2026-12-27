namespace std.collection;

using std.collection;

# std.collection: PriorityQueue (min-heap)
class PriorityQueue<T> {
    _impl: BinaryHeap<T>
}

imply PriorityQueue<T> {
    micro new(): Self
        where T: std::operator::Comparable
    {
        return Self {
            _impl: BinaryHeap::new(),
        }
    }

    micro push(mut self, value: T): unit
        where T: std::operator::Comparable
    {
        self._impl.push(value)
    }

    micro pop(mut self): Option<T>
        where T: std::operator::Comparable
    {
        if self.is_empty() {
            return None
        }

        return self._impl.pop()
    }

    micro peek(self): Option<T> {
        if self.is_empty() {
            return None
        }

        return self._impl.peek()
    }

    micro length(self): usize {
        return self._impl.length()
    }

    micro is_empty(self): bool {
        return self.length() == 0
    }

    micro clear(mut self): unit {
        self._impl.clear()
    }
}
