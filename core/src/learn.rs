//! They typed over a name Kite got wrong: next time it is known. Only a name that sounds like what stood there counts,
//! so that rewording a sentence teaches nothing.

use crate::names::{parts, same, words};
use crate::terms;

/// `typed` is what Kite typed, `now` what the field holds a little later.
pub fn learn(typed: &str, now: &str) -> Vec<String> {
    let (a, b) = (words(typed), words(now));
    if a.is_empty() || a.len() > 400 || b.len() > 2000 {
        return vec![];
    }
    let pairs = same(&a, &b);
    let kept = pairs.iter().flatten().count();
    // Most of it still stands, and in one place.
    let (first, last) = (pairs.iter().flatten().next(), pairs.iter().flatten().last());
    let spread = first.zip(last).map_or(0, |(f, l)| l - f + 1);
    if a.len() > 2 && kept * 10 < a.len() * 6 || spread > a.len() * 3 / 2 + 4 || kept == 0 {
        return vec![];
    }
    let mut out = vec![];
    let mut i = 0;
    while i < a.len() {
        if pairs[i].is_some() {
            i += 1;
            continue;
        }
        let to = (i..a.len()).find(|&k| pairs[k].is_some()).unwrap_or(a.len());
        let from = if i == 0 { None } else { pairs[i - 1].map(|p| p + 1) };
        let until = pairs.get(to).copied().flatten();
        let (from, until) = match (from, until) {
            (Some(f), Some(u)) => (f, u),
            (Some(f), None) => (f, (f + a.len() - i).min(b.len())),
            (None, Some(u)) => (u.saturating_sub(to), u),
            _ => return out,
        };
        if to - i <= 4 && (1..=3).contains(&until.saturating_sub(from)) {
            let (old, new) = (a[i..to].join(" "), b[from..until].join(" "));
            let (old, new) = (parts(&old).1, parts(&new).1);
            let name = new.split(' ').any(|w| !terms::ordinary(w)) && new.starts_with(|c: char| c.is_alphanumeric());
            if name && new.chars().count() > 2 && new.len() <= 40 && old != new && !terms::near(old, &[new]).is_empty() {
                out.push(new.to_owned());
            }
        }
        i = to;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_corrected_name_is_learned() {
        for (typed, now, name) in [
            ("Vahakin has the ball.", "Joaquín has the ball.", "Joaquín"),
            ("Ask Shivon about it.", "Hi all. Ask Siobhán about it. Thanks!", "Siobhán"),
            ("The super base project is paused.", "The Supabase project is paused.", "Supabase"),
            ("I sent it to Neci.", "I sent it to Nequi.", "Nequi"),
        ] {
            assert_eq!(learn(typed, now), [name]);
        }
    }

    #[test]
    fn rewording_is_not() {
        for (typed, now) in [
            ("I will send the report today.", "I will send the numbers today."),
            ("Ask Maria about it.", "Ask Bogdan about it."),
            ("Hello there.", ""),
            ("Hello there.", "Something else entirely, by Joaquín."),
            ("Send it today.", "Send it today. Joaquín"),
            ("The plan is good.", "The plan is good."),
        ] {
            assert!(learn(typed, now).is_empty(), "{now}: {:?}", learn(typed, now));
        }
    }
}
