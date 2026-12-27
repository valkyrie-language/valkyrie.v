namespace std.collection;

using std.collection;

# std.collection: Queue - FIFO 队列

class Queue<T> {
    data: Deque<T>
}

imply Queue<T> {
    micro new(): Self {
        return Self { data: Deque::new() }
    }

    micro enqueue(mut self, value: T): unit {
        self.data.push_back(value)
    }

    micro dequeue(mut self): Option<T> {
        if self.is_empty() {
            return None
        }

        return self.data.pop_front()
    }

    micro peek(self): Option<T> {
        if self.is_empty() {
            return None
        }

        return self.data.peek_front()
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
            let value: T = self.dequeue().unwrap()
            f(value)
            self.enqueue(value)
        }
    }
}
