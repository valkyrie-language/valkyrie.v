namespace runtime.identity;

# Local to one loaded runtime. Never serialize a scope or use it as a digest.
structure ScopeIdentity { serial: u64 }

[c("scope_identity_v0", "allocate_scope_v0")]
private micro allocate_scope() -> u64

micro fresh_scope() -> ScopeIdentity {
    return ScopeIdentity { serial: allocate_scope() }
}

micro same_scope(left: ScopeIdentity, right: ScopeIdentity) -> bool {
    return left.serial == right.serial
}
