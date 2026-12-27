namespace std.adaptor.jvm;

[opaque]
structure JavaThread { }

[jvm("java.lang.Thread", "sleep")]
micro jvm_thread_sleep(milliseconds: i64): unit

[jvm("java.lang.Thread", "currentThread")]
micro jvm_thread_current(): JavaThread

[jvm("java.lang.Thread", "getName")]
micro jvm_thread_get_name(thread: JavaThread): utf8

[jvm("java.lang.Thread", "setPriority")]
micro jvm_thread_set_priority(thread: JavaThread, priority: i32): unit

[jvm("java.lang.Thread", "isAlive")]
micro jvm_thread_is_alive(thread: JavaThread): bool

