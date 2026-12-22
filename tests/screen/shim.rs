//! core/src/terms.rs alone, for run.sh.
#[path = "../../core/src/terms.rs"]
mod terms;

/// # Safety
/// `word` is a valid C string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn kite_ordinary(word: *const std::ffi::c_char) -> bool {
    terms::ordinary(&unsafe { std::ffi::CStr::from_ptr(word) }.to_string_lossy())
}
