#![no_std]

#[no_mangle]
pub extern "C" fn word_equal_v0(left: u64, right: u64) -> bool {
    left == right
}

#[no_mangle]
pub extern "C" fn word_unsigned_less_v0(left: u64, right: u64) -> bool {
    left < right
}

#[panic_handler]
fn panic(_: &core::panic::PanicInfo<'_>) -> ! {
    loop {
        core::hint::spin_loop();
    }
}
