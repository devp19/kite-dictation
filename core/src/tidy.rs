//! What plain code does reliably to dictated words before the model sees them: stumbles, spoken punctuation,
//! addresses, "scratch that", and one value corrected to another ("Tuesday, no wait, Thursday").
//! Every rule needs clear evidence. When in doubt the words stay, and the model decides.

pub const END: [char; 3] = ['.', '!', '?'];
pub const PAUSE: [char; 6] = ['.', '!', '?', ',', ';', ':'];

pub fn tidy(spoken: &str) -> String {
    let mut w: Vec<String> = spoken.split_whitespace().map(String::from).collect();
    broken_off(&mut w);
    hesitations(&mut w);
    repeats(&mut w);
    marks(&mut w);
    addresses(&mut w);
    scratched(&mut w);
    corrected(&mut w);
    ordinals(&mut w);
    times(&mut w);
    let mut out = String::new();
    for w in w {
        if !w.starts_with('\n') && !out.is_empty() && !out.ends_with('\n') {
            out.push(' ');
        }
        out += &w;
    }
    out.trim().into()
}

pub fn bare(w: &str) -> String {
    w.chars().filter(|c| c.is_alphanumeric() || *c == '\'').flat_map(char::to_lowercase).collect()
}

fn says(w: &[String], at: usize, phrase: &str) -> bool {
    phrase.split(' ').enumerate().all(|(i, p)| w.get(at + i).is_some_and(|w| bare(w) == p))
}

/// Which of these begins at `at`, as a number of words. The first that fits.
fn one_of(w: &[String], at: usize, phrases: &[&str]) -> Option<usize> {
    phrases.iter().find(|p| says(w, at, p)).map(|p| p.split(' ').count())
}

pub fn upper(w: &mut String) {
    if let Some(c) = w.chars().next().filter(|c| c.is_lowercase()) {
        w.replace_range(..c.len_utf8(), &c.to_uppercase().to_string());
    }
}

/// A sentence begins at `at`. "Mr." does not end one.
pub fn begins(w: &[String], at: usize) -> bool {
    at == 0 || w[at - 1].starts_with('\n') || w[at - 1].ends_with(END) && !matches!(bare(&w[at - 1]).as_str(), "mr" | "mrs" | "ms" | "dr" | "prof" | "st" | "vs" | "am" | "pm")
}

/// Takes words out; a capital that was among them goes to the word that now comes first.
pub fn cut(w: &mut Vec<String>, from: usize, to: usize) {
    let first = begins(w, from) && w[from].starts_with(char::is_uppercase);
    w.drain(from..to);
    if let Some(w) = w.get_mut(from).filter(|_| first) {
        upper(w);
    }
}

/// "It will stim- stimulate trading", but "a two- or three-year plan".
fn broken_off(w: &mut Vec<String>) {
    for i in (0..w.len().saturating_sub(1)).rev() {
        let piece = w[i].trim_end_matches(',').strip_suffix('-').is_some_and(|p| p.ends_with(char::is_alphabetic));
        if piece && !matches!(bare(&w[i + 1]).as_str(), "and" | "or" | "to") {
            cut(w, i, i + 1);
        }
    }
}

fn hesitations(w: &mut Vec<String>) {
    // "um" is a word in German and Portuguese, "er" in German.
    let english =
        w.len() < 3 || w.iter().any(|w| matches!(bare(w).as_str(), "the" | "and" | "you" | "is" | "it" | "it's" | "we" | "this" | "that" | "i" | "i'm" | "my" | "of" | "to"));
    for i in 1..w.len() {
        // The recogniser ends a sentence at every pause: "green and. We can ship".
        if w[i - 1].ends_with('.') && matches!(w[i - 1].trim_end_matches('.'), "and" | "or" | "but" | "because") {
            w[i - 1].pop();
            if matches!(bare(&w[i]).as_str(), "we" | "the" | "a" | "you" | "he" | "she" | "it" | "they" | "then" | "my" | "that" | "this" | "uh" | "um") {
                w[i] = w[i].to_lowercase();
            }
        }
    }
    let mut i = 0;
    while i < w.len() {
        let hum = match bare(&w[i]).as_str() {
            "uh" | "umm" | "uhh" | "uhm" | "erm" | "hmm" | "äh" | "ähm" | "euh" => true,
            "um" => english || w[i].ends_with(','), // no German puts a comma after "um"
            "er" => english,
            "like" => i > 0 && w[i] == "like," && w[i - 1].ends_with(','), // "a, like, a weird day"
            _ => false,
        };
        if !hum {
            i += 1;
            continue;
        }
        // "I think um. We" keeps its full stop, "green and. Uh, we" loses it.
        let stop = w[i].chars().last().filter(|c| END.contains(c));
        // And "can we, uh, talk" loses both commas.
        let loose = i > 0
            && w[i - 1].ends_with(['.', ','])
            && (bare(&w[i]) == "like"
                || matches!(bare(&w[i - 1]).as_str(), "and" | "but" | "so" | "or" | "the" | "a" | "to" | "we" | "i" | "is" | "of" | "that" | "with" | "for" | "can"));
        let new = begins(w, i);
        cut(w, i, i + 1);
        if loose {
            w[i - 1].pop();
            if let Some(next) = w.get_mut(i).filter(|w| new && !w.starts_with('I')) {
                *next = next.to_lowercase();
            }
        } else if let Some(stop) = stop.filter(|_| i > 0 && !w[i - 1].ends_with(END)) {
            let before = w[i - 1].trim_end_matches(PAUSE).len();
            w[i - 1].truncate(before);
            w[i - 1].push(stop);
        }
    }
}

/// Nobody stops on these, so what they end was given up.
pub const OPEN: [&str; 32] = [
    "to", "is", "was", "are", "were", "the", "a", "an", "just", "that", "of", "and", "or", "with", "for", "my", "your", "our", "probably", "really", "would", "could", "should",
    "will", "can", "be", "send", "if", "by", "at", "from", "because",
];

/// "The launch, the launch should" and "Can you send? Can you forward" said twice; the second try counts.
fn repeats(w: &mut Vec<String>) {
    const TWICE: [&str; 23] =
        ["i", "the", "a", "an", "to", "and", "we", "it", "he", "she", "they", "in", "of", "my", "but", "let's", "i'll", "i'm", "it's", "for", "with", "at", "this"];
    let same = |w: &[String], a: usize, b: usize, n: usize| b + n <= w.len() && (0..n).all(|k| bare(&w[a + k]) == bare(&w[b + k]));
    let mut i = 0;
    while i < w.len() {
        let twice = (1..=4).rev().find(|&n| {
            same(w, i, i + n, n)
                && match n {
                    // One word can be meant: "very, very", "no, no".
                    // "She said that she, she told me" is a new start, which `mend` looks at.
                    1 => {
                        TWICE.contains(&bare(&w[i]).as_str())
                            && !(w[i].ends_with(',') && i > 1 && !w[i - 1].ends_with(PAUSE) && matches!(bare(&w[i]).as_str(), "i" | "he" | "she" | "they" | "we" | "it"))
                    }
                    2 => bare(&w[i + 1]) != "and", // over and over and over
                    _ => true,
                }
        });
        let again = || {
            (2..=4)
                .rev()
                .flat_map(|n| (n + 1..=n + 2).map(move |k| (n, k)))
                .find(|&(n, k)| same(w, i, i + k, n) && w[i + k - 1].ends_with(PAUSE) && OPEN.contains(&bare(&w[i + k - 1]).as_str()))
        };
        let thrice = || (TWICE.contains(&bare(&w[i]).as_str()) && same(w, i, i + 1, 1) && same(w, i, i + 2, 1)).then_some(2);
        match twice.or_else(thrice).or_else(|| again().map(|(_, k)| k)) {
            Some(n) => {
                // The recogniser starts a sentence at the second try: "so is this, Is this on".
                let small = w[i].starts_with(char::is_lowercase) && bare(&w[i]) == bare(&w[i + n]);
                cut(w, i, i + n);
                if small && (TWICE.contains(&bare(&w[i]).as_str()) || OPEN.contains(&bare(&w[i]).as_str())) {
                    w[i] = w[i].to_lowercase();
                }
            }
            None => i += 1,
        }
    }
}

/// "a question mark", "the new line": talked about, not meant as one.
pub fn named(w: &[String], at: usize) -> bool {
    at > 0
        && !w[at - 1].ends_with(PAUSE)
        && matches!(
            bare(&w[at - 1]).as_str(),
            "a" | "an"
                | "the"
                | "this"
                | "that"
                | "these"
                | "every"
                | "each"
                | "one"
                | "another"
                | "your"
                | "our"
                | "my"
                | "his"
                | "her"
                | "their"
                | "its"
                | "no"
                | "of"
                | "with"
                | "or"
                | "and"
                | "whole"
                | "entire"
                | "brand"
        )
}

/// Puts a mark where the word before ends, in place of the one the recogniser guessed.
fn attach(w: &mut [String], at: usize, mark: &str) {
    if at > 0 && !w[at - 1].starts_with('\n') {
        let end = w[at - 1].trim_end_matches(PAUSE).len();
        w[at - 1].truncate(end);
        w[at - 1] += mark;
    }
}

/// "New line", "question mark", "open quote", said aloud.
fn marks(w: &mut Vec<String>) {
    let (mut i, mut dictated) = (0, false);
    // Said more than once it is a list, even without a pause after it.
    let bullet = |w: &[String], i: usize| one_of(w, i, &["bullet point", "next bullet", "new bullet"]);
    let counted =
        |w: &[String], i: usize| w.get(i + 2).is_some_and(|w| matches!(bare(w).as_str(), "one" | "two" | "three" | "is" | "was") || w.starts_with(|c: char| c.is_ascii_digit()));
    let count = |loose: bool| (0..w.len()).filter(|&i| (loose || i == 0 || w[i - 1].ends_with(PAUSE)) && bullet(w, i).is_some() && !named(w, i) && !counted(w, i)).count();
    let bullets = count(false) > 1;
    // When they begin with one, not even before it.
    let loose = bullet(w, 0).is_some() && count(true) > 1;
    while i < w.len() {
        let paused = i == 0 || w[i - 1].ends_with(PAUSE) || w[i - 1].starts_with('\n');
        let ends = |w: &[String], n: usize| i + n == w.len() || w[i + n - 1].ends_with(PAUSE);
        let fresh = |w: &[String], n: usize| ends(w, n) || w[i + n].starts_with(char::is_uppercase);
        let is = |w: &[String], phrases: &[&str]| one_of(w, i, phrases).filter(|_| !named(w, i));
        if let Some(n) = is(w, &["new line", "newline", "new paragraph"]).filter(|&n| paused || fresh(w, n)) {
            let lines = if bare(&w[i + n - 1]) == "paragraph" { "\n\n" } else { "\n" };
            w.splice(i..i + n, [lines.to_owned()]);
            if let Some(next) = w.get_mut(i + 1) {
                upper(next);
            }
            i += 1;
        } else if let Some(n) = bullet(w, i).filter(|&n| (paused || loose) && !named(w, i) && (ends(w, n) || (bullets || loose) && !counted(w, i))) {
            w.splice(i..i + n, [if i == 0 { "-" } else { "\n-" }.to_owned()]);
            if let Some(next) = w.get_mut(i + 1) {
                upper(next);
            }
            if i > 0 && w[i - 1].ends_with(',') {
                w[i - 1].pop();
            }
            i += 1;
        } else if let Some((n, mark)) = [("question mark", "?"), ("exclamation mark", "!"), ("exclamation point", "!"), ("full stop", ".")]
            .iter()
            .find_map(|(p, m)| is(w, &[p]).filter(|&n| i > 0 && fresh(w, n)).map(|n| (n, m)))
        {
            attach(w, i, mark);
            w.drain(i..i + n);
            if let Some(next) = w.get_mut(i) {
                upper(next);
            }
            dictated = true;
        } else if is(w, &["comma"]).is_some() && i > 0 && (paused || ends(w, 1)) {
            attach(w, i, ",");
            w.remove(i);
            dictated = true;
        } else if let Some(mark) = [("colon", ":"), ("semicolon", ";")].iter().find_map(|(p, m)| is(w, &[p]).map(|_| m)).filter(|_| i > 0 && paused && ends(w, 1)) {
            attach(w, i, mark);
            w.remove(i);
            dictated = true;
        } else if is(w, &["period"]).is_some() && i > 0 && w[i].ends_with(PAUSE) && (paused || dictated) {
            // On its own it could be "the trial period", so it takes another sign of dictated punctuation.
            attach(w, i, ".");
            w.remove(i);
        } else if is(w, &["quote"]).is_some()
            && let Some(end) = unquote(w, i)
        {
            let n = if bare(&w[end]) == "unquote" { 1 } else { 2 };
            let after: String = w[end + n - 1].chars().filter(|c| PAUSE.contains(c)).collect();
            if !w[end - 1].ends_with(['!', '?']) {
                attach(w, end, &after);
            }
            w[end - 1].push('”');
            w.drain(end..end + n);
            w.remove(i);
            w[i].insert(0, '“');
        } else if let Some((n, open)) = [("open quote", "“"), ("open quotes", "“"), ("open parenthesis", "("), ("open parentheses", "("), ("open bracket", "(")]
            .iter()
            .find_map(|(p, m)| is(w, &[p]).filter(|&n| i + n < w.len()).map(|n| (n, m)))
        {
            w.drain(i..i + n);
            w[i].insert_str(0, open);
        } else if let Some((n, close)) = [("close quote", "”"), ("close quotes", "”"), ("close parenthesis", ")"), ("close parentheses", ")"), ("close bracket", ")")]
            .iter()
            .find_map(|(p, m)| is(w, &[p]).filter(|_| i > 0).map(|n| (n, m)))
        {
            let after: String = w[i + n - 1].chars().filter(|c| PAUSE.contains(c)).collect();
            if *close == ")" {
                attach(w, i, "");
            }
            w[i - 1] += close;
            if *close == ")" {
                w[i - 1] += after.trim_matches(',');
            }
            w.drain(i..i + n);
        } else {
            i += 1;
        }
    }
}

/// Where the "unquote" is that belongs to the "quote" at `at`. "His quote unquote friend" has nothing in between.
fn unquote(w: &[String], at: usize) -> Option<usize> {
    (at + 1..w.len()).find(|&i| one_of(w, i, &["unquote", "end quote"]).is_some()).filter(|&i| i > at + 1)
}

/// The recogniser writes "at 3.30". Only where it is clearly the time of day, and then the other times too.
fn times(w: &mut [String]) {
    let clock = |s: &str| {
        s.split_once('.')
            .is_some_and(|(h, m)| h.parse::<u8>().is_ok_and(|h| h < 24) && m.len() == 2 && m.parse::<u8>().is_ok_and(|m| m < 60) && !h.starts_with('+') && !m.starts_with('+'))
    };
    let half = |i: usize| i > 0 && w.get(i).is_some_and(|w| matches!(bare(w).as_str(), "am" | "pm")) && w[i - 1].starts_with(|c: char| c.is_ascii_digit());
    let round = |s: &str| s.ends_with(['0', '5']);
    let next = |i: usize| if w[i].ends_with(PAUSE) { String::new() } else { w.get(i + 1).map(|w| bare(w)).unwrap_or_default() };
    // "at 4.15 percent", but "at 4.15 on Friday"
    let alone = |i: usize| matches!(next(i).as_str(), "" | "on" | "in" | "and" | "or" | "so" | "for" | "with" | "to" | "today" | "tomorrow" | "tonight" | "sharp" | "instead");
    let said = |i: usize| clock(core(&w[i])) && (half(i + 1) || i > 0 && matches!(bare(&w[i - 1]).as_str(), "at" | "by" | "until" | "till") && round(core(&w[i])) && alone(i));
    if !(0..w.len()).any(|i| said(i) || half(i)) {
        return;
    }
    let all: Vec<usize> = (0..w.len())
        .filter(|&i| {
            said(i)
                || i > 0
                    && clock(core(&w[i]))
                    && round(core(&w[i]))
                    && (alone(i) || half(i + 1))
                    && !matches!(bare(&w[i - 1]).as_str(), "version" | "release" | "python" | "ios" | "macos")
        })
        .collect();
    for i in all {
        w[i] = w[i].replacen('.', ":", 1);
    }
}

const SITES: [&str; 24] = ["com", "org", "net", "io", "app", "dev", "ai", "co", "edu", "gov", "me", "uk", "de", "fr", "es", "it", "nl", "eu", "us", "ca", "ch", "at", "be", "pt"];
const FILES: [&str; 21] = ["py", "js", "ts", "tsx", "jsx", "json", "txt", "md", "rs", "go", "html", "css", "yaml", "yml", "toml", "csv", "pdf", "sh", "swift", "java", "png"];
const MAIL: [&str; 14] = ["gmail", "googlemail", "outlook", "hotmail", "yahoo", "icloud", "hey", "proton", "protonmail", "aol", "gmx", "live", "fastmail", "msn"];

fn core(w: &str) -> &str {
    w.trim_end_matches(PAUSE)
}

fn site(w: &str) -> bool {
    core(w).rsplit_once('.').is_some_and(|(name, end)| !name.is_empty() && SITES.contains(&end.to_lowercase().as_str()))
}

/// "maria.lopez at gmail.com", "example.com slash pricing", "parser dot py", "dash dash force".
fn addresses(w: &mut Vec<String>) {
    let mut i = 1;
    while i < w.len() {
        let joins = i + 1 < w.len() && !w[i - 1].ends_with(PAUSE) && !w[i - 1].starts_with('\n') && !w[i + 1].starts_with('\n');
        let path = |w: &str| site(w) || w.contains('.') && w.contains('/');
        let mark = match w[i].trim_end_matches(',').to_lowercase().as_str() {
            _ if i + 1 == w.len() => None,
            "dot" if joins && !named(w, i) && [&SITES[..], &FILES].iter().any(|l| l.contains(&bare(&w[i + 1]).as_str())) => Some("."),
            "underscore" if joins && !named(w, i) => Some("_"),
            "slash" if path(core(&w[i - 1])) => Some("/"),
            "dash" if w[i - 1].contains('/') && path(&w[i - 1]) => Some("-"),
            _ => None,
        };
        if let Some(mark) = mark {
            let next = if mark == "/" || mark == "-" { w[i + 1].to_lowercase() } else { w[i + 1].clone() };
            let joined = format!("{}{mark}{next}", core(&w[i - 1]));
            w.splice(i - 1..=i + 1, [joined]);
        } else {
            i += 1;
        }
    }
    let mut i = 0;
    while i + 2 < w.len() {
        let near = !w[i + 1].starts_with('\n') && !w[i + 2].starts_with('\n');
        if near && says(w, i, "dash dash") {
            let flag = format!("--{}", w[i + 2].to_lowercase());
            w.splice(i..i + 3, [flag]);
        } else if near && says(w, i, "at sign") {
            let name = format!("@{}", w[i + 2]);
            w.splice(i..i + 3, [name]);
        }
        i += 1;
    }
    let mut i = 1;
    while i + 1 < w.len() {
        // The recogniser hears "blue river.org" where one word was meant.
        let far = (1..=3).find(|&n| w.get(i + n).is_some_and(|w| site(w)) && w[i + 1..i + n].iter().all(|w| w.chars().all(char::is_alphanumeric)));
        if let Some(n) = far.filter(|&n| w[i] == "at" && mailbox(w, i - 1, &w[i + n])) {
            let address = format!("{}@{}", w[i - 1], w[i + 1..=i + n].concat()).to_lowercase();
            w.splice(i - 1..=i + n, [address]);
        }
        i += 1;
    }
}

/// Is the word at `at` somebody's mailbox at `host`, or are they just at google.com?
fn mailbox(w: &[String], at: usize, host: &str) -> bool {
    let name = &w[at];
    if !name.chars().all(|c| c.is_alphanumeric() || "._-+".contains(c)) {
        return false;
    }
    let asked = at > 0 && matches!(bare(&w[at - 1]).as_str(), "to" | "at" | "email" | "mail" | "is" | "address" | "contact" | "or" | "on");
    let someone = matches!(bare(name).as_str(), "me" | "you" | "us" | "him" | "her" | "them" | "it" | "work" | "lunch" | "look") || name.starts_with(char::is_uppercase);
    let provider = host.split('.').next().is_some_and(|h| MAIL.contains(&h.to_lowercase().as_str()));
    name.contains(['.', '_'])
        || name.chars().any(|c| c.is_ascii_digit()) && name.chars().any(char::is_alphabetic)
        || asked && !someone
        || provider && !matches!(bare(name).as_str(), "me" | "you" | "us" | "him" | "her" | "them" | "it")
}

/// "Scratch that" takes back the sentence before it, or the one it interrupts.
fn scratched(w: &mut Vec<String>) {
    let mut i = 1;
    while i < w.len() {
        let said = one_of(w, i, &["scratch that", "strike that", "delete that last", "scratch the last", "delete that", "never mind that", "forget that"]);
        let Some(mut n) = said.filter(|_| w[i - 1].ends_with(PAUSE) || matches!(bare(&w[i - 1]).as_str(), "a" | "an" | "the" | "to" | "and")) else {
            i += 1;
            continue;
        };
        if one_of(w, i + n, &["last"]).is_some() {
            n += 1;
        }
        let last = bare(&w[i + n - 1]) == "last";
        if one_of(w, i + n, &["bit", "part", "sentence", "line", "one"]).is_some() {
            n += 1;
        }
        if !w[i + n - 1].ends_with(PAUSE) && i + n < w.len() {
            i += 1;
            continue;
        }
        let whole = begins(w, i);
        let mut from = i - 1;
        while !begins(w, from) {
            from -= 1;
        }
        let next = i + n;
        // Said again from the same words on: keep what came before those ("Dear Mr. Holt,").
        let again = (from..i).find(|&at| next + 1 < w.len() && bare(&w[at]) == bare(&w[next]) && bare(&w[at + 1]) == bare(&w[next + 1]));
        let clear = says(w, i, "scratch") || says(w, i, "strike") || last;
        if !clear && (again.is_none() || !whole) {
            i += 1; // "Delete that." may well be what they want typed
        } else if next + 2 >= w.len() && next < w.len() && kind(&w[next]).is_some() {
            w.splice(i..next, ["No".into(), "wait,".into()]); // only the last word was wrong
            i += 1;
        } else {
            cut(w, again.unwrap_or(from), next);
            if again.is_none()
                && let Some(w) = w.get_mut(from)
            {
                upper(w);
            }
            i = from.max(1);
        }
    }
}

#[derive(Clone, Copy, PartialEq)]
enum Kind {
    Day,
    Month,
    Place,
    Money,
    Count,
}

/// What sort of value a word is. A correction swaps one for another of the same sort.
fn kind(w: &str) -> Option<Kind> {
    let b = bare(w);
    let digits = b.starts_with(|c: char| c.is_ascii_digit());
    let name = w.starts_with(char::is_uppercase); // "may" and "march" are verbs
    Some(match b.as_str() {
        "monday" | "tuesday" | "wednesday" | "thursday" | "friday" | "saturday" | "sunday" if name => Kind::Day,
        "january" | "february" | "march" | "april" | "may" | "june" | "july" | "august" | "september" | "october" | "november" | "december" if name => Kind::Month,
        "one" | "two" | "three" | "four" | "five" | "six" | "seven" | "eight" | "nine" | "ten" | "eleven" | "twelve" | "noon" | "midnight" => Kind::Count,
        "first" | "second" | "third" => Kind::Place,
        _ if digits && w.starts_with(['$', '€', '£']) => Kind::Money,
        _ if digits && ["st", "nd", "rd", "th"].iter().any(|s| b.ends_with(s)) => Kind::Place,
        _ if digits => Kind::Count,
        _ => return None,
    })
}

/// "On Tuesday. No wait. Thursday at noon" -> "on Thursday at noon".
fn corrected(w: &mut Vec<String>) {
    const MARKS: [&str; 19] = [
        "no that's wrong",
        "wait no",
        "no wait",
        "oh wait",
        "oh no",
        "i mean",
        "or rather",
        "or actually",
        "make it",
        "make that",
        "let's say",
        "let's make it",
        "not",
        "no",
        "wait",
        "sorry",
        "actually",
        "correction",
        "rather",
    ];
    let mut i = 1;
    while i < w.len() {
        // The marker, then perhaps the little word that stood before the first value: "in June, sorry, in July".
        let mut to = i;
        while let Some(n) = one_of(w, to, &MARKS[..12]).or_else(|| one_of(w, to, &MARKS[13..])) {
            to += n;
        }
        let words = to - i;
        if words > 0 && one_of(w, to, &["the", "on", "at", "in", "for", "to", "by"]).is_some() {
            to += 1;
        }
        let new = w.get(to).and_then(|w| kind(w)).filter(|_| words > 0);
        let old = new.and_then(|new| (i.saturating_sub(2)..i).rev().find(|&at| kind(&w[at]) == Some(new)));
        let Some(old) = old.filter(|&old| {
            (old..i).all(|k| !w[k].ends_with('?') && !w[k].starts_with('\n'))
                && bare(&w[old]) != bare(&w[to])
                && (old + 1..i).all(|k| matches!(bare(&w[k]).as_str(), "am" | "pm" | "o'clock" | "percent" | "euros" | "dollars"))
        }) else {
            i += 1;
            continue;
        };
        let after = w.get(to + 1).filter(|_| !w[to].ends_with(PAUSE)).map(|w| bare(w)).unwrap_or_default();
        let own = matches!(after.as_str(), "is" | "are" | "was" | "were" | "will" | "would" | "can" | "works" | "isn't" | "doesn't" | "won't" | "has" | "or")
            || after == "of" && new != Some(Kind::Place);
        let weak = words == 1 && matches!(bare(&w[i]).as_str(), "sorry" | "no" | "wait" | "actually") && w[i - 1].ends_with(END);
        let fits = after.is_empty() || matches!(after.as_str(), "am" | "pm" | "in" | "at" | "on" | "from" | "with" | "for" | "to" | "and" | "o'clock" | "percent");
        if own || weak && !fits {
            i += 1;
            continue;
        }
        w.drain(old..to);
        i = old.max(1);
    }
}

/// The recogniser writes "the 1st is that" and "2nd, hiring". Dates keep their figures.
fn ordinals(w: &mut [String]) {
    for i in 0..w.len() {
        let word = match core(&w[i]) {
            "1st" => "first",
            "2nd" => "second",
            "3rd" => "third",
            _ => continue,
        };
        let next = w.get(i + 1).map(|w| bare(w)).unwrap_or_default();
        let dated = next == "of"
            || i > 0 && (kind(&w[i - 1]) == Some(Kind::Month) || kind(&w[i - 1]) == Some(Kind::Day))
            || i > 1
                && bare(&w[i - 1]) == "the"
                && matches!(bare(&w[i - 2]).as_str(), "on" | "by" | "until" | "till" | "from" | "since" | "before" | "after" | "for")
                && (next.is_empty() || w[i].ends_with(PAUSE) || matches!(next.as_str(), "at" | "to" | "and" | "in"))
            || w.get(i + 1).and_then(|w| kind(w)) == Some(Kind::Month);
        if !dated {
            let first = begins(w, i);
            let mut new = word.to_owned() + &w[i][core(&w[i]).len()..];
            if first {
                upper(&mut new);
            }
            w[i] = new;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn says_what_was_meant() {
        for (heard, meant) in [
            ("um hey jordan so the launch, the launch should move to to thursday", "hey jordan so the launch should move to thursday"),
            ("The build is green and. Uh, we can ship.", "The build is green and we can ship."),
            ("Sty- styling tools stim- stimulate a two- or three-year plan.", "Styling tools stimulate a two- or three-year plan."),
            ("Um, um, can we, uh, talk about the, the budget?", "Can we talk about the budget?"),
            ("Um, so let's, uh, let's meet Friday at 10.", "So let's meet Friday at 10."),
            ("Um. So is this, uh, Is this thing on?", "So is this thing on?"),
            ("Um, no signal out here, but, but I can still write this down.", "No signal out here, but I can still write this down."),
            ("I'll, I'll bring the cake.", "I'll bring the cake."),
            ("Can you send? Can you forward me the invoice?", "Can you forward me the invoice?"),
            ("If you could just, if you could take a look.", "If you could take a look."),
            ("Hi Tom, new line. Thanks for the photos. New line. See you soon.", "Hi Tom,\nThanks for the photos.\nSee you soon."),
            ("Bullet point, fix the header. Bullet point, new footer.", "- Fix the header.\n- New footer."),
            ("Bullet point milk bullet point tea bullet point bread", "- Milk\n- Tea\n- Bread"),
            ("She said, quote, Hello there, unquote.", "She said, “Hello there.”"),
            ("He called it quote a big win end quote and left.", "He called it “a big win” and left."),
            ("Let's meet at 3.30 tomorrow.", "Let's meet at 3:30 tomorrow."),
            ("I'll call you at 2.30 p.m. or 4.15.", "I'll call you at 2:30 p.m. or 4:15."),
            ("Wake me at 6.42 am, not 7.", "Wake me at 6:42 am, not 7."),
            ("The meeting is at 10 a.m., not 9.15.", "The meeting is at 10 a.m., not 9:15."),
            ("I'm there at 11.10, so version 3.50 ships by 12.30.", "I'm there at 11:10, so version 3.50 ships by 12:30."),
            ("Are you coming question mark?", "Are you coming?"),
            ("Please bring 3 things, colon, a pen, comma, paper, comma, and your badge period.", "Please bring 3 things: a pen, paper, and your badge."),
            ("My email is maria.lopez at gmail.com.", "My email is maria.lopez@gmail.com."),
            ("You can reach me at tom underscore becker at outlook.com or by phone.", "You can reach me at tom_becker@outlook.com or by phone."),
            ("You can write to info at blue river dot org.", "You can write to info@blueriver.org."),
            ("Bullet point fix the header. Bullet point add a footer.", "- Fix the header.\n- Add a footer."),
            ("Bullet point 2 is wrong. Bullet point 3 is fine.", "Bullet point 2 is wrong. Bullet point 3 is fine."),
            ("Check github.com slash rust dash lang slash rust.", "Check github.com/rust-lang/rust."),
            ("Run git push dash dash force and then npm install.", "Run git push --force and then npm install."),
            ("It throws on line 42 of parser dot py.", "It throws on line 42 of parser.py."),
            ("So I was thinking we could, scratch that. Let's just call them.", "Let's just call them."),
            ("Dear Mr. Holt, I am writing to complain. Delete that. I am writing to ask.", "Dear Mr. Holt, I am writing to ask."),
            ("I'll be there at 7. Scratch that. 8.", "I'll be there at 8."),
            ("Let's meet on Tuesday. No wait. Thursday at noon.", "Let's meet on Thursday at noon."),
            ("The meeting is at 3 p.m. Sorry, 4 p.m. in room two.", "The meeting is at 4 p.m. in room two."),
            ("The flight is on the 12th, no, the 13th of May.", "The flight is on the 13th of May."),
            ("The 1st hour is great, on the 2nd of May.", "The first hour is great, on the 2nd of May."),
        ] {
            assert_eq!(tidy(heard), meant);
        }
    }

    #[test]
    fn leaves_alone_what_only_looks_like_it() {
        for heard in [
            "That is very, very good, I had had enough. No, no, no.",
            "Wir treffen uns um drei.",
            "Um drei, bitte.",
            "What it is, is a mess.",
            "Send me a quote for the roof. That unquote thing was odd.",
            "It's his quote unquote friend.",
            "Inflation is at 4.15 percent and version 3.50 is out.",
            "It is 3.30 metres long, at 3.5 we stop.",
            "Pi is about 3.14.",
            "I am paying 3.50 for that, and the PM wants 4.50.",
            "I like it. I like you.",
            "We're launching a new line of shoes, and the trial period ends on Friday.",
            "I had a comma in the wrong place, and a question mark.",
            "We are meeting at google.com headquarters at 9.",
            "Look at the old file. Delete that. Then run it again.",
            "The table is at 3. Sorry, 4 of us can't come.",
            "I can't come on Tuesday. Sorry, Thursday is bad too.",
            "Is it 4? No, 5.",
            "No, wait for me at the station.",
        ] {
            assert_eq!(tidy(heard), heard);
        }
    }
}
