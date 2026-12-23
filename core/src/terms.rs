//! Spells names the way they are on screen. The recogniser writes "grock bought"; if "Grok Bot" is on
//! screen and sounds the same, that is what was said.
//!
//! Every stretch of one to four spoken words is turned into sounds and compared with the sounds of every term.
//! How far apart they may be depends on how likely the recogniser was to be wrong: a word that does not exist
//! may be off by a lot, two ordinary words hardly at all, one ordinary word never.

use std::collections::HashMap;
use std::sync::OnceLock;

/// How far apart two sounds may be for `near`.
const NEAR: f32 = 0.5;

/// Everyday words, then less common ones, then rare ones, then names of people and places, with a blank line between.
/// Made from SCOWL (see NOTICE) without the forms that `Lexicon::has` can work out.
const WORDS: &str = include_str!("words.txt");

/// Spelled one way, said another. The right side is what an English ear would write down.
const SAID: &[(&str, &str)] = &[
    ("one", "wun"),
    ("two", "too"),
    ("eye", "ie"),
    ("you", "yoo"),
    ("who", "hoo"),
    ("are", "ar"),
    ("they", "thay"),
    ("use", "yooz"),
    ("used", "yoozd"),
    ("user", "yoozer"),
    ("too", "too"),
    ("to", "too"),
    ("do", "doo"),
    ("of", "uv"),
    ("was", "wuz"),
    ("way", "way"),
    ("our", "ar"),
    ("her", "hur"),
    ("engine", "enjin"),
    ("nginx", "enjin ex"),
    ("kubectl", "cube control"),
    ("postgresql", "postgres queue el"),
    ("sql", "seekwel"),
    ("ikea", "ie keea"),
    ("huawei", "wah way"),
    ("xiaomi", "shau mee"),
    ("claude", "clawd"),
    ("geoff", "jeff"),
    ("sean", "shawn"),
    ("niamh", "neev"),
    ("tadhg", "tieg"),
    ("eoin", "owen"),
    ("eoghan", "owen"),
    ("ciaran", "keeran"),
    ("roisin", "rosheen"),
    ("róisín", "rosheen"),
    ("grainne", "grawnya"),
    ("gráinne", "grawnya"),
    ("siobhan", "shivawn"),
    ("siobhán", "shivawn"),
    ("saoirse", "seersha"),
    ("aoife", "eefa"),
    ("caoimhe", "keeva"),
    ("rhys", "reess"),
    ("nguyen", "win"),
    ("nguyễn", "win"),
    ("joão", "zhwow"),
    ("jorge", "horhay"),
    ("thijs", "tice"),
    ("guillaume", "geeome"),
    ("łódź", "woodge"),
    ("worcestershire", "wooster sheer"),
    ("leicester", "lester"),
    ("gloucester", "gloster"),
    ("edinburgh", "edinburu"),
    ("oaxaca", "wahahka"),
];

const LETTERS: [&str; 26] =
    ["A", "bE", "sE", "dE", "E", "ef", "JE", "AC", "I", "JA", "kA", "el", "em", "en", "O", "pE", "kyU", "ar", "es", "tE", "yU", "vE", "dubulyU", "eks", "wI", "zE"];

/// English spelling to sound. `^` and `$` are the start and end of the word; the first rule that fits wins.
/// Capitals are the long vowels and the sounds that take two letters: S sh, C ch, T th, N ng, J, Z.
const ENGLISH: &[(&str, &str)] = &[
    ("aught", "ot"),
    ("augh", "o"),
    ("au", "o"),
    ("aw", "o"),
    ("ai", "A"),
    ("ay", "A"),
    ("ae", "A"),
    ("ah", "a"),
    ("air", "er"),
    ("are$", "er"),
    ("a$", "u"),
    ("a", "a"),
    ("bb", "b"),
    ("bt$", "t"),
    ("b", "b"),
    ("ch", "C"),
    ("ck", "k"),
    ("cc", "k"),
    ("ce$", "s"),
    ("ce", "se"),
    ("ci", "si"),
    ("cy", "sI"),
    ("cq", "k"),
    ("c", "k"),
    ("dge", "J"),
    ("dd", "d"),
    ("d", "d"),
    ("ee", "E"),
    ("eau", "O"),
    ("ea", "E"),
    ("eigh", "A"),
    ("ei", "A"),
    ("ey$", "E"),
    ("eya", "Au"),
    ("ey", "A"),
    ("ew", "U"),
    ("eu", "U"),
    ("er", "ur"),
    ("ed$", "d"),
    ("e$", ""),
    ("e", "e"),
    ("ff", "f"),
    ("f", "f"),
    ("^gn", "n"),
    ("^gh", "g"),
    ("gh", ""),
    ("ge$", "J"),
    ("ge", "Je"),
    ("gy", "JE"),
    ("gg", "g"),
    ("gue$", "g"),
    ("gui", "gi"),
    ("g", "g"),
    ("h$", ""),
    ("h", "h"),
    ("igh", "I"),
    ("ie$", "E"),
    ("ie", "E"),
    ("ir", "ur"),
    ("ia", "Eu"),
    ("io", "EO"),
    ("i$", "E"),
    ("i", "i"),
    ("j", "J"),
    ("^kn", "n"),
    ("kk", "k"),
    ("kh", "k"),
    ("k", "k"),
    ("ll", "l"),
    ("l", "l"),
    ("mb$", "m"),
    ("mm", "m"),
    ("m", "m"),
    ("ng", "N"),
    ("nn", "n"),
    ("n", "n"),
    ("ought", "ot"),
    ("ough", "O"),
    ("oo", "U"),
    ("our", "or"),
    ("ou", "W"),
    ("ow$", "O"),
    ("ow", "W"),
    ("oa", "O"),
    ("oy", "Y"),
    ("oi", "Y"),
    ("oe", "O"),
    ("old", "Old"),
    ("oh", "O"),
    ("o$", "O"),
    ("o", "o"),
    ("ph", "f"),
    ("pp", "p"),
    ("p", "p"),
    ("qu", "kw"),
    ("q", "k"),
    ("rr", "r"),
    ("rh", "r"),
    ("r", "r"),
    ("sh", "S"),
    ("ss", "s"),
    ("sce", "se"),
    ("sci", "si"),
    ("s", "s"),
    ("tion", "Sun"),
    ("tch", "C"),
    ("th", "T"),
    ("tt", "t"),
    ("t", "t"),
    ("ue$", "U"),
    ("ui", "U"),
    ("u$", "U"),
    ("u", "u"),
    ("v", "v"),
    ("^wr", "r"),
    ("wh", "w"),
    ("w", "w"),
    ("^x", "z"),
    ("x", "ks"),
    ("^y", "y"),
    ("y$", "E"),
    ("y", "i"),
    ("zz", "z"),
    ("z", "z"),
];

/// How most other languages would have it, tried before the English rules. `J` for j is one of three guesses.
const ABROAD: &[(&str, &str)] = &[
    ("sch", "S"),
    ("cz", "C"),
    ("cie", "Ce"),
    ("cia", "Ca"),
    ("cio", "CO"),
    ("ch$", "k"),
    ("ów$", "Uf"),
    ("uo", "U"),
    ("sz", "S"),
    ("rz", "Z"),
    ("zh", "J"),
    ("bh", "v"),
    ("mh", "v"),
    ("dh", "g"),
    ("chi", "kE"),
    ("che", "kA"),
    ("th", "t"),
    ("zz", "ts"),
    ("gia", "Ja"),
    ("gio", "JO"),
    ("giu", "JU"),
    ("eo", "u"),
    ("sio", "Su"),
    ("sia", "Sa"),
    ("si$", "sE"),
    ("aoi", "E"),
    ("ao", "W"),
    ("ai", "I"),
    ("ei", "I"),
    ("eu", "Y"),
    ("ie", "E"),
    ("ou", "U"),
    ("oo", "O"),
    ("ue$", "wA"),
    ("gua", "gwa"),
    ("guy", "gI"),
    ("gui", "gE"),
    ("^ng", "n"),
    ("ngu", "ngu"),
    ("sj", "S"),
    ("kj", "S"),
    ("tj", "C"),
    ("nj", "ny"),
    ("lj", "ly"),
    ("ij", "I"),
    ("aa", "a"),
    ("ee", "A"),
    ("qu", "k"),
    ("q", "C"),
    ("x", "S"),
    ("e$", "A"),
    ("i", "E"),
    ("y", "E"),
    ("u", "U"),
    ("o", "O"),
    ("ö", "u"),
    ("ø", "u"),
    ("ü", "U"),
    ("ä", "e"),
    ("å", "O"),
    ("æ", "e"),
    ("ñ", "ny"),
    ("ç", "C"),
    ("ş", "S"),
    ("š", "S"),
    ("ś", "S"),
    ("č", "C"),
    ("ć", "C"),
    ("ž", "Z"),
    ("ź", "Z"),
    ("ż", "Z"),
    ("ł", "w"),
    ("ř", "rZ"),
    ("ğ", ""),
    ("ı", "i"),
    ("é", "A"),
    ("è", "e"),
    ("ê", "e"),
    ("ë", "e"),
    ("ě", "ye"),
    ("í", "E"),
    ("î", "E"),
    ("ó", "O"),
    ("ô", "O"),
    ("ú", "U"),
    ("á", "a"),
    ("à", "a"),
    ("ã", "a"),
    ("õ", "O"),
    ("ý", "E"),
    ("ð", "T"),
    ("þ", "T"),
    ("ß", "s"),
    ("ń", "n"),
    ("ā", "a"),
    ("ī", "E"),
    ("ū", "U"),
    ("ē", "A"),
    ("ō", "O"),
];

/// A stretch of spoken words may not start or end with one of these unless the recogniser doubted it.
const SMALL: &[&str] = &[
    "a", "an", "the", "i", "to", "of", "in", "on", "at", "is", "it", "and", "or", "he", "she", "we", "you", "they", "my", "our", "your", "his", "her", "was", "for", "by", "as",
    "be", "are", "if", "so", "but", "with", "from", "that", "this", "has", "had", "have", "do", "did", "not", "no", "me", "us", "them", "its", "up", "can", "will", "when", "then",
];

/// Replaces what was misheard by the term on screen that sounds the same.
/// `unsure` are the words the recogniser had little confidence in.
pub fn fix(spoken: &str, terms: &[&str], unsure: &[&str]) -> String {
    let words = split(spoken, unsure);
    let mut out = String::with_capacity(spoken.len() + 16);
    let mut from = 0;
    for m in best(matches(&words, &read_all(terms))) {
        let (first, last) = (&words[m.at], &words[m.at + m.count - 1]);
        out.push_str(&spoken[from..first.start]);
        out.push_str(terms[m.term]);
        out.push_str(m.ending);
        from = last.end;
    }
    out.push_str(&spoken[from..]);
    out
}

/// Something in the text that sounds a little like a term. Far too generous to be believed without another look.
pub struct Near {
    pub from: usize,
    pub to: usize,
    pub term: usize,
    pub ending: &'static str,
}

/// The likeliest places for each term, the closest first.
pub fn near(spoken: &str, terms: &[&str]) -> Vec<Near> {
    let (words, terms) = (split(spoken, &[]), read_all(terms));
    let mut found: Vec<(f32, Near)> = vec![];
    for t in terms.iter().filter(|t| !t.ordinary) {
        let mut best: Option<(f32, Near)> = None;
        for at in 0..words.len() {
            let (mut sounds, mut text) = (Vec::with_capacity(32), String::new());
            for count in 1..=4.min(words.len() - at) {
                let last = &words[at + count - 1];
                if count > 1 && !words[at + count - 2].open {
                    break;
                }
                sounds.extend(&last.sounds);
                text.push_str(&last.plain);
                let heard = Reading::new(sounds.clone());
                for off in t.readings.iter().filter_map(|r| apart(&heard, r, NEAR)) {
                    let score = off - 0.01 * sounds.len() as f32;
                    if best.as_ref().is_none_or(|b| score < b.0) {
                        best = Some((score, Near { from: words[at].start, to: last.end, term: t.index, ending: last.ending }));
                    }
                }
            }
        }
        found.extend(best);
    }
    found.sort_by(|a, b| a.0.total_cmp(&b.0));
    found.into_iter().map(|f| f.1).collect()
}

/// Is this an everyday English word, not a name? What is on screen and is not may be a term.
pub fn ordinary(word: &str) -> bool {
    !matches!(Lexicon::get().rank(word), Rank::Unknown | Rank::Name)
}

// MARK: Words

#[derive(Clone, Copy, PartialEq, PartialOrd)]
enum Rank {
    Unknown,
    Rare,
    Name,
    Known,
    Common,
}

struct Lexicon {
    common: Vec<&'static str>,
    known: Vec<&'static str>,
    rare: Vec<&'static str>,
    names: Vec<&'static str>,
}

impl Lexicon {
    fn get() -> &'static Self {
        static ONE: OnceLock<Lexicon> = OnceLock::new();
        ONE.get_or_init(|| {
            let mut parts = WORDS.split("\n\n").map(|p| p.lines().collect::<Vec<_>>());
            let mut next = || parts.next().unwrap_or_default();
            Lexicon { common: next(), known: next(), rare: next(), names: next() }
        })
    }

    fn has(list: &[&str], w: &str) -> bool {
        let is = |w: &str| w.len() > 2 && list.binary_search(&w).is_ok();
        let e = |s: &str| is(s) || is(&format!("{s}e"));
        list.binary_search(&w).is_ok()
            || w.strip_suffix('s').is_some_and(is)
            || w.strip_suffix("es").is_some_and(is)
            || w.strip_suffix("ed").is_some_and(e)
            || w.strip_suffix("ing").is_some_and(e)
            || w.strip_suffix("ly").is_some_and(is)
    }

    /// `w` as it was written, so that "Martin" is a name and "martin" a bird.
    fn rank(&self, w: &str) -> Rank {
        let capital = w.starts_with(char::is_uppercase);
        // "don't", "we'll"
        if w.contains(['\'', '’']) {
            return Rank::Common;
        }
        if w.contains('-') {
            return w.split('-').filter(|p| !p.is_empty()).map(|p| self.rank(p)).reduce(|a, b| if a < b { a } else { b }).unwrap_or(Rank::Common);
        }
        let w = &*w.to_lowercase();
        let number = w.starts_with(|c: char| c.is_ascii_digit());
        let name = |w: &str| self.names.binary_search(&w).is_ok();
        if w.len() == 1 || number || Self::has(&self.common, w) {
            Rank::Common
        } else if capital && (name(w) || w.strip_suffix('s').is_some_and(name)) {
            Rank::Name
        } else if Self::has(&self.known, w) {
            Rank::Known
        } else if Self::has(&self.rare, w) {
            Rank::Rare
        } else {
            Rank::Unknown
        }
    }
}

struct Word {
    start: usize,
    end: usize,    // in the text, without the punctuation around it
    plain: String, // letters and digits only, small
    sounds: Vec<u8>,
    abroad: Option<Vec<u8>>, // how it sounds if it is not English
    rank: Rank,
    small: bool,
    doubted: bool,
    named: bool,          // has a capital that no sentence start explains
    open: bool,           // nothing but a space between it and the next word
    ending: &'static str, // "'s"
}

fn plain(s: &str) -> String {
    s.chars().filter(|c| c.is_alphanumeric()).flat_map(char::to_lowercase).collect()
}

fn split(text: &str, unsure: &[&str]) -> Vec<Word> {
    let lexicon = Lexicon::get();
    let doubts: Vec<String> = unsure.iter().map(|w| plain(w)).collect();
    let mut words: Vec<Word> = Vec::new();
    let mut fresh = true;
    let mut at = 0;
    for piece in text.split_inclusive(char::is_whitespace) {
        let begin = at;
        at += piece.len();
        let Some(first) = piece.find(char::is_alphanumeric) else { continue };
        let last = piece.rfind(char::is_alphanumeric).map_or(0, |i| i + piece[i..].chars().next().map_or(0, char::len_utf8));
        let core = &piece[first..last];
        let (stem, ending) = [("'s", "'s"), ("’s", "’s")].iter().find_map(|(s, e)| core.strip_suffix(s).map(|c| (c, *e))).unwrap_or((core, ""));
        let whole = plain(core);
        let plain = plain(stem);
        let rank = lexicon.rank(stem);
        let mut readings = read(stem).into_iter();
        words.push(Word {
            start: begin + first,
            end: begin + last,
            sounds: readings.next().unwrap_or_default(),
            abroad: readings.next().filter(|_| rank == Rank::Unknown),
            rank,
            small: SMALL.contains(&plain.as_str()),
            doubted: doubts.contains(&whole),
            named: !fresh && plain != "i" && stem.starts_with(char::is_uppercase),
            open: piece[last..].chars().all(char::is_whitespace),
            plain,
            ending,
        });
        fresh = piece[last..].contains(['.', '!', '?', ':']);
    }
    words
}

// MARK: Sounds

struct Term {
    index: usize,
    plain: String,
    ordinary: bool,
    readings: Vec<Reading>,
}
struct Reading {
    sounds: Vec<u8>,
    weight: u32,
    groups: u32,
}

impl Reading {
    fn new(sounds: Vec<u8>) -> Self {
        Reading { weight: weigh(&sounds), groups: groups(&sounds), sounds }
    }
}

fn read_all(terms: &[&str]) -> Vec<Term> {
    terms
        .iter()
        .enumerate()
        .filter_map(|(index, t)| {
            let plain = plain(t);
            if plain.chars().count() < 3 || t.split_whitespace().count() > 4 || t.len() > 60 {
                return None;
            }
            // Made of nothing but everyday words, each written as in a sentence or a heading: a label, not a name.
            let ordinary = t.split_whitespace().all(|w| {
                let rest = w.chars().skip(1).collect::<String>();
                rest == rest.to_lowercase() && w.chars().all(char::is_alphabetic) && Lexicon::get().rank(&w.to_lowercase()) >= Rank::Known
            });
            let readings = read(t).into_iter().filter(|s| s.len() > 1).map(Reading::new).collect();
            Some(Term { index, plain, ordinary, readings })
        })
        .collect()
}

/// The ways a word or term may be said, the English one first.
fn read(text: &str) -> Vec<Vec<u8>> {
    let mut out: Vec<Vec<u8>> = Vec::new();
    let mut add = |s: Vec<u8>| {
        if !s.is_empty() && !out.contains(&s) {
            out.push(s)
        }
    };
    let parts = parts(text);
    add(parts.iter().flat_map(|p| part(p, None)).collect());
    let lower = text.to_lowercase();
    if parts.len() > 1 && !text.contains(char::is_whitespace) {
        add(part(&lower.chars().filter(|c| c.is_alphanumeric()).collect::<String>(), None))
    }
    if !text.is_ascii() || parts.iter().all(|p| p.len() > 2 && p.chars().any(|c| "aeiouy".contains(c))) {
        for j in if lower.contains('j') { &b"yJh"[..] } else { &b"y"[..] } {
            add(parts.iter().flat_map(|p| part(p, Some(*j))).collect())
        }
    }
    out
}

/// "getUserById" -> get User By Id, "SQLite" -> SQ Lite, "GPT-4o" -> GPT 4 o
fn parts(text: &str) -> Vec<String> {
    let c: Vec<char> = text.chars().collect();
    let mut out = vec![String::new()];
    for i in 0..c.len() {
        if !c[i].is_alphanumeric() {
            out.push(String::new());
            continue;
        }
        let turn = i > 0
            && (c[i].is_uppercase() && (c[i - 1].is_lowercase() || c.get(i + 1).is_some_and(|n| n.is_lowercase()) && c[i - 1].is_uppercase())
                || c[i].is_numeric() != c[i - 1].is_numeric());
        if turn {
            out.push(String::new())
        }
        out.last_mut().unwrap().push(c[i]);
    }
    out.retain(|p| !p.is_empty());
    out
}

fn part(p: &str, abroad: Option<u8>) -> Vec<u8> {
    if let Ok(n) = p.parse::<u32>() {
        return number(n).split(' ').flat_map(|w| spell(w, None)).collect();
    }
    let low = p.to_lowercase();
    if let Ok(i) = said().binary_search_by(|(k, _)| (*k).cmp(low.as_str())) {
        return said()[i].1.split(' ').flat_map(|w| spell(w, None)).collect();
    }
    let vowels = low.chars().any(|c| !c.is_ascii() || "aeiouy".contains(c));
    let shouted = p.chars().count() > 1 && p.chars().all(char::is_uppercase) && p.len() <= 3;
    if !vowels || shouted || p.len() == 1 {
        return low.bytes().filter(u8::is_ascii_lowercase).flat_map(|b| LETTERS[(b - b'a') as usize].bytes()).collect();
    }
    spell(&low, abroad)
}

fn said() -> &'static [(&'static str, &'static str)] {
    static ONE: OnceLock<Vec<(&str, &str)>> = OnceLock::new();
    ONE.get_or_init(|| {
        let mut v = SAID.to_vec();
        v.sort();
        v
    })
}

fn number(n: u32) -> String {
    const ONES: [&str; 20] = [
        "zero",
        "wun",
        "too",
        "three",
        "for",
        "five",
        "six",
        "seven",
        "ayt",
        "nine",
        "ten",
        "eleven",
        "twelve",
        "thirteen",
        "forteen",
        "fifteen",
        "sixteen",
        "seventeen",
        "ayteen",
        "nineteen",
    ];
    const TENS: [&str; 10] = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "ayty", "ninety"];
    match n {
        0..20 => ONES[n as usize].into(),
        20..100 if n.is_multiple_of(10) => TENS[n as usize / 10].into(),
        20..100 => format!("{} {}", TENS[n as usize / 10], ONES[n as usize % 10]),
        _ => n.to_string().bytes().map(|b| ONES[(b - b'0') as usize]).collect::<Vec<_>>().join(" "),
    }
}

/// Without accents, for the English reading.
fn bare(c: char) -> &'static str {
    match c {
        'à' | 'á' | 'â' | 'ã' | 'ä' | 'å' | 'ā' | 'ą' | 'ă' => "a",
        'ç' | 'ć' | 'č' => "c",
        'è' | 'é' | 'ê' | 'ë' | 'ē' | 'ě' | 'ę' => "e",
        'ì' | 'í' | 'î' | 'ï' | 'ī' | 'ı' => "i",
        'ñ' | 'ń' | 'ň' => "n",
        'ò' | 'ó' | 'ô' | 'õ' | 'ö' | 'ø' | 'ō' | 'ő' => "o",
        'ù' | 'ú' | 'û' | 'ü' | 'ū' | 'ů' | 'ű' => "u",
        'ý' | 'ÿ' => "y",
        'ś' | 'š' | 'ş' | 'ș' => "s",
        'ź' | 'ż' | 'ž' => "z",
        'ł' => "l",
        'ř' => "r",
        'ğ' => "g",
        'ď' | 'đ' => "d",
        'ť' | 'ț' | 'ţ' => "t",
        'ð' | 'þ' => "th",
        'æ' => "ae",
        'œ' => "oe",
        'ß' => "ss",
        _ => "",
    }
}

struct Rule {
    letters: &'static str,
    start: bool,
    end: bool,
    sound: &'static str,
}
/// By first byte.
type Rules = HashMap<u8, Vec<Rule>>;

fn rules() -> &'static (Rules, Rules) {
    static ONE: OnceLock<(Rules, Rules)> = OnceLock::new();
    ONE.get_or_init(|| {
        let index = |list: &'static [(&str, &str)]| {
            let mut out = Rules::new();
            for (p, sound) in list {
                let letters = p.trim_start_matches('^').trim_end_matches('$');
                out.entry(letters.as_bytes()[0]).or_default().push(Rule { letters, start: p.starts_with('^'), end: p.ends_with('$'), sound });
            }
            out
        };
        (index(ENGLISH), index(ABROAD))
    })
}

fn spell(word: &str, abroad: Option<u8>) -> Vec<u8> {
    let word: String = if abroad.is_some() { word.into() } else { word.chars().map(|c| if c.is_ascii() { c.to_string() } else { bare(c).to_owned() }).collect() };
    let (english, abroad_rules) = rules();
    let mut out: Vec<u8> = Vec::with_capacity(word.len());
    let mut at = 0;
    while at < word.len() {
        let rest = &word[at..];
        let c = rest.chars().next().unwrap();
        let fit = |rules: &'static Rules| {
            rules
                .get(&rest.as_bytes()[0])?
                .iter()
                .find(|r| rest.starts_with(r.letters) && (!r.start || at == 0) && (!r.end || rest.len() == r.letters.len()))
                .map(|r| (r.letters.len(), r.sound))
        };
        let (mut len, mut sound) = (c.len_utf8(), "");
        let r = rest.as_bytes();
        // "code", "makes": the e is silent and the vowel before it long.
        let long = r.len() >= 3
            && b"aeiou".contains(&r[0])
            && !b"aeiouyrwx".contains(&r[1])
            && r[2] == b'e'
            && matches!(&r[3..], b"" | b"s" | b"d")
            && (at == 0 || !b"aeiou".contains(&word.as_bytes()[at - 1]) || word[..at].ends_with("qu"));
        match abroad {
            Some(j) if c == 'j' && !out.ends_with(b"n") => out.push(j),
            Some(_) => {
                if let Some(f) = fit(abroad_rules).or_else(|| fit(english)) {
                    (len, sound) = f
                }
            }
            None if long => {
                out.push(r[0].to_ascii_uppercase());
            }
            None => {
                if let Some(f) = fit(english) {
                    (len, sound) = f
                }
                let first = !out.iter().any(|b| vowel(*b));
                if matches!(rest, "r" | "l") && out.last().is_some_and(|b| !vowel(*b) && *b != c as u8) {
                    sound = if c == 'r' { "ur" } else { "ul" }
                } // "Tumblr"
                if rest == "e" && first {
                    sound = "E"
                } // "me", "he"
                if rest == "y" && first {
                    sound = "I"
                } // "my", "by"
            }
        }
        for b in sound.bytes() {
            if out.last() != Some(&b) {
                out.push(b)
            }
        }
        at += len;
    }
    out
}

fn vowel(b: u8) -> bool {
    b"aeiouAEIOUWY".contains(&b)
}

/// What it costs to leave a sound out, in tenths.
fn drop_cost(b: u8) -> u32 {
    match b {
        b'u' | b'i' => 3,
        b'r' => 2,
        b'h' | b'y' | b'w' => 4,
        _ if vowel(b) => 5,
        b't' | b'd' => 7,
        _ => 9,
    }
}

fn swap_cost(a: u8, b: u8) -> u32 {
    if a == b {
        return 0;
    }
    let pair = |list: &[&[u8; 2]]| list.iter().any(|p| **p == [a, b] || **p == [b, a]);
    match (vowel(a), vowel(b)) {
        (true, true) => {
            if pair(&[b"ao", b"au", b"ou", b"ei", b"iE", b"eA", b"oO", b"uU", b"ui", b"ue", b"UO", b"oW", b"aW", b"eE"]) {
                2
            } else if pair(&[b"aA", b"iI"]) {
                3
            } else {
                4
            }
        }
        (false, false) => {
            if pair(&[b"pb", b"td", b"kg", b"fv", b"sz", b"SZ", b"CJ", b"CS", b"JZ", b"mn", b"nN", b"Tf", b"vw"]) {
                3
            } else if pair(&[b"Tt", b"Td", b"sS", b"zZ", b"Ts", b"zS", b"bv", b"Ct", b"Jd", b"kh"]) {
                5
            } else if pair(&[b"rl", b"rw", b"Jy", b"lw", b"mN", b"sC", b"pf", b"pk", b"tk"]) {
                7
            } else {
                10
            }
        }
        _ => {
            if pair(&[b"yE", b"yi", b"wU", b"wO", b"ur", b"lu"]) {
                3
            } else {
                12
            }
        }
    }
}

fn weigh(s: &[u8]) -> u32 {
    s.iter().map(|b| drop_cost(*b)).sum()
}

/// The kinds of consonants in it, to skip hopeless comparisons.
fn groups(s: &[u8]) -> u32 {
    s.iter().fold(0, |g, b| {
        g | match b {
            b'p' | b'b' => 1,
            b't' | b'd' | b'T' => 2,
            b'k' | b'g' => 4,
            b'f' | b'v' => 8,
            b's' | b'z' | b'S' | b'Z' | b'C' | b'J' => 16,
            b'm' | b'n' | b'N' => 32,
            b'l' => 64,
            b'r' => 128,
            _ => 0,
        }
    })
}

/// How different two readings are: 0 the same, 1 nothing in common. `None` beyond `most`.
fn apart(a: &Reading, b: &Reading, most: f32) -> Option<f32> {
    const LONGEST: usize = 48;
    let total = (a.weight + b.weight) as f32 / 2.0;
    let limit = (most * total) as u32;
    // Every kind of consonant only one of them has costs something.
    if a.weight.abs_diff(b.weight) > limit + 2 || (a.groups ^ b.groups).count_ones() * 5 / 2 > limit {
        return None;
    }
    if a.sounds.len() >= LONGEST || b.sounds.len() >= LONGEST {
        return None;
    }
    let costs = swaps();
    let mut row = [0u32; LONGEST];
    for (j, s) in b.sounds.iter().enumerate() {
        row[j + 1] = row[j] + drop_cost(*s)
    }
    for (i, &x) in a.sounds.iter().enumerate() {
        // The recogniser likes to round a name off: "Kaito" for "Kite".
        let (mut corner, gone) = (row[0], if i > 1 && i + 1 == a.sounds.len() && vowel(x) { 3 } else { drop_cost(x) });
        row[0] += gone;
        let mut least = row[0];
        for (j, &y) in b.sounds.iter().enumerate() {
            let cost = (corner + costs[(x & 63) as usize][(y & 63) as usize] as u32).min(row[j + 1] + gone).min(row[j] + drop_cost(y));
            corner = row[j + 1];
            row[j + 1] = cost;
            least = least.min(cost);
        }
        if least > limit {
            return None;
        }
    }
    let off = row[b.sounds.len()] as f32 / total;
    (off <= most).then_some(off)
}

fn swaps() -> &'static [[u8; 64]; 64] {
    static ONE: OnceLock<[[u8; 64]; 64]> = OnceLock::new();
    ONE.get_or_init(|| {
        let mut t = [[0; 64]; 64];
        for a in b'A'..=b'z' {
            for b in b'A'..=b'z' {
                t[(a & 63) as usize][(b & 63) as usize] = swap_cost(a, b) as u8
            }
        }
        t
    })
}

// MARK: Matching

struct Match {
    at: usize,
    count: usize,
    term: usize,
    ending: &'static str,
    off: f32,
    size: usize,
}

fn matches(words: &[Word], terms: &[Term]) -> Vec<Match> {
    let mut found = Vec::new();
    let spelled: HashMap<&str, &Term> = terms.iter().rev().map(|t| (&*t.plain, t)).collect(); // of two alike the first counts
    for at in 0..words.len() {
        let mut sounds: Vec<u8> = Vec::with_capacity(32);
        let mut text = String::new();
        for count in 1..=4.min(words.len() - at) {
            let stretch = &words[at..at + count];
            let last = &stretch[count - 1];
            // A name does not go on after a full stop or a comma, unless the recogniser was guessing.
            if count > 1 && !words[at + count - 2].open && !(words[at + count - 2].doubted && last.doubted) {
                break;
            }
            sounds.extend(&last.sounds);
            text.push_str(&last.plain);
            // An everyday word that is also on screen as a name: "slack". Only the sentence can tell, so leave it.
            let same = spelled.get(&*text).copied();
            if same.is_some_and(|t| t.ordinary) {
                continue;
            }
            // "A long chain", "the next cloud": everyday words after an article are mostly just that. After "the" only if the
            // term is made of the very same words; one that merely sounds like them is too odd a chance.
            let after = |article: &str| at > 0 && words[at - 1].plain == article;
            let everyday = count > 1 && stretch.iter().all(|w| w.rank != Rank::Unknown && !w.doubted && !w.named);
            if everyday && (after("a") || after("an")) {
                continue;
            }
            let plural = last.ending.is_empty() && last.plain.len() > 3 && last.plain.ends_with('s') && !["us", "ss", "is"].iter().any(|e| last.plain.ends_with(e));

            // The right letters, wrong capitals or spaces. "Red is" is not Redis all the same.
            let one = || text.strip_suffix('s').filter(|_| plural).and_then(|t| spelled.get(t).copied()).filter(|t| !t.ordinary);
            if let Some(t) = same.or_else(one) {
                if count == 1 || !edge(stretch) && !(everyday && after("the")) {
                    found.push(Match { at, count, term: t.index, ending: if t.plain == text { last.ending } else { "s" }, off: 0.0, size: sounds.len() });
                }
                continue;
            }

            let limit = limit(stretch, sounds.len());
            if limit <= 0.0 {
                continue;
            }
            let mut heard = vec![(Reading::new(sounds.clone()), last.ending)];
            if plural {
                heard.push((Reading::new(sounds[..sounds.len() - 1].to_vec()), "s"))
            }
            if let (1, Some(a)) = (count, &last.abroad) {
                heard.push((Reading::new(a.clone()), last.ending))
            }
            let invented = stretch.iter().all(|w| w.rank == Rank::Unknown);
            // "11 labs" may be a name, "met 4 men" is a number.
            let digit = |s: &str| s.contains(|c: char| c.is_ascii_digit());
            let counted = stretch[1..].iter().any(|w| digit(&w.plain));
            for t in terms {
                if t.ordinary && !invented || counted && !digit(&t.plain) {
                    continue;
                }
                for (h, ending) in &heard {
                    for r in &t.readings {
                        let most = limit.min(if t.ordinary { 0.2 } else { 1.0 }).min(if r.sounds.len() < 4 { 0.14 } else { 1.0 });
                        if let Some(off) = apart(h, r, most) {
                            found.push(Match { at, count, term: t.index, ending, off, size: sounds.len() })
                        }
                    }
                }
            }
        }
    }
    found
}

/// Starts or ends with a small word that was heard clearly: "red is", "a pot".
fn edge(stretch: &[Word]) -> bool {
    [stretch.first(), stretch.last()].into_iter().flatten().any(|w| w.small && !w.doubted)
}

/// How far off this stretch may be and still count as misheard.
fn limit(stretch: &[Word], size: usize) -> f32 {
    let n = stretch.len();
    let ordinary = stretch.iter().filter(|w| w.rank != Rank::Unknown && !w.doubted).count();
    let first = &stretch[0];
    if edge(stretch) {
        return 0.0;
    }
    if n == 1 {
        return match first.rank {
            Rank::Unknown => (size as f32 * 0.038).min(0.33),
            Rank::Common if first.plain.starts_with(|c: char| c.is_ascii_digit()) => -1.0,
            _ if first.doubted => 0.15,
            Rank::Name => 0.06,
            Rank::Rare => 0.05,
            _ if first.named && size > 4 => 0.05,
            _ => -1.0,
        };
    }
    match ordinary {
        0 => 0.33,
        o if o < n => 0.22,
        _ => 0.1,
    }
}

/// Picks matches that do not overlap, long and close ones first.
fn best(mut all: Vec<Match>) -> Vec<Match> {
    let score = |m: &Match| m.off - 0.015 * m.size as f32;
    all.sort_by(|a, b| score(a).total_cmp(&score(b)));
    let mut out: Vec<Match> = Vec::new();
    for m in all {
        if out.iter().all(|o| m.at + m.count <= o.at || o.at + o.count <= m.at) {
            out.push(m)
        }
    }
    out.sort_by_key(|m| m.at);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    const SCREEN: &[&str] = &["Grok Bot", "Kite", "Wispr", "Supabase", "Claude Code", "getUserById", "11Labs", "Siobhan", "Slack", "Redis", "Nextcloud", "Tuan"];

    #[test]
    fn spells_it_as_on_screen() {
        for (said, meant) in [
            ("I asked grock bought about it.", "I asked Grok Bot about it."),
            ("Open Grock pot's page", "Open Grok Bot's page"),
            ("\"Grock bots\" are down", "\"Grok Bots\" are down"),
            ("Ask Kaito to do it", "Ask Kite to do it"),
            ("I moved from Whisper to this", "I moved from Wispr to this"),
            ("the super base project", "the Supabase project"),
            ("run clawed code, please", "run Claude Code, please"),
            ("the clawed code window", "the Claude Code window"),
            ("rename get user by ID now", "rename getUserById now"),
            ("Is Shivaun free?", "Is Siobhan free?"),
        ] {
            assert_eq!(fix(said, SCREEN, &[]), meant);
        }
    }

    #[test]
    fn leaves_ordinary_words_alone() {
        for said in [
            "I bought a pot",
            "The cat clawed me",
            "Whisper it to me later",
            "a super base for it",
            "the next cloud",
            "send it to an old friend",
            "whisper it",
            "Kate flew a kite",
            "cut him some slack",
            "The red is too dark",
            "super, base it on that",
            "",
        ] {
            assert_eq!(fix(said, SCREEN, &[]), said);
        }
    }

    #[test]
    fn is_bolder_where_the_recogniser_was_unsure() {
        assert_eq!(fix("I use whisper every day", SCREEN, &[]), "I use whisper every day");
        assert_eq!(fix("I use whisper every day", SCREEN, &["whisper"]), "I use Wispr every day");
    }

    #[test]
    fn knows_names_from_words() {
        assert!(ordinary("settings") && ordinary("Email") && ordinary("kite") && ordinary("don't"));
        assert!(!ordinary("Supabase") && !ordinary("kubectl") && !ordinary("Caitlin"));
    }
}
