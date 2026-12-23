//! Hears what was said, better than macOS does. macOS shows the words while they talk; what is typed comes from here.
//!
//! It listens along and uses every pause to write down what there is, so that little is left when the key goes up.

use std::ffi::{CStr, CString, c_char, c_int, c_void};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering::SeqCst};
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender, channel};

use crate::engine::Result;
use crate::{model, names};

const RATE: usize = 16_000;
/// Loudness is looked at in steps of 20 ms.
const STEP: usize = RATE / 50;
/// This long without a word is a pause: 0.3 s.
const PAUSE: usize = 15 * STEP;
/// At a pause after this much, what was said is settled and not looked at again.
const SETTLE: usize = 15 * RATE;
/// The engine takes half a minute at most.
const MOST: usize = 28 * RATE;

const LANGUAGES: [&str; 14] = ["en", "fr", "de", "it", "es", "pt", "el", "nl", "pl", "zh", "ja", "ko", "vi", "ar"];

// MARK: The engine, see speech.c

unsafe extern "C" {
    fn speech_open(path: *const c_char) -> *mut c_void;
    fn speech_text(s: *mut c_void, sound: *const f32, count: c_int, language: *const c_char) -> *const c_char;
    fn speech_again(s: *mut c_void, terms: *const *const c_char, count: c_int, first: f32, more: f32, most: c_int) -> *mut c_char;
    fn speech_score(s: *mut c_void, texts: *const *const c_char, count: c_int, out: *mut f32) -> bool;
    fn speech_close(s: *mut c_void);
    fn free(p: *mut c_void);
}

pub struct Engine(*mut c_void);

impl Engine {
    pub fn open(path: &Path) -> Result<Self> {
        let s = unsafe { speech_open(CString::new(path.to_string_lossy().as_bytes())?.as_ptr()) };
        if s.is_null() { Err("The speech model doesn’t open.".into()) } else { Ok(Self(s)) }
    }

    /// `terms`: names that may have been said.
    pub fn text(&mut self, sound: &[f32], language: &CStr, terms: &[String]) -> Option<String> {
        // Out of perfect silence it makes up a sentence.
        if sound.len() < RATE / 10 || steps(sound).iter().all(|&l| l < 1e-4) {
            return Some(String::new());
        }
        let text = unsafe { speech_text(self.0, sound.as_ptr(), sound.len() as c_int, language.as_ptr()) };
        if text.is_null() {
            return None;
        }
        let text = unsafe { CStr::from_ptr(text) }.to_string_lossy().trim().to_owned();
        Some(self.named(&text, terms).unwrap_or(text))
    }

    /// `text`, what was just heard, with the names in it that sound right. None if there are none.
    fn named(&mut self, text: &str, terms: &[String]) -> Option<String> {
        if text.is_empty() || terms.is_empty() {
            return None;
        }
        let terms: Vec<&str> = terms.iter().map(String::as_str).take(names::MOST).collect();
        let (_own, list) = strings(&terms);
        let most = text.len() / 2 + 20; // it may repeat itself
        let again = unsafe { speech_again(self.0, list.as_ptr(), list.len() as c_int, names::LEAN.0, names::LEAN.1, most as c_int) };
        if again.is_null() {
            return None;
        }
        let leaning = unsafe { CStr::from_ptr(again) }.to_string_lossy().into_owned();
        unsafe { free(again.cast()) };
        let mut changes = names::find(text, &leaning, &terms);
        for c in names::alike(text, &terms).into_iter().take(16) {
            if !changes.contains(&c) {
                changes.push(c);
            }
        }
        if changes.is_empty() {
            return None;
        }
        let texts: Vec<String> = std::iter::once(text.to_owned()).chain(changes.iter().map(|c| names::put(text, &[c]))).collect();
        let (_own, list) = strings(&texts);
        let mut fits = vec![0f32; texts.len()];
        if !unsafe { speech_score(self.0, list.as_ptr(), list.len() as c_int, fits.as_mut_ptr()) } {
            return None;
        }
        let fits: Vec<f32> = fits[1..].iter().map(|f| f - fits[0]).collect();
        Some(names::put(text, &names::choose(&changes, &fits)))
    }
}

/// The list points into the strings, which must live as long.
fn strings(from: &[impl AsRef<str>]) -> (Vec<CString>, Vec<*const c_char>) {
    let own: Vec<CString> = from.iter().map(|s| CString::new(s.as_ref().replace('\0', "")).unwrap_or_default()).collect();
    let list = own.iter().map(|s| s.as_ptr()).collect();
    (own, list)
}

impl Drop for Engine {
    fn drop(&mut self) {
        unsafe { speech_close(self.0) }
    }
}

// MARK: Listening along

/// One recording. `write` turns sound into text.
#[derive(Default)]
struct Take {
    sound: Vec<f32>, // what is not settled
    settled: String,
    ahead: Option<(usize, String)>, // the text of the first so many of `sound`
    failed: bool,
}

impl Take {
    /// Returns everything said so far when there is something new.
    fn add(&mut self, more: &[f32], mut write: impl FnMut(&[f32]) -> Option<String>) -> Option<String> {
        self.sound.extend_from_slice(more);
        let n = self.sound.len();
        if n >= MOST {
            let at = quietest(&self.sound);
            let text = write(&self.sound[..at]);
            self.settle(at, text);
            return Some(self.all(""));
        }
        let read = self.ahead.as_ref().map_or(0, |a| a.0);
        if n < read + PAUSE + STEP || !paused(&self.sound) || self.still(read) {
            return None;
        }
        let text = write(&self.sound);
        if n >= SETTLE {
            self.settle(n - PAUSE / 2, text);
            return Some(self.all(""));
        }
        self.failed |= text.is_none();
        self.ahead = text.map(|t| (n, t));
        self.ahead.as_ref().map(|a| self.all(&a.1))
    }

    /// All of it. None if anything of it could not be written down.
    fn finish(&mut self, mut write: impl FnMut(&[f32]) -> Option<String>) -> Option<String> {
        let read = self.ahead.as_ref().map_or(0, |a| a.0);
        let rest = if read > 0 && self.still(read) { self.ahead.take().map(|a| a.1) } else { write(&self.sound) };
        rest.filter(|_| !self.failed).map(|r| self.all(&r))
    }

    fn settle(&mut self, at: usize, text: Option<String>) {
        self.failed |= text.is_none();
        self.settled = self.all(&text.unwrap_or_default());
        self.sound.drain(..at);
        self.ahead = None;
    }

    fn all(&self, rest: &str) -> String {
        if self.settled.is_empty() || rest.is_empty() { [&self.settled, rest].concat() } else { [&self.settled, " ", rest].concat() }
    }

    /// Nothing was said after `from`.
    fn still(&self, from: usize) -> bool {
        let all = steps(&self.sound);
        all[(from / STEP).min(all.len())..].iter().all(|&l| l < quiet(&all))
    }
}

/// How loud each step is.
fn steps(sound: &[f32]) -> Vec<f32> {
    sound.chunks(STEP).map(|s| (s.iter().map(|x| x * x).sum::<f32>() / s.len() as f32).sqrt()).collect()
}

/// Below this nobody speaks: a tenth of the voice.
fn quiet(steps: &[f32]) -> f32 {
    let mut s = steps.to_vec();
    s.sort_by(f32::total_cmp);
    s.get(s.len() * 9 / 10).map_or(0.0, |l| l / 10.0)
}

fn paused(sound: &[f32]) -> bool {
    let all = steps(sound);
    all.len() > PAUSE / STEP && all[all.len() - PAUSE / STEP..].iter().all(|&l| l < quiet(&all))
}

/// The middle of the quietest fifth of a second in the last eight.
fn quietest(sound: &[f32]) -> usize {
    let from = sound.len().saturating_sub(8 * RATE) / STEP;
    let all = steps(sound);
    let sum = |i: usize| all[i..i + 10].iter().sum::<f32>();
    let at = (from..all.len() - 10).min_by(|&a, &b| sum(a).total_cmp(&sum(b))).unwrap_or(from);
    (at + 5) * STEP
}

// MARK: The thread

enum Message {
    Start(u64, CString),
    Names(u64, Vec<String>),
    Sound(Vec<f32>),
    Finish,
    Quit,
}

/// The take, everything said in it so far, or None if it could not be written down, and whether this was all.
pub type Emit = Box<dyn Fn(u64, Option<&str>, bool) + Send>;

pub struct Scribe {
    messages: Sender<Message>,
    ready: Arc<AtomicBool>,
    quit: Arc<AtomicBool>,
    worker: Option<std::thread::JoinHandle<()>>,
}

impl Scribe {
    /// Fetches the model in the background if it is not there yet. Until then `start` says no.
    pub fn new(dir: PathBuf, emit: Emit) -> Self {
        let (messages, inbox) = channel();
        let (ready, quit) = (Arc::new(AtomicBool::new(false)), Arc::new(AtomicBool::new(false)));
        let work = (ready.clone(), quit.clone());
        let worker = std::thread::Builder::new().name("kite-scribe".into()).spawn(move || work_on(&dir, &inbox, &emit, &work.0, &work.1));
        Self { messages, ready, quit, worker: worker.ok() }
    }

    /// The key went down. False when it cannot help this time.
    pub fn start(&self, take: u64, language: &str) -> bool {
        let ready = self.ready.load(SeqCst);
        let known = LANGUAGES.contains(&language);
        // Sent even when it is not ready: that makes it try the download again.
        known && self.messages.send(Message::Start(take, CString::new(language).unwrap_or_default())).is_ok() && ready
    }

    /// The names on their screen, those near the cursor first. They may come while the sound already does.
    pub fn names(&self, take: u64, names: Vec<String>) {
        let _ = self.messages.send(Message::Names(take, names));
    }

    /// 16 kHz mono.
    pub fn sound(&self, sound: &[f32]) {
        let _ = self.messages.send(Message::Sound(sound.into()));
    }

    pub fn finish(&self) {
        let _ = self.messages.send(Message::Finish);
    }
}

impl Drop for Scribe {
    fn drop(&mut self) {
        self.quit.store(true, SeqCst);
        let _ = self.messages.send(Message::Quit);
        self.worker.take().map(|w| w.join());
    }
}

fn work_on(dir: &Path, inbox: &Receiver<Message>, emit: &Emit, ready: &AtomicBool, quit: &AtomicBool) {
    // Opened once ahead of time: the first launch ever compiles the GPU library for some 10 s.
    let (path, mut engine) = loop {
        match model::speech(dir, || quit.load(SeqCst)).and_then(|p| Ok((Engine::open(&p)?, p))) {
            Ok((e, p)) => break (p, Some(e)),
            Err(_) if quit.load(SeqCst) => return,
            // Without a connection: again at the next dictation.
            Err(_) => {
                while !matches!(inbox.recv(), Ok(Message::Start(..))) {
                    if quit.load(SeqCst) {
                        return;
                    }
                }
            }
        }
    };
    ready.store(true, SeqCst);
    let (mut id, mut take, mut language, mut names) = (0, Take::default(), CString::from(c"en"), vec![]);
    loop {
        let mut next = match inbox.recv_timeout(model::idle()) {
            Ok(m) => Some(m),
            Err(RecvTimeoutError::Timeout) => {
                engine = None;
                inbox.recv().ok()
            }
            Err(RecvTimeoutError::Disconnected) => None,
        };
        // All that has come in meanwhile, at once.
        let mut sound = vec![];
        while let Some(Message::Sound(s)) = next {
            sound.extend(s);
            next = inbox.try_recv().ok();
            if next.is_none() {
                break;
            }
        }
        let mut write = |s: &[f32]| {
            if engine.is_none() {
                engine = Engine::open(&path).ok();
            }
            engine.as_mut()?.text(s, &language, &names)
        };
        if !sound.is_empty() {
            if let Some(Message::Finish) = next {
                take.sound.extend(sound); // no need to look for a pause now
            } else if let Some(text) = take.add(&sound, &mut write) {
                emit(id, Some(&text), false);
            }
        }
        match next {
            Some(Message::Start(i, l)) => {
                (id, take, language, names) = (i, Take::default(), l, vec![]);
                if engine.is_none() {
                    engine = Engine::open(&path).ok();
                }
            }
            Some(Message::Names(i, n)) if i == id => {
                names = n;
                take.ahead = None; // written without them
            }
            Some(Message::Names(..)) => {}
            Some(Message::Finish) => {
                let text = take.finish(write);
                emit(id, text.as_deref(), true);
                take = Take::default();
            }
            Some(Message::Sound(_)) => {}
            Some(Message::Quit) => return,
            None if quit.load(SeqCst) => return,
            None => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn voice(seconds: f32) -> Vec<f32> {
        (0..(seconds * RATE as f32) as usize).map(|i| (i as f32 * 0.1).sin() * 0.3).collect()
    }
    fn hush(seconds: f32) -> Vec<f32> {
        voice(seconds).iter().map(|x| x * 0.01).collect()
    }
    /// Writes how many seconds it was given.
    fn play(parts: &[Vec<f32>]) -> (Vec<String>, String, usize) {
        let (mut take, mut seen, mut runs) = (Take::default(), vec![], 0);
        for step in parts.concat().chunks(STEP) {
            seen.extend(take.add(step, |s| {
                runs += 1;
                Some(format!("{:.0}", s.len() as f32 / RATE as f32))
            }));
        }
        let before = runs;
        let all = take.finish(|s| {
            runs += 1;
            Some(format!("{:.0}", s.len() as f32 / RATE as f32))
        });
        (seen, all.unwrap(), runs - before)
    }

    #[test]
    fn a_pause_is_used_to_write_ahead() {
        let (seen, all, late) = play(&[voice(4.0), hush(0.6)]);
        assert_eq!((seen.len(), all.as_str(), late), (1, "4", 0), "nothing is left to do when they let go after a pause");
        let (_, all, late) = play(&[voice(4.0), hush(0.6), voice(3.0)]);
        assert_eq!((all.as_str(), late), ("8", 1), "what came after it counts");
    }

    #[test]
    fn long_talk_is_settled_at_pauses() {
        let (_, all, _) = play(&[voice(16.0), hush(0.5), voice(5.0)]);
        assert_eq!(all, "16 5");
        let (_, all, _) = play(&[voice(24.0), hush(0.2), voice(9.0)]);
        assert_eq!(all, "24 9", "and without a pause where it is quietest");
    }

    #[test]
    fn nothing_is_half_written() {
        let mut take = Take::default();
        take.add(&voice(29.0), |_| None);
        assert_eq!(take.finish(|_| Some("the end".into())), None);
    }
}
