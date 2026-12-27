use std::sync::atomic::{AtomicU64, Ordering};

static NEXT: AtomicU64 = AtomicU64::new(1);

// The counter orders allocations only. It does not publish the caller's data.
#[no_mangle]
pub extern "C" fn allocate_scope_v0() -> u64 {
    NEXT.try_update(Ordering::Relaxed, Ordering::Relaxed, |n| n.checked_add(1))
        .unwrap_or_else(|_| std::process::abort())
}
