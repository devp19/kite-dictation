//! "I need the following, number one, the slides, number two, a room" becomes a numbered list. Plain code, after everything else.
//! It takes numbers that count up from one with something said after each. When in doubt the words stay a sentence.

use crate::tidy::{PAUSE, bare, begins, named, upper};

#[derive(Clone, Copy, PartialEq)]
enum Count {
    /// "number one", "step one", "point one"
    Named(&'static str),
    /// "one, call the bank"
    Plain,
    /// "first, call the bank"
    Order,
}
const COUNTS: [Count; 5] = [Count::Named("number"), Count::Named("step"), Count::Named("point"), Count::Plain, Count::Order];

const NUMBERS: [&str; 10] = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"];
const ORDERS: [&str; 10] = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"];

/// Words that announce a list.
const LEADS: [&str; 38] = [
    "following",
    "follows",
    "things",
    "steps",
    "points",
    "reasons",
    "items",
    "tasks",
    "questions",
    "plan",
    "list",
    "deliverables",
    "need",
    "todo",
    "to-do",
    "goals",
    "changes",
    "issues",
    "problems",
    "ideas",
    "options",
    "parts",
    "rules",
    "requirements",
    "priorities",
    "features",
    "bugs",
    "topics",
    "fixes",
    "notes",
    "asks",
    "actions",
    "stages",
    "phases",
    "agenda",
    "updates",
    "here's",
    "these",
];

pub fn list(text: &str) -> String {
    let w: Vec<String> = text.replace('\n', " \n ").split(' ').filter(|w| !w.is_empty()).map(String::from).collect();
    let mut out = String::new();
    let mut from = 0;
    while let Some((end, lines)) = (from..w.len()).find_map(|at| COUNTS.iter().find_map(|&c| read(&w, from, at, c))) {
        if !out.is_empty() {
            out += "\n\n";
        }
        out += &lines;
        from = end;
    }
    if from == 0 {
        return text.into();
    }
    let rest = join(&w[from..]);
    if !rest.is_empty() {
        out += "\n\n";
    }
    out + &rest
}

fn join(w: &[String]) -> String {
    w.join(" ").replace(" \n", "\n").replace("\n ", "\n").trim().into()
}

/// A list whose first number is at `at`, with what leads up to it: where it ends, and how it is written.
fn read(w: &[String], from: usize, at: usize, count: Count) -> Option<(usize, String)> {
    let mut marks = vec![(at, number(w, at, 1, count)?)];
    while let Some(next) = (marks[marks.len() - 1].0 + 1..w.len()).find_map(|i| Some((i, number(w, i, marks.len() + 1, count)?))) {
        marks.push(next);
    }
    let start = (from..at).rev().find(|&i| w[i] != "\n" && (begins(w, i) || w[i - 1] == "\n")).unwrap_or(from);
    let lead = w[start..at].iter().any(|w| LEADS.contains(&w.to_lowercase().trim_end_matches(PAUSE)));
    let paused = at == from || w[at - 1].ends_with(PAUSE) || w[at - 1] == "\n" || w[at + marks[0].1 - 1].ends_with(PAUSE);
    let enough = match count {
        Count::Named(_) => marks.len() > 2 || marks.len() == 2 && (lead || paused),
        Count::Plain => marks.len() > 2 || marks.len() == 2 && lead,
        Count::Order => marks.len() > 2 && lead, // otherwise it is how people build an argument
    };
    if !enough {
        return None;
    }

    let mut items: Vec<&[String]> = marks.iter().enumerate().map(|(i, &(m, n))| &w[m + n..marks.get(i + 1).map_or(w.len(), |next| next.0)]).collect();
    // The last one goes on for as long as the others did, and what follows is no longer the list.
    let last = items.pop()?;
    let long = items.iter().map(|i| sentences(i).len()).max()?;
    let ends = sentences(last);
    let over = |&&at: &&usize| {
        matches!(bare(&last[at]).as_str(), "thanks" | "thank" | "cheers" | "that's") || last[at..].len() > 2 && bare(&last[at]) == "let" && bare(&last[at + 1]) == "me"
    };
    let stop = ends.iter().skip(1).find(over).or(ends.get(long)).copied().unwrap_or(last.len());
    items.push(&last[..stop]);

    // "Is the footer done?" asks something.
    let asks = |i: &[String]| i[..sentences(i).get(1).copied().unwrap_or(i.len())].last().is_some_and(|w| w.ends_with('?'));
    let is = |i: &&[String]| i.first().is_some_and(|w| matches!(bare(w).as_str(), "is" | "are")) && !asks(i);
    let thing = |i: &&[String]| i.get(1).is_some_and(|w| matches!(bare(w).as_str(), "the" | "a" | "an" | "to" | "that" | "my" | "our" | "your"));
    if items.iter().any(is) {
        // "Number one is broken, number two is fine" is about two things that have numbers.
        if !items.iter().all(is) || !lead && !(items.len() > 2 && items.iter().all(thing)) {
            return None;
        }
        for i in &mut items {
            *i = &i[1..];
        }
    }
    let single = items.iter().all(|i| sentences(i).len() < 2);
    let mut lines = vec![];
    for (n, item) in items.into_iter().enumerate() {
        let mut item = item.to_vec();
        while item.last().is_some_and(|w| w == "\n" || matches!(bare(w).as_str(), "and" | "then" | "also" | "")) {
            item.pop();
        }
        if matches!(bare(item.first()?).as_str(), "in" | "of" | "on" | "from" | "or" | "was" | "has" | "will") {
            return None;
        }
        let end = item.last_mut()?;
        *end = end.trim_end_matches(if single { &['.', ',', ';', ':'][..] } else { &[',', ';', ':'][..] }).into();
        if !item[0].contains(char::is_uppercase) {
            upper(&mut item[0]);
        }
        lines.push(format!("{}. {}", n + 1, join(&item)));
    }

    let mut intro = w[from..at].to_vec();
    while intro.last().is_some_and(|w| w == "\n" || matches!(bare(w).as_str(), "like" | "and" | "so" | "then" | "")) {
        intro.pop();
    }
    if let Some(end) = intro.last_mut()
        && (!end.ends_with(['.', '!', '?', ':']) || lead && end.ends_with('.'))
        && (lead || at - start > 3 || !end.ends_with(PAUSE))
    {
        *end = end.trim_end_matches(PAUSE).to_owned() + ":";
    }
    let intro = join(&intro);
    Some((w.len() - last.len() + stop, if intro.is_empty() { lines.join("\n") } else { format!("{intro}\n{}", lines.join("\n")) }))
}

/// Where its sentences begin.
fn sentences(w: &[String]) -> Vec<usize> {
    (0..w.len()).filter(|&i| w[i] != "\n" && (begins(w, i) || w[i - 1] == "\n")).collect()
}

/// Does `n` stand at `at`, counting something? As a number of words.
fn number(w: &[String], at: usize, n: usize, count: Count) -> Option<usize> {
    let word = bare(&w[at]);
    let (number, order) = (NUMBERS.get(n - 1)?, ORDERS.get(n - 1)?);
    let digit = n.to_string();
    // The recogniser also writes "number to fix the login number 3".
    let sounds = matches!((n, count), (2, Count::Named(_))) && w.get(at + 1).is_some_and(|w| matches!(bare(w).as_str(), "to" | "too"));
    let paused = at == 0 || w[at - 1].ends_with(PAUSE) || w[at - 1] == "\n";
    let joined = at > 0 && matches!(bare(&w[at - 1]).as_str(), "and" | "then");
    match count {
        Count::Named(name) => {
            let free = paused
                || !named(w, at) && !matches!(bare(&w[at - 1]).as_str(), "from" | "to" | "between" | "than" | "at" | "in" | "as" | "for" | "is" | "are" | "was" | "were" | "be");
            let free = free || at > 0 && joined;
            if name == "point" && w[at].starts_with('.') && (word == *number || word == digit) {
                return paused.then_some(1); // ".2, the copy is too long"
            }
            let next = w.get(at + 1).map(|w| bare(w))?;
            let right = next == *number || next == digit || sounds && (at + 2..w.len()).any(|i| self::number(w, i, 3, count).is_some());
            (word == name && !w[at].ends_with(PAUSE) && right && free).then_some(2)
        }
        Count::Plain => {
            let right = word == *number || word == digit || n == 4 && word == "for";
            (right && w[at].ends_with([',', '.', ':']) && (paused || joined)).then_some(1)
        }
        Count::Order => {
            let right =
                word == *order || word.strip_suffix("ly") == Some(order) || word.starts_with(&digit) && ["st", "nd", "rd", "th"].iter().any(|s| word == format!("{digit}{s}"));
            if !right || !paused && !joined {
                return None;
            }
            if n == 1 && w.get(at + 2).is_some_and(|all| bare(&w[at + 1]) == "of" && bare(all) == "all") {
                return Some(3);
            }
            (n == 1 || w[at].ends_with([',', '.', ':'])).then_some(1)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// As Apple's recogniser wrote them down.
    #[test]
    fn counts_become_lists() {
        for (heard, meant) in [
            (
                "I want the following deliverables, like, number one, do the landing page. Number two, fix the login, number three, write the docs.",
                "I want the following deliverables:\n1. Do the landing page\n2. Fix the login\n3. Write the docs",
            ),
            (
                "I want the following deliverables like number one, do the landing page number two, fix the login number three, write the docs.",
                "I want the following deliverables:\n1. Do the landing page\n2. Fix the login\n3. Write the docs",
            ),
            (
                "I want the following deliverables like number one, do the landing page number to fix the login number 3, write the docs.",
                "I want the following deliverables:\n1. Do the landing page\n2. Fix the login\n3. Write the docs",
            ),
            (
                "I want number one do the landing page number two fix the login number three write the docs",
                "I want number one do the landing page number two fix the login number three write the docs"
                    .replace("I want number one do", "I want:\n1. Do")
                    .replace(" number two fix", "\n2. Fix")
                    .replace(" number three write", "\n3. Write")
                    .as_str(),
            ),
            (
                "Here's what I need. Number one, update the pricing page. Number two, email the investors. Number three, book the flights. Thanks. Let me know if anything is unclear.",
                "Here's what I need:\n1. Update the pricing page\n2. Email the investors\n3. Book the flights\n\nThanks. Let me know if anything is unclear.",
            ),
            ("Three things. One, call the bank, two, pay the rent. Three, clean the kitchen.", "Three things:\n1. Call the bank\n2. Pay the rent\n3. Clean the kitchen"),
            (
                "There are three things to do. First, call the bank. Second, pay the rent, and third, clean the kitchen.",
                "There are three things to do:\n1. Call the bank\n2. Pay the rent\n3. Clean the kitchen",
            ),
            (
                "Okay, so the plan is, 1st we fix the bug. Second, we ship it, and third, we tell everybody.",
                "Okay, so the plan is:\n1. We fix the bug\n2. We ship it\n3. We tell everybody",
            ),
            ("Number one is the price. Number 2 is the quality, and number 3 is the delivery time.", "1. The price\n2. The quality\n3. The delivery time"),
            ("Step one, open the app, step two, click on settings. Step three, turn it off.", "1. Open the app\n2. Click on settings\n3. Turn it off"),
            (
                "Can you do the following? One, rename the button, two, move the logo to the left. Three, make the text bigger. For, remove the banner.",
                "Can you do the following?\n1. Rename the button\n2. Move the logo to the left\n3. Make the text bigger\n4. Remove the banner",
            ),
            (
                "For tomorrow, I need number one, the slides, number two, the budget, and number three, a room for 10 people.",
                "For tomorrow, I need:\n1. The slides\n2. The budget\n3. A room for 10 people",
            ),
            (
                "I need you to do a few things for me. Number one, check the emails, and number 2 call Sarah back.",
                "I need you to do a few things for me:\n1. Check the emails\n2. Call Sarah back",
            ),
            (".one, the design is too busy. .2, the copy is too long.", "1. The design is too busy\n2. The copy is too long"),
            (
                "Hi Sam. I looked at the site. Number one, the header is broken. It overlaps the logo. Number two, is the footer done? I can't tell. Cheers, Dana.",
                "Hi Sam. I looked at the site.\n1. The header is broken. It overlaps the logo.\n2. Is the footer done? I can't tell.\n\nCheers, Dana.",
            ),
            ("Two steps.\nNumber one, wash it.\nNumber two, dry it.\nThat's all.", "Two steps:\n1. Wash it\n2. Dry it\n\nThat's all."),
        ] {
            assert_eq!(list(heard), meant);
        }
    }

    #[test]
    fn other_numbers_stay() {
        for heard in [
            "We went from number one to number 2 in the charts last week.",
            "Our number one priority is speed, and number 2 is cost.",
            "Number one is broken. Number 2 is fine.",
            "The difference between number one and number two is small.",
            "Number one, do the landing page.",
            "One, two, three, go.",
            "Firstly, the tests are slow. Secondly, they fail at random. Thirdly, nobody reads them.",
            "First we had soup, then a second course, and third, a cake.",
            "I have two cats. One is black. Two of my friends have dogs.",
            "She came first, he came second, and I came third.",
            "The first thing I need is a pen. The second thing is paper.",
            "Bring a pen, paper, and your badge.\nThanks!",
            "Page one, line two, word three.",
            "Give me a second, I need to check the first page.",
        ] {
            assert_eq!(list(heard), heard);
        }
    }
}
