namespace std.adaptor.clr.collections;

using std.collection;
using std.adaptor.clr.collections.{LinkedListNodeHandle};

[inline(always)]
private micro deque_new<T>(): Deque<T> {
    return __deque_clr_new::<T>()
}

[inline(always)]
private micro deque_push_front<T>(deque: Deque<T>, value: T): unit {
    __deque_clr_add_first(deque, value)
}

[inline(always)]
private micro deque_push_back<T>(deque: Deque<T>, value: T): unit {
    __deque_clr_add_last(deque, value)
}

[inline(always)]
private micro deque_pop_front<T>(deque: Deque<T>): Option<T> {
    if __deque_clr_length(deque) == 0 {
        return None
    }

    let node: LinkedListNodeHandle<T> = __deque_clr_first_node::<T>(deque)
    let value: T = __deque_clr_node_value::<T>(node)
    __deque_clr_remove_first(deque)
    return Some(value)
}

[inline(always)]
private micro deque_pop_back<T>(deque: Deque<T>): Option<T> {
    if __deque_clr_length(deque) == 0 {
        return None
    }

    let node: LinkedListNodeHandle<T> = __deque_clr_last_node::<T>(deque)
    let value: T = __deque_clr_node_value::<T>(node)
    __deque_clr_remove_last(deque)
    return Some(value)
}

[inline(always)]
private micro deque_peek_front<T>(deque: Deque<T>): Option<T> {
    if __deque_clr_length(deque) == 0 {
        return None
    }

    return Some(__deque_clr_node_value::<T>(__deque_clr_first_node::<T>(deque)))
}

[inline(always)]
private micro deque_peek_back<T>(deque: Deque<T>): Option<T> {
    if __deque_clr_length(deque) == 0 {
        return None
    }

    return Some(__deque_clr_node_value::<T>(__deque_clr_last_node::<T>(deque)))
}

[inline(always)]
private micro deque_length<T>(deque: Deque<T>): usize {
    return __deque_clr_length(deque) as usize
}

[inline(always)]
private micro deque_clear<T>(deque: Deque<T>): unit {
    __deque_clr_clear(deque)
}

[clr("System.Collections", "System.Collections.Generic.LinkedList`1", ".ctor")]
private micro __deque_clr_new<T>(): Deque<T>

[clr("System.Collections", "System.Collections.Generic.LinkedList`1", "AddFirst")]
private micro __deque_clr_add_first<T>(deque: Deque<T>, value: T): LinkedListNodeHandle<T>

[clr("System.Collections", "System.Collections.Generic.LinkedList`1", "AddLast")]
private micro __deque_clr_add_last<T>(deque: Deque<T>, value: T): LinkedListNodeHandle<T>

[clr("System.Collections", "System.Collections.Generic.LinkedList`1", "RemoveFirst")]
private micro __deque_clr_remove_first<T>(deque: Deque<T>): unit

[clr("System.Collections", "System.Collections.Generic.LinkedList`1", "RemoveLast")]
private micro __deque_clr_remove_last<T>(deque: Deque<T>): unit

[clr("System.Collections", "System.Collections.Generic.LinkedList`1", "get_First"), pure]
private micro __deque_clr_first_node<T>(deque: Deque<T>): LinkedListNodeHandle<T>

[clr("System.Collections", "System.Collections.Generic.LinkedList`1", "get_Last"), pure]
private micro __deque_clr_last_node<T>(deque: Deque<T>): LinkedListNodeHandle<T>

[clr("System.Collections", "System.Collections.Generic.LinkedListNode`1", "get_Value"), pure]
private micro __deque_clr_node_value<T>(node: LinkedListNodeHandle<T>): T

[clr("System.Collections", "System.Collections.Generic.LinkedList`1", "get_Count"), pure]
private micro __deque_clr_length<T>(deque: Deque<T>): i32

[clr("System.Collections", "System.Collections.Generic.LinkedList`1", "Clear")]
private micro __deque_clr_clear<T>(deque: Deque<T>): unit
