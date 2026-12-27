namespace nyar;

using nyar;

using std.collection.{ArrayList};
using std.types.{Option, Some, None};

# 会话跨调用保留期的资源所有权协议。Node 宿主在多次调用之间复用同一个 NyarSession
# 时，只有被显式 retain 的结果句柄算作 GC 根；会话本身不持有编译器大对象、
# 语言私有 IR 或可下转的万能状态。release_all 释放全部根，供宿主结束会话调用。

structure SessionRoot {
    owner: utf8
    handle: utf8
    stage: QueryStage
}

class SessionLifetime {
    _roots: ArrayList<SessionRoot>
    _released: bool
}

imply SessionLifetime {
    micro new() -> Self {
        return SessionLifetime { _roots: ArrayList::new(0), _released: false }
    }

    micro retain(mut self, root: SessionRoot) -> bool {
        if self._released {
            return false
        }
        if root.owner == "" || root.handle == "" {
            return false
        }
        let existing: [SessionRoot] = self._roots.to_array()
        let mut index: usize = 0
        while index < existing.length() {
            if existing⁅index⁆.owner == root.owner && existing⁅index⁆.handle == root.handle {
                return false
            }
            index = index + 1
        }
        self._roots.push(root)
        return true
    }

    micro release(mut self, owner: utf8, handle: utf8) -> bool {
        if self._released {
            return false
        }
        let mut kept: ArrayList<SessionRoot> = ArrayList::new(0)
        let mut found: bool = false
        let all: [SessionRoot] = self._roots.to_array()
        let mut index: usize = 0
        while index < all.length() {
            let root: SessionRoot = all⁅index⁆
            if root.owner == owner && root.handle == handle {
                found = true
            }
            else {
                kept.push(root)
            }
            index = index + 1
        }
        self._roots = kept
        return found
    }

    micro release_all(mut self) -> usize {
        let count: usize = self._roots.length()
        self._roots.clear()
        self._released = true
        return count
    }

    micro released(self) -> bool {
        return self._released
    }

    micro roots(self) -> [SessionRoot] {
        return self._roots.to_array()
    }
}
