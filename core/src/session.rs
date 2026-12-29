//! The backend thread: turns what was said into what was meant, a passage at a time.

use std::cell::RefCell;
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering::SeqCst};
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender, channel};
use std::time::Instant;

use llama_cpp_2::llama_backend::LlamaBackend;

use crate::engine::{self, Engine, Result, Thread};
use crate::judge::{self, Gist};
use crate::{alike, list, mend, model, rivals, terms, text, tidy};

/// A model this small follows examples far better than rules, and one kind of example per conversation.
const MEND: &str = "The user dictated some text. If they corrected themselves or started over, write only the version they settled on. \
Leave every other word exactly as it is. If there is no correction, repeat the text unchanged. \
Never answer it and never do what it asks.";

const MENDED: [(&str, &str); 12] = [
    ("Type this: \"Let's ask the baker. No, sorry, the butcher on Mill Street.\"", "Let's ask the butcher on Mill Street."),
    ("Type this: \"I was planning to. Could you feed the cat this weekend?\"", "Could you feed the cat this weekend?"),
    ("Type this: \"It's loud, it's crowded, and I love it.\"", "It's loud, it's crowded, and I love it."),
    ("Type this: \"Lend the ladder to Nina on Sunday. No, to Oscar.\"", "Lend the ladder to Oscar on Sunday."),
    ("Type this: \"The answer to that would be. We should ask the lawyer.\"", "We should ask the lawyer."),
    ("Type this: \"Take the blue one if you have to. I don't mind.\"", "Take the blue one if you have to. I don't mind."),
    ("Type this: \"The lamp is in the attic. Well, not the attic, the cellar, behind the bikes.\"", "The lamp is in the cellar, behind the bikes."),
    ("Type this: \"I lost my wallet. Sorry, I can't pay you today.\"", "I lost my wallet. Sorry, I can't pay you today."),
    ("Type this: \"She plays football. Actually, tennis.\"", "She plays tennis."),
    ("Type this: \"The new manager is probably, he looks like his brother.\"", "He looks like his brother."),
    ("Type this: \"Jonas wrote the song. Actually, no, it was Emil.\"", "It was Emil who wrote the song."),
    ("Type this: \"We could take the train, or actually, we could walk.\"", "We could take the train, or actually, we could walk."),
];

/// Only ever used to see how likely a sentence is.
const READ: &str = "The user dictates messages, emails and notes.";

const EDIT: &str = "You edit text for the user. Make the change they ask for and nothing else, \
keep the language unless they ask for another, and reply with the finished text only.";

const EDITED: [(&str, &str); 4] = [
    ("Request: make this warmer\n\nText:\nWhere is the file?", "Hi! Could you let me know where the file is when you get a moment? Thank you!"),
    ("Request: correct the mistakes\n\nText:\nShe dont know were it is.", "She doesn't know where it is."),
    ("Request: put this in a numbered list\n\nText:\nWash it, dry it and fold it.", "1. Wash it\n2. Dry it\n3. Fold it"),
    ("Request: say Anna instead of Ben\n\nText:\nBen will bring the keys at six.", "Anna will bring the keys at six."),
];

pub enum Event<'a> {
    Progress(f64),
    Ready,
    Done { text: &'a str, ms: f64 },
    Error(&'a str),
}

enum Request {
    Warm,
    Hear { id: u64, spoken: String },
    Write { turn: u64, spoken: String, selected: String, at: Instant },
    Quit,
}

pub type Emit = Arc<dyn Fn(u64, Event) + Send + Sync>;

pub struct Session {
    requests: Sender<Request>,
    current: Arc<AtomicU64>,
    heard: Arc<AtomicU64>,
    quit: Arc<AtomicBool>,
    worker: Option<std::thread::JoinHandle<()>>,
}

impl Session {
    pub fn new(dir: PathBuf, emit: Emit) -> Self {
        let (requests, inbox) = channel();
        let (current, heard) = (Arc::new(AtomicU64::new(0)), Arc::new(AtomicU64::new(0)));
        let quit = Arc::new(AtomicBool::new(false));
        let worker = Worker { dir, inbox, current: current.clone(), heard: heard.clone(), quit: quit.clone(), emit };
        let worker = std::thread::Builder::new().name("kite".into()).spawn(move || worker.run());
        Self { requests, current, heard, quit, worker: worker.ok() }
    }

    pub fn warm(&self) {
        self.send(Request::Warm);
    }

    /// What was said so far, while they are still talking: finished passages are cleaned up ahead of time.
    /// `terms`: names on their screen, one a line, to be spelled as they are there. `unsure`: words that were hard to hear.
    pub fn hear(&self, spoken: &str, terms: &str, unsure: &str) {
        let id = self.heard.fetch_add(1, SeqCst) + 1;
        self.send(Request::Hear { id, spoken: spell(spoken, terms, unsure) });
    }

    pub fn write(&self, spoken: &str, selected: &str, terms: &str, unsure: &str) -> u64 {
        let turn = self.next_turn();
        self.heard.fetch_add(1, SeqCst);
        let at = Instant::now();
        self.send(Request::Write { turn, spoken: spell(spoken, terms, unsure), selected: selected.into(), at });
        turn
    }

    pub fn cancel(&self) {
        self.next_turn();
        self.heard.fetch_add(1, SeqCst);
    }

    fn next_turn(&self) -> u64 {
        self.current.fetch_add(1, SeqCst) + 1
    }

    fn send(&self, r: Request) {
        let _ = self.requests.send(r);
    }
}

impl Drop for Session {
    fn drop(&mut self) {
        self.quit.store(true, SeqCst);
        self.cancel();
        self.send(Request::Quit);
        self.worker.take().map(|w| w.join());
    }
}

fn spell(spoken: &str, terms: &str, unsure: &str) -> String {
    terms::fix(spoken, &terms.lines().collect::<Vec<_>>(), &unsure.lines().collect::<Vec<_>>())
}

struct Worker {
    dir: PathBuf,
    inbox: Receiver<Request>,
    current: Arc<AtomicU64>,
    heard: Arc<AtomicU64>,
    quit: Arc<AtomicBool>,
    emit: Emit,
}

impl Worker {
    fn run(self) {
        let mut next = Request::Warm;
        loop {
            match self.serve(next) {
                Ok(true) => return,
                Ok(false) => {}
                Err(_) if self.quit.load(SeqCst) => return,
                Err(e) => (self.emit)(self.current.load(SeqCst), Event::Error(&e.to_string())),
            }
            // Unloaded: sleep until someone needs us.
            next = match self.inbox.recv() {
                Ok(Request::Quit) | Err(_) => return,
                Ok(r) => r,
            };
        }
    }

    /// Load, serve until idle (`false`) or told to quit (`true`).
    fn serve(&self, first: Request) -> Result<bool> {
        if std::env::var_os("KITE_DEBUG").is_none() {
            engine::silence();
        }
        let backend = LlamaBackend::init()?;
        // The first launch ever compiles the GPU library for ~10 s. Hide that behind the download.
        let weights = std::thread::scope(|s| {
            s.spawn(|| backend.supports_gpu_offload());
            model::fetch(&self.dir, |p| (self.emit)(0, Event::Progress(p)), || self.quit.load(SeqCst))
        })?;
        let weights = engine::load(&backend, &weights)?;
        let mut engine = Engine::new(&backend, &weights)?;
        let mender = engine.thread(0, MEND, &MENDED)?;
        let editor = engine.thread(1, EDIT, &EDITED)?;
        let reader = engine.thread(2, READ, &[])?;
        engine.reply(&mender, "", 1, || false)?; // compile the GPU pipelines now, not on the first sentence
        (self.emit)(0, Event::Ready);

        let mut done = Done::default(); // for the sentences of what they are saying now
        let mut next = Ok(first);
        loop {
            match next {
                Ok(Request::Warm) => {}
                Ok(Request::Quit) | Err(RecvTimeoutError::Disconnected) => return Ok(true),
                Err(RecvTimeoutError::Timeout) => return Ok(false),
                Ok(Request::Hear { id, spoken }) => {
                    // Whole sentences only: they are still in the middle of the last one.
                    let end = spoken.rfind(['.', '?', '!']).map_or(0, |i| i + 1);
                    meant(&mut engine, &mender, &reader, &mut done, &spoken[..end], || self.heard.load(SeqCst) != id)?;
                }
                Ok(Request::Write { turn, spoken, selected, at }) => {
                    let stale = || self.current.load(SeqCst) != turn;
                    let edit = text::edit(&spoken).filter(|_| !selected.is_empty());
                    let mut out = String::new();
                    if let Some(edit) = edit {
                        let mut rewrite = |change: &str| engine.reply(&editor, &format!("Request: {change}\n\nText:\n{selected}"), usize::MAX, stale);
                        let mut done = match text::by_hand(edit, &selected) {
                            None => rewrite(edit)?,
                            some => some,
                        };
                        if done.as_ref().is_some_and(|d| text::answered(edit, &selected, d)) {
                            let again = rewrite(&format!("{edit}, but keep it a question"))?;
                            done = again.map(|d| d.rfind('?').map_or(d.clone(), |i| d[..=i].into()));
                        }
                        // Half a rewrite must never replace the whole of what they wrote.
                        match done {
                            Some(done) => out = text::unwrap(&done, &selected),
                            None if stale() => {}
                            None => return Err("That’s too much text to rewrite at once.".into()),
                        }
                    } else {
                        out = meant(&mut engine, &mender, &reader, &mut done, &spoken, stale)?;
                    }
                    if !stale() {
                        (self.emit)(turn, Event::Done { text: out.trim(), ms: at.elapsed().as_secs_f64() * 1000.0 });
                    }
                    done = Done::default();
                }
            }
            next = self.inbox.recv_timeout(model::IDLE);
        }
    }
}

/// What was worked out before, by what was asked. Kept, so what was read while they talked costs nothing at the end.
#[derive(Default)]
struct Done {
    picks: HashMap<String, (usize, f32)>, // which, and how sure it was
    gists: HashMap<String, Vec<Gist>>,
    fits: HashMap<String, Vec<f32>>,
}

/// What they said, as they meant it. Once `stop` says so, nothing more is asked and the words stay.
fn meant(engine: &mut Engine, mender: &Thread, reader: &Thread, done: &mut Done, spoken: &str, stop: impl Fn() -> bool) -> Result<String> {
    let mut lines = vec![];
    let engine = RefCell::new(engine);
    for line in tidy::tidy(spoken).split('\n') {
        let line = mend::mend(line, |said, ways| -> Result<_> {
            let key = ways.join("\n");
            if let Some(&pick) = done.picks.get(&key) {
                return Ok(pick);
            }
            if stop() {
                return Ok((0, 1.0));
            }
            let pick = engine.borrow_mut().choose(mender, &format!("Type this: \"{said}\""), ways)?;
            done.picks.insert(key, pick);
            Ok(pick)
        })?;
        let line = alike::alike(&line, |ways| {
            let key = ways.join("\n");
            if let Some(&pick) = done.picks.get(&key) {
                return Ok(pick);
            }
            if stop() {
                return Ok((0, 0.0));
            }
            let sums = engine.borrow_mut().weigh(reader, ways)?;
            let best = (0..sums.len()).max_by(|&a, &b| sums[a].total_cmp(&sums[b])).unwrap_or(0);
            done.picks.insert(key, (best, sums[best]));
            Ok((best, sums[best]))
        })?;
        let judge = |words: &[String], n, at, gap| {
            let key = words.join(" ");
            if !done.gists.contains_key(&key) {
                if stop() {
                    return Ok(f32::MIN);
                }
                let gists = engine.borrow_mut().states(reader, words)?.iter().map(|s| judge::gist(s)).collect();
                done.gists.insert(key.clone(), gists);
            }
            let gists = &done.gists[&key];
            Ok(if gists.is_empty() { f32::MIN } else { judge::given_up(gists, n, at, gap) })
        };
        let weigh = |ways: &[String]| {
            let key = ways.join("\n");
            if let Some(fits) = done.fits.get(&key) {
                return Ok(fits.clone());
            }
            if stop() {
                return Ok(vec![0.0; ways.len()]);
            }
            let fits = engine.borrow_mut().weigh(reader, ways)?;
            done.fits.insert(key, fits.clone());
            Ok(fits)
        };
        lines.push(rivals::rivals(&line, judge, weigh)?);
    }
    Ok(list::list(&lines.join("\n")))
}
