# std.adaptor.jvm: java.lang.System
# [jvm] 绑定 JVM 类静态方法/字段，编译为 invokestatic/getstatic
# System IO 操作有副作用，不标注 pure
# Java String 内部为 UTF-16，所有字符串参数标注为 utf16

namespace std.adaptor.jvm;

[opaque]
structure JavaPrintStream { }

[opaque]
structure JavaInputStream { }

#region 标准流

[jvm("java.lang.System", "out")]
micro jvm_system_out(): JavaPrintStream

[jvm("java.lang.System", "err")]
micro jvm_system_err(): JavaPrintStream

[jvm("java.lang.System", "in")]
micro jvm_system_in(): JavaInputStream

#endregion

#region 系统属性

[jvm("java.lang.System", "getProperty")]
micro jvm_get_property(key: utf16): utf16

[jvm("java.lang.System", "setProperty")]
micro jvm_set_property(key: utf16, value: utf16): utf16

[jvm("java.lang.System", "getenv")]
micro jvm_get_env(name: utf16): utf16

#endregion

#region 时间

[jvm("java.lang.System", "currentTimeMillis")]
micro jvm_current_time_millis(): i64

[jvm("java.lang.System", "nanoTime")]
micro jvm_nano_time(): i64

#endregion

#region 退出

[jvm("java.lang.System", "exit")]
micro jvm_exit(code: i32): void

#endregion

#region GC

[jvm("java.lang.System", "gc")]
micro jvm_gc(): unit

#endregion

#region 数组拷贝

[jvm("java.lang.System", "arraycopy")]
micro jvm_arraycopy<T>(src: [T], src_pos: i32, dst: [T], dst_pos: i32, length: i32): unit

#endregion

#region 标识哈希

[jvm("java.lang.System", "identityHashCode"), pure]
micro jvm_identity_hash<T>(obj: T): i32

#endregion
