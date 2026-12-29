//! "I wanna go outs- inside": the recogniser finishes the word they broke off, and both stand there. Two words are rivals for one
//! place when `judge` says that the first was given up, and the sentence reads far better with either alone than with both.
//! Then the second one counts.

use crate::engine::Result;
use crate::judge::Gap;
use crate::tidy::{PAUSE, bare, begins, upper};

/// How sure `judge` has to be with nothing between the two words, with a comma, and at the end of a sentence.
const GIVEN_UP: [f32; 3] = [6.0, 2.5, 6.0];
/// How much better either has to read alone, as a natural logarithm.
const ALONE: f32 = 3.5;

/// `judge` says how sure it is that in these words the `n` before a place were given up for the `n` after it, with what stands between
/// them; `weigh` how much likelier each sentence is than the first.
pub fn rivals(line: &str, mut judge: impl FnMut(&[String], usize, usize, Gap) -> Result<f32>, mut weigh: impl FnMut(&[String]) -> Result<Vec<f32>>) -> Result<String> {
    let mut w: Vec<String> = line.split(' ').map(String::from).collect();
    // From the end, so that what comes before stays where it was. A word that just replaced one is not looked at again.
    let mut done = w.len();
    for i in (1..w.len()).rev() {
        let Some(n) = pair(&w, i).filter(|n| i + n <= done) else { continue };
        let from = (0..=i - n).rev().find(|&k| begins(&w, k)).unwrap_or(0);
        let to = (i + 1..w.len()).find(|&k| begins(&w, k)).unwrap_or(w.len());
        let gap = if begins(&w, i) {
            Gap::Stop
        } else if w[i - 1].ends_with(PAUSE) {
            Gap::Comma
        } else {
            Gap::None
        };
        let sure = judge(&w[from..to], n, i - from, gap)?;
        if sure < GIVEN_UP[gap as usize] {
            continue;
        }
        let ways = ways(&w[from..to], n, i - from);
        let fit = weigh(&ways)?;
        let both = fit[..3].iter().copied().fold(f32::MIN, f32::max);
        let new = if fit.len() > 5 && fit[5] > fit[4] { 5 } else { 4 };
        let alone = fit[3].min(fit[new]) - both;
        if alone > ALONE {
            w.splice(from..to, ways[new].split(' ').map(String::from));
            done = i - n;
        }
    }
    Ok(w.join(" "))
}

/// The sentence as it was said, in three spellings, then with only the first, and with only the second.
fn ways(w: &[String], n: usize, at: usize) -> Vec<String> {
    let stem = |s: &str| s.trim_end_matches(PAUSE).to_owned();
    let join = |parts: &[&[String]]| parts.concat().join(" ");
    let (before, after) = (&w[..at - n], &w[at + n..]);
    let stays = &w[at..at + n];
    let mut plain = w[at - n..at].to_vec();
    plain[n - 1] = stem(&plain[n - 1]);
    let with = |end: &str| {
        let mut p = plain.clone();
        p[n - 1] += end;
        p
    };
    let ended = begins(w, at);
    let mut small = stays.to_vec();
    small[0] = small[0].to_lowercase();
    let mut big = stays.to_vec();
    upper(&mut big[0]);
    let next = if ended { &small[..] } else { stays };
    let end = &stays[n - 1][stem(&stays[n - 1]).len()..];
    let first = if before.is_empty() { &big[..] } else { stays };
    let mut ways =
        vec![w.join(" "), join(&[before, &with(","), next, after]), join(&[before, &plain, next, after]), join(&[before, &with(end), after]), join(&[before, first, after])];
    if ended && !before.is_empty() {
        ways.push(join(&[before, &small, after])); // "outside. Inside." or "Michael. Jennifer."
    }
    ways
}

/// How many words before `at` the ones from `at` on may have replaced: "outside, inside", "on Thursday, on Friday".
fn pair(w: &[String], at: usize) -> Option<usize> {
    let list = |last: usize| w[last].ends_with(',') || w.get(last + 1).is_some_and(|n| matches!(bare(n).as_str(), "and" | "or"));
    // Not "Mr." and not the letters of "B. D. B."
    let title = |i: usize| w[i].ends_with('.') && !begins(w, i + 1);
    let word = |i: usize| w[i].starts_with(char::is_alphabetic) && bare(&w[i]).chars().count() > 1 && !small(&w[i]) && !number(&w[i]) && !title(i);
    let fits = |n: usize| at >= n && at + n <= w.len() && !(at > n && w[at - n - 1].ends_with(',')) && !(at + 1..at + n).any(|k| begins(w, k)) && !list(at + n - 1);
    if word(at - 1) && word(at) && bare(&w[at - 1]) != bare(&w[at]) && fits(1) {
        return Some(1);
    }
    let article = |w: &str| matches!(w, "a" | "an" | "the" | "my" | "your" | "his" | "her" | "our" | "their");
    (2..4).find(|&n| {
        fits(n) && {
            let (a, b) = (bare(&w[at - n]), bare(&w[at]));
            small(&w[at]) && (a == b || article(&a) && article(&b)) && word(at - 1) && word(at + n - 1) && bare(&w[at - 1]) != bare(&w[at + n - 1])
        }
    })
}

/// "Two, three weeks" is about how many.
fn number(w: &str) -> bool {
    let w = bare(w);
    matches!(
        w.as_str(),
        "one"
            | "two"
            | "three"
            | "four"
            | "five"
            | "six"
            | "seven"
            | "eight"
            | "nine"
            | "ten"
            | "eleven"
            | "twelve"
            | "fifteen"
            | "twenty"
            | "thirty"
            | "forty"
            | "fifty"
            | "hundred"
            | "thousand"
    )
}

/// Words that join others and are not rivals by themselves.
fn small(w: &str) -> bool {
    const SMALL: &str = " to is was are were am the a an just that of and or with for my our your his their would could should will can be this these those where how if by at from i you he she we it they there \
me him her us them in on what who which then not no yes have has had do does did but so because when than as very really like um uh oh okay ok well yeah hey hi hello please sorry thanks also even still only maybe let's here now again ";
    let w = bare(w);
    w.contains('\'') || SMALL.contains(&format!(" {w} "))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// What is typed when there is no doubt that `gone` was given up.
    fn typed(line: &str, gone: &str) -> String {
        let weigh = |ways: &[String]| Ok((0..ways.len()).map(|i| if i < 3 { 0.0 } else { 20.0 }).collect());
        rivals(line, |w, n, at, _| Ok(if w[at - n..at].join(" ") == gone { 20.0 } else { 0.0 }), weigh).unwrap()
    }

    #[test]
    fn the_second_one_counts() {
        for (heard, gone, meant) in [
            ("I wanna go outside, inside.", "outside,", "I wanna go inside."),
            ("I wanna go outside inside.", "outside", "I wanna go inside."),
            ("I wanna go. Outside. Inside.", "Outside.", "I wanna go. Inside."),
            ("Michael, Jennifer called.", "Michael,", "Jennifer called."),
            ("Is it on Thursday, on Friday?", "on Thursday,", "Is it on Friday?"),
            ("It's in the drawer, in the cupboard.", "in the drawer,", "It's in the cupboard."),
        ] {
            assert_eq!(typed(heard, gone), meant);
        }
    }

    #[test]
    fn never_asked() {
        for line in ["We need eggs, milk and bread.", "Two, three weeks.", "Is it, was it?", "Ask Mr. Lee.", "It's the B. D. B."] {
            assert_eq!(rivals(line, |w, n, at, _| panic!("{w:?} {n} {at}"), |_| unreachable!()).unwrap(), line);
        }
    }

    #[test]
    fn only_without_doubt() {
        let line = "I wanna go outside, inside.";
        assert_eq!(rivals(line, |_, _, _, _| Ok(0.0), |_| panic!("asked for nothing")).unwrap(), line);
        assert_eq!(rivals(line, |_, _, _, _| Ok(20.0), |ways| Ok(vec![0.0; ways.len()])).unwrap(), line);
    }
}
