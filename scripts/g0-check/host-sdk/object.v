namespace std.adaptor.windows.object;

[host_provider(std::operator::reference_equal)]
[runtime("object/v0", "same_object")]
micro same_live_object<T>(left: T, right: T): bool
