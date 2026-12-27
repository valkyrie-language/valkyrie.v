namespace std.collection;

using std.collection;

# std.collection: Deque - 双端队列

class Deque<T> {
    data: ArrayList<T>
}

imply Deque<T> {
    micro new(): Self {
        return Self { data: ArrayList::new(0) }
    }

    micro push_front(mut self, value: T): unit {
        self.data.insert(1, value)
    }

    micro push_back(mut self, value: T): unit {
        self.data.push(value)
    }

    micro pop_front(mut self): Option<T> {
        if self.is_empty() {
            return None
        }

        return self.data.remove(1)
    }

    micro pop_back(mut self): Option<T> {
        if self.is_empty() {
            return None
        }

        return self.data.pop()
    }

    micro peek_front(self): Option<T> {
        if self.is_empty() {
            return None
        }

        return self.data.first()
    }

    micro peek_back(self): Option<T> {
        if self.is_empty() {
            return None
        }

        return self.data.last()
    }

    micro length(self): usize {
        return self.data.length()
    }

    micro is_empty(self): bool {
        return self.length() == 0
    }

    micro clear(mut self): unit {
        self.data.clear()
    }

    micro iter(mut self, f: micro(T) -> unit): unit {
        let length: usize = self.length()
        loop _ in 0..length {
            let value: T = self.pop_front().unwrap()
            f(value)
            self.push_back(value)
        }
    }
}
