//! Corrections and false starts in dictated words. Code finds the places and writes down every way it could have been
//! meant, the model only picks one. So it cannot answer, translate, improve or lose anything, and clean sentences never wait for it.

use crate::tidy::{PAUSE, bare, begins, cut};

/// Below this the words stay as they were said.
const SURE: f32 = 0.75;
/// The same where a sentence had ended: the next one more often says something new.
const SURE_ACROSS: f32 = 0.88;

const TURNS: [&str; 33] = [
    "no wait",
    "wait no",
    "oh wait",
    "no sorry",
    "sorry no",
    "actually no",
    "no actually",
    "i mean",
    "i meant",
    "or rather",
    "or actually",
    "make that",
    "well not",
    "no",
    "wait",
    "sorry",
    "actually",
    "correction",
    "rather",
    "oops",
    "nein",
    "non",
    "pardon",
    "désolé",
    "perdón",
    "digo",
    "scusa",
    "anzi",
    "não",
    "desculpa",
    "nee",
    "entschuldigung",
    "plutôt",
];

/// `pick` gets what was said and the ways to read it, and returns one of them and how sure it is.
pub fn mend<E>(line: &str, mut pick: impl FnMut(&str, &[String]) -> Result<(usize, f32), E>) -> Result<String, E> {
    let mut w: Vec<String> = line.split(' ').map(String::from).collect();
    let mut i = 1;
    while i < w.len() {
        let mut from = i - 1;
        while !begins(&w, from) {
            from -= 1;
        }
        let ways = if w[i - 1].ends_with(PAUSE) { ways(&w, from, i) } else { vec![] };
        if !ways.is_empty() {
            let to = sentence(&w, i + turn(&w, i));
            let said = w[from..to].to_vec();
            // "I'll take a, do you have" cannot stay. Most other things may have been meant.
            let mut options = if stop(&w, from, i) == Stop::Lost || plain(&w, from, i) { vec![] } else { vec![said.clone()] };
            options.extend(ways);
            let texts: Vec<String> = options.iter().map(|o| o.join(" ")).collect();
            let (mut at, sure) = if texts.len() == 1 { (0, 1.0) } else { pick(&said.join(" "), &texts)? };
            let ended = w[i - 1].ends_with(['.', '?', '!']);
            if sure < if ended { SURE_ACROSS } else { SURE } && options[0] == said {
                at = 0; // typing too much is a smaller harm than losing something
            }
            if options[at] != said {
                w.splice(from..to, options.swap_remove(at));
                i = from + 1; // what is left can hold another
                continue;
            }
        }
        i += turn(&w, i).max(1);
    }
    Ok(w.join(" "))
}

#[derive(PartialEq)]
enum Stop {
    /// "I'll take a, do you have": nobody stops there.
    Lost,
    /// "I wanted to. I was hoping" or "You can if you want to. I don't mind"?
    Maybe,
    Whole,
}

fn stop(w: &[String], from: usize, at: usize) -> Stop {
    let (last, next) = (bare(&w[at - 1]), bare(&w[at]));
    let before = if at - 1 > from { bare(&w[at - 2]) } else { String::new() };
    let comma = w[at - 1].ends_with(',');
    if turn(w, at) > 0 || matches!(next.as_str(), "but" | "and" | "so" | "or" | "because" | "though" | "too" | "then") || w[at - 1].ends_with(['!', ';', ':']) {
        return Stop::Whole;
    }
    let maybe = |yes: bool| if yes { Stop::Maybe } else { Stop::Whole };
    match last.as_str() {
        "a" | "an" | "the" | "my" | "your" | "our" | "if" if w[at - 1].starts_with(char::is_lowercase) => Stop::Lost,
        "to" if matches!(before.as_str(), "is" | "was") => Stop::Lost,
        // "Who it was." and "The thing is, we can't" are whole, "The report is." is not.
        "is" | "was" | "are" | "were" | "will" | "would" | "could" | "should" | "can" => maybe(!comma && !small(&before)),
        "to" if w[from..at].iter().any(|w| bare(w) == "if") => Stop::Whole, // "if you want to."
        "to" | "of" | "with" | "for" | "by" | "at" | "from" => maybe(comma || !matches!(bare(&w[from]).as_str(), "what" | "who" | "where" | "which" | "how")),
        "that" | "really" | "any" => maybe(comma),
        "be" | "just" | "probably" | "maybe" => Stop::Maybe,
        _ if comma && !last.ends_with("n't") && last.split_once('\'').is_some_and(|(who, _)| small(who)) => Stop::Lost, // "Tell her I'm,"
        _ => Stop::Whole,
    }
}

/// Is there no doubt that they took something back? "No, sorry, the third floor", "in Rome, no, in Milan".
/// "No, sorry, the kids are sick" says something new.
fn plain(w: &[String], from: usize, at: usize) -> bool {
    let n = turn(w, at);
    let new = at + n;
    if n == 0 || matches!(bare(&w[at]).as_str(), "i" | "oh") || bare(&w[at]) == "or" && bare(&w[at + 1]) != "rather" {
        return false;
    }
    let verb = |w: &String| {
        let w = bare(w);
        w.ends_with("n't")
            || w.contains('\'') && !w.ends_with("'s")
            || matches!(
                w.as_str(),
                "is" | "are"
                    | "was"
                    | "were"
                    | "am"
                    | "has"
                    | "have"
                    | "had"
                    | "can"
                    | "could"
                    | "will"
                    | "would"
                    | "should"
                    | "do"
                    | "does"
                    | "did"
                    | "i"
                    | "we"
                    | "he"
                    | "she"
                    | "they"
                    | "you"
            )
    };
    let end = (new..sentence(w, new)).find(|&i| w[i].ends_with(PAUSE)).map_or(sentence(w, new), |i| i + 1);
    let thing = small(&w[new]) || !w[new].starts_with(char::is_lowercase) || !w[from..at].iter().any(|o| bare(o) == bare(&w[new]));
    let again = w[at - 1].ends_with(',') && w[new - 1].ends_with(',') && (from.max(at.saturating_sub(3))..at).any(|a| bare(&w[a]) == bare(&w[new]));
    said_again(w, from, at, new) || end - new < 6 && !w[new..end].iter().any(verb) && (n > 1 && thing || again)
}

/// The same sentence with one word changed: "Peter and Lisa are coming. Sorry, Peter and Laura are coming."
fn said_again(w: &[String], from: usize, at: usize, new: usize) -> bool {
    let other: Vec<usize> = (from..at).filter(|&i| w.get(new + i - from).is_none_or(|n| bare(n) != bare(&w[i]))).collect();
    at - from > 2 && matches!(other[..], [i] if i + 1 < at)
}

/// Where the sentence that `at` is in ends.
fn sentence(w: &[String], at: usize) -> usize {
    (at + 1..w.len()).find(|&i| begins(w, i)).unwrap_or(w.len())
}

/// How many words say "that was wrong" from `at` on. "Sorry, not Anna," counts as a whole.
fn turn(w: &[String], at: usize) -> usize {
    let says = |at: usize, phrase: &str| phrase.split(' ').enumerate().all(|(i, p)| w.get(at + i).is_some_and(|w| bare(w) == p));
    let mut to = at;
    while let Some(p) = TURNS.iter().find(|p| says(to, p)) {
        to += p.split(' ').count();
        if p.ends_with("not") {
            to -= 1;
        }
    }
    if to > at && says(to, "not that") {
        return 0; // "No, not that one"
    }
    if to > at && says(to, "not") {
        to = (to + 1..w.len().min(to + 5)).find(|&i| w[i].ends_with(PAUSE)).map_or(to, |i| i + 1);
    }
    if to < w.len() { to - at } else { 0 }
}

/// The ways to read a sentence that turns back or starts over at `at`.
fn ways(w: &[String], from: usize, at: usize) -> Vec<Vec<String>> {
    let new = at + turn(w, at);
    let said = &w[from..sentence(w, new)];
    let without = |a: usize, b: usize| {
        let mut s = said.to_vec();
        cut(&mut s, a - from, b - from);
        // "The blue ones? No, sorry, the green ones." is still a question.
        if let Some(last) = s.last_mut().filter(|w| new > at && w[..].ends_with('.') && said[at - from - 1].ends_with('?')) {
            last.pop();
            last.push('?');
        }
        s
    };
    let mut all = vec![];
    if new > at {
        let asked = w[at - 1].ends_with('?') && new - at == 1; // "Is it far? No, not at all."
        let answer = new - at == 1 && w[at].ends_with(['.', '?', '!']) && bare(&w[at]) != "correction";
        if asked || answer || (from..at).all(|i| TURNS.contains(&bare(&w[i]).as_str())) {
            return vec![];
        }
        let to = from + said.len();
        // Said again from the same word on: "[on the fridge, no,] on the door".
        let early = from.max(at.saturating_sub(12));
        let phrase = (new..to).find(|&i| w[i].ends_with(PAUSE)).map_or(to, |i| i + 1) - new;
        if (2..6).contains(&phrase) && at > from + phrase && bare(&w[at - 1]) == bare(&w[new + phrase - 1]) {
            return vec![without(at - phrase, new)]; // "turn [left at the church, I mean] right at the church"
        }
        let mut again: Vec<_> = (early..at).filter(|&a| like(&w[a], &w[new])).collect();
        if again.iter().any(|&a| bare(&w[a]) == bare(&w[new])) {
            again.retain(|&a| bare(&w[a]) == bare(&w[new]));
        }
        // A sentence that had ended goes only for the same one said again. "I can't come. No, sorry, I have to work."
        if w[at - 1].ends_with(['.', '?', '!']) && !said_again(w, from, at, new) {
            again.retain(|&a| a > from || at - from < 3);
        }
        if again.iter().any(|&a| at - a <= to - new + 1) {
            return again.iter().map(|&a| without(a, new)).collect();
        }
        // Only the word that was wrong: "Tell [Ann] the news. No, tell Ben."
        for a in from..at {
            for skip in new..to.min(new + 3) {
                let (n, name) = (to - skip, |w: &str| w.starts_with(char::is_uppercase));
                let led = if skip > new {
                    a > from && bare(&w[a - 1]) == bare(&w[skip - 1])
                } else {
                    like(&w[a], &w[skip]) || n == 1 && a > from && name(&w[a]) == name(&w[skip]) && !small(&w[a])
                };
                // Up to the end only one word may go: "I [can't come tonight]. No, sorry, I have to work" takes nothing back.
                let ends = a > from && a + n == at && n == 1 && skip > new && !small(&w[a - 1]);
                if n <= 3 && (a + n < at || ends) && led && bare(&w[a + n - 1]) != bare(&w[to - 1]) && !w[a..a + n - 1].iter().any(|w| w.ends_with(PAUSE)) {
                    let mut s = [&w[from..a], &w[skip..to], &w[a + n..at]].concat();
                    let (last, end) = (a - from + n - 1, |w: &str| w.trim_end_matches(PAUSE).len());
                    let keep = end(&s[last]);
                    s[last].truncate(keep);
                    s[last] += &w[a + n - 1][end(&w[a + n - 1])..];
                    all.push(s);
                }
            }
        }
        if all.is_empty() {
            all.extend(again.iter().map(|&a| without(a, new)));
        }
        let told = !w[new].starts_with(|c: char| c.is_ascii_digit()) && w[new..new + phrase].iter().any(|n| w[from..at].iter().any(|o| bare(o) == bare(n) && !small(o))); // "I bought milk. No, Tom bought milk"
        if again.is_empty() && !told && (!small(&w[new]) || bare(&w[at]) == "correction") {
            all.extend((early.max(at.saturating_sub(2))..at).filter(|&a| a > from).map(|a| without(a, new)));
        }
        return all;
    }
    let last = bare(&w[at - 1]);
    let open = stop(w, from, at) != Stop::Whole;
    for a in from.max(at.saturating_sub(9))..at {
        let clause = a == from || w[a - 1].ends_with(PAUSE);
        let same = bare(&w[a]) == bare(&w[at]);
        let twice = clause
            && same
            && at - a < 5
            && (last == bare(&w[at]) || OWNERS.contains(&bare(&w[a]).as_str()) || asks(&w[a]) && a + 1 < at && w.get(at + 1).is_some_and(|w1| bare(&w[a + 1]) == bare(w1)));
        // "[We have to be there by,] we need to leave", "She said that [she,] she told me"
        if open && clause || twice || same && a + 1 == at && matches!(last.as_str(), "i" | "he" | "she" | "they" | "we") {
            all.push(without(a, at));
        }
        // "My dad has built [a, he's built] a new shed"
        if open && a > from {
            all.extend((at + 1..(from + said.len()).min(at + 5)).filter(|&b| bare(&w[b - 1]) == bare(&w[a - 1])).map(|b| without(a, b)));
        }
    }
    all
}

const OWNERS: [&str; 9] = ["my", "your", "his", "her", "our", "their", "this", "that", "these"];

/// A word that stands for someone or joins others, not a thing that could have been wrong on its own.
fn small(w: &str) -> bool {
    let w = bare(w);
    let w = w.split('\'').next().unwrap_or_default();
    matches!(
        w,
        "to" | "is"
            | "was"
            | "are"
            | "were"
            | "the"
            | "a"
            | "an"
            | "just"
            | "that"
            | "of"
            | "and"
            | "or"
            | "with"
            | "for"
            | "my"
            | "your"
            | "our"
            | "would"
            | "could"
            | "should"
            | "will"
            | "can"
            | "be"
    ) || matches!(
        w,
        "this"
            | "where"
            | "how"
            | "one"
            | "if"
            | "by"
            | "at"
            | "from"
            | "i"
            | "you"
            | "he"
            | "she"
            | "it"
            | "they"
            | "there"
            | "me"
            | "him"
            | "her"
            | "us"
            | "them"
            | "in"
            | "on"
            | "what"
            | "who"
            | "then"
            | "not"
            | "have"
            | "has"
            | "do"
            | "does"
    )
}

/// "Can you send, can you forward" is one question asked twice; "he was tired, he was hungry" is not one statement.
fn asks(w: &str) -> bool {
    matches!(bare(w).as_str(), "can" | "could" | "would" | "will" | "do" | "did" | "does" | "is" | "are" | "have")
}

/// Do these two words open the same kind of phrase? "a bank", "an office".
fn like(a: &str, b: &str) -> bool {
    let (a, b) = (bare(a), bare(b));
    let article = |w: &str| matches!(w, "a" | "an" | "the") || OWNERS[..6].contains(&w);
    let place = |w: &str| matches!(w, "in" | "on" | "at");
    a == b || article(&a) && article(&b) || place(&a) && place(&b)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn all(line: &str) -> Vec<String> {
        let mut seen = vec![];
        let done = mend(line, |_, ways| {
            seen.extend(ways.iter().cloned());
            Ok::<_, ()>((0, 1.0))
        });
        seen.extend(done.ok().filter(|d| d != line));
        seen
    }

    #[test]
    fn what_was_meant_is_among_the_ways() {
        for (said, meant) in [
            ("Hi Maria, can we move lunch to Thursday? No, wait. Friday at one.", "Hi Maria, can we move lunch to Friday at one?"),
            ("We need 2 chairs. I mean 3 chairs for the hall.", "We need 3 chairs for the hall."),
            ("Put it in the kitchen. I mean the garage.", "Put it in the garage."),
            ("Tell Ann the news. No, tell Ben.", "Tell Ben the news."),
            ("Can you send it to Marco today? No wait, Elena.", "Can you send it to Elena today?"),
            ("Give the keys to Anna. Sorry, not Anna. Laura.", "Give the keys to Laura."),
            ("Paris is lovely in April. Well, not April, May.", "Paris is lovely in May."),
            ("It was Peter who broke the vase. Actually, no, it was Simon.", "It was Simon who broke the vase."),
            ("We have to be there by, we need to leave at 7.", "We need to leave at 7."),
            ("My dad has built a, he's built a new shed.", "My dad has built a new shed."),
            ("She said that she, she told me.", "She told me."),
            ("Ich möchte einen Kaffee, nein, einen Tee bitte.", "Ich möchte einen Tee bitte."),
        ] {
            assert!(all(said).iter().any(|w| w == meant), "{said}: {:#?}", all(said));
        }
    }

    #[test]
    fn a_new_thought_takes_nothing_back() {
        for said in [
            "The shop is closed. Oh no, the lights are on.",
            "I can't come. No, sorry, I have to work.",
            "I can't come tonight. No, sorry, I have to work.",
            "I bought milk. No, Tom bought milk.",
            "Don't call Peter. Actually no, call him, but be nice.",
        ] {
            assert!(mend(said, |_, ways| Ok::<_, ()>((ways.len() - 1, 0.7))).as_deref() == Ok(said), "{said}");
        }
    }

    #[test]
    fn clean_words_need_no_one() {
        for said in [
            "I can't, my car is broken.",
            "No, I can't, the train leaves at six.",
            "No, wait for me at the station.",
            "Write a poem about the sea.",
            "The red one, the blue one, and the green one.",
            "We need new chairs. They cost $40.",
            "I'm not angry, I'm just tired.",
            "Is it far? No, I can walk.",
        ] {
            assert!(all(said).is_empty(), "{said}: {:?}", all(said));
        }
    }

    /// A panic would take the app down, and words may only ever go, never come.
    #[test]
    fn any_words_survive() {
        const WORDS: [&str; 44] = [
            "no,",
            "No,",
            "wait.",
            "sorry,",
            "Sorry.",
            "not",
            "that,",
            "I",
            "mean,",
            "or",
            "rather",
            "actually",
            "correction.",
            "the",
            "a,",
            "to.",
            "Friday",
            "Thursday?",
            "3",
            "4.",
            "$5",
            "p.m.",
            "scratch",
            "that.",
            "new",
            "line.",
            "at",
            "gmail.com",
            "maria.l",
            "slash",
            "dash",
            "dot",
            "py",
            "question",
            "mark",
            "open",
            "quote",
            "um,",
            "And.",
            "she,",
            "she",
            "é!",
            "—",
            "Ann.",
        ];
        let mut seed = 1u64;
        for _ in 0..200_000 {
            let mut next = || {
                seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
                (seed >> 33) as usize
            };
            let said: Vec<&str> = (0..next() % 14).map(|_| WORDS[next() % WORDS.len()]).collect();
            for line in crate::tidy::tidy(&said.join(" ")).split('\n') {
                let done = mend(line, |_, ways| Ok::<_, ()>((next() % ways.len(), 1.0))).unwrap();
                assert!(done.split(' ').count() <= line.split(' ').count(), "{line} -> {done}");
            }
        }
    }
}
