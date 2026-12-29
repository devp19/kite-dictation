//! C interface; see app/kite.h, which documents every function.

mod alike;
mod engine;
mod fit;
mod judge;
mod learn;
mod list;
mod mend;
mod model;
mod names;
mod rivals;
pub mod scribe;
pub mod session;
pub mod terms;
pub mod text;
mod tidy;

use std::ffi::{CStr, CString, c_char, c_void};
use std::sync::Arc;

use scribe::Scribe;
use session::{Event, Session};

type Callback = extern "C" fn(*mut c_void, u64, i32, *const c_char, usize, f64);

type Heard = extern "C" fn(*mut c_void, u64, *const c_char, usize, bool);

struct Context(*mut c_void);
// SAFETY: the caller promises `ctx` may be used from the backend's threads.
unsafe impl Send for Context {}
unsafe impl Sync for Context {}

/// # Safety
/// `p` is null or a valid C string.
unsafe fn string(p: *const c_char) -> String {
    if p.is_null() { String::new() } else { unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned() }
}

/// # Safety
/// `dir` is a valid C string; `ctx` outlives the session.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn kite_new(dir: *const c_char, cb: Callback, ctx: *mut c_void) -> *mut Session {
    let (dir, ctx) = (unsafe { string(dir) }, Context(ctx));
    let emit = move |turn: u64, event: Event| {
        let ctx = &ctx;
        let (kind, text, value) = match event {
            Event::Progress(p) => (0, "", p),
            Event::Ready => (1, "", 0.0),
            Event::Done { text, ms } => (2, text, ms),
            Event::Error(e) => (3, e, 0.0),
        };
        cb(ctx.0, turn, kind, text.as_ptr().cast(), text.len(), value);
    };
    Box::into_raw(Box::new(Session::new(dir.into(), Arc::new(emit))))
}

/// # Safety
/// `s` came from `kite_new` and is not used again.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn kite_free(s: *mut Session) {
    drop(unsafe { Box::from_raw(s) });
}

#[unsafe(no_mangle)]
pub extern "C" fn kite_warm(s: &Session) {
    s.warm();
}

/// # Safety
/// All strings are valid C strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn kite_hear(s: &Session, spoken: *const c_char, terms: *const c_char, unsure: *const c_char) {
    unsafe { s.hear(&string(spoken), &string(terms), &string(unsure)) }
}

/// # Safety
/// All strings are valid C strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn kite_write(s: &Session, spoken: *const c_char, selected: *const c_char, terms: *const c_char, unsure: *const c_char) -> u64 {
    unsafe { s.write(&string(spoken), &string(selected), &string(terms), &string(unsure)) }
}

#[unsafe(no_mangle)]
pub extern "C" fn kite_cancel(s: &Session) {
    s.cancel();
}

/// # Safety
/// `dir` is a valid C string; `ctx` outlives the scribe.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn kite_scribe_new(dir: *const c_char, cb: Heard, ctx: *mut c_void) -> *mut Scribe {
    let (dir, ctx) = (unsafe { string(dir) }, Context(ctx));
    let emit = move |take: u64, text: Option<&str>, end: bool| {
        let ctx = &ctx;
        cb(ctx.0, take, text.map_or(std::ptr::null(), |t| t.as_ptr().cast()), text.map_or(0, str::len), end);
    };
    Box::into_raw(Box::new(Scribe::new(dir.into(), Box::new(emit))))
}

/// # Safety
/// `s` came from `kite_scribe_new` and is not used again.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn kite_scribe_free(s: *mut Scribe) {
    drop(unsafe { Box::from_raw(s) });
}

/// # Safety
/// `language` is a valid C string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn kite_scribe_start(s: &Scribe, take: u64, language: *const c_char) -> bool {
    s.start(take, &unsafe { string(language) })
}

/// # Safety
/// `names`, one a line, is a valid C string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn kite_scribe_names(s: &Scribe, take: u64, names: *const c_char) {
    s.names(take, unsafe { string(names) }.lines().map(String::from).collect());
}

/// # Safety
/// `sound` points to `count` samples.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn kite_scribe_sound(s: &Scribe, sound: *const f32, count: usize) {
    s.sound(unsafe { std::slice::from_raw_parts(sound, count) });
}

#[unsafe(no_mangle)]
pub extern "C" fn kite_scribe_finish(s: &Scribe) {
    s.finish();
}

/// # Safety
/// `word` is a valid C string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn kite_ordinary(word: *const c_char) -> bool {
    terms::ordinary(&unsafe { string(word) })
}

/// # Safety
/// All strings are valid C strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn kite_fit(text: *const c_char, before: *const c_char, after: *const c_char) -> *mut c_char {
    give(fit::fit(&unsafe { string(text) }, &unsafe { string(before) }, &unsafe { string(after) }))
}

/// # Safety
/// All strings are valid C strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn kite_learn(typed: *const c_char, now: *const c_char) -> *mut c_char {
    give(learn::learn(&unsafe { string(typed) }, &unsafe { string(now) }).join("\n"))
}

fn give(text: String) -> *mut c_char {
    CString::new(text).unwrap_or_default().into_raw()
}

/// # Safety
/// `text` came from here and is not used again.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn kite_text_free(text: *mut c_char) {
    drop(unsafe { CString::from_raw(text) });
}
