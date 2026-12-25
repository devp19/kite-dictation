//! Words the recogniser confuses because they sound the same: "High, Priya" for "Hi, Priya". Code writes the sentence down with
//! each of them, and the model says which one people write. It can change nothing else, and has to be far surer than the recogniser was.

use crate::engine::Result;
use crate::tidy::{PAUSE, bare, begins, upper};

/// How much likelier another word has to be, as a natural logarithm.
const SURE: f32 = 4.0;
/// The same for "they're": nobody says it that way by mistake.
const SURE_SHORT: f32 = 6.0;

const ALIKE: &str = "hi high|their there they're|your you're|its it's|too to two|here hear|by buy bye|right write|know no|knew new|weather whether|then than|\
week weak|meet meat|male mail|sale sail|piece peace|break brake|wait weight|whole hole|our hour|passed past|lose loose|affect effect|accept except|quite quiet|\
principal principle|cell sell|site sight cite|plain plane|pair pear|road rode|role roll|some sum|son sun|steal steel|threw through|waste waist|whose who's|\
aloud allowed|board bored|coarse course|fair fare|great grate|main mane|missed mist|morning mourning|seen scene|stairs stares|docks docs|cellar seller|\
compliment complement|red read|deer dear|due dew|cash cache|queue cue|route root|cereal serial|counsel council|desert dessert|fourth forth|guest guessed|heel heal|\
lesson lessen|loan lone|patience patients|raise rays|stationary stationery|straight strait|sweet suite|altar alter|find fined|need knead|scent sent cent|steak stake|\
myself my-cell my-self";

/// `weigh` says which way to write a sentence is the likeliest, and how much likelier it is than the first.
pub fn alike(line: &str, mut weigh: impl FnMut(&[String]) -> Result<(usize, f32)>) -> Result<String> {
    let mut w: Vec<String> = line.split(' ').map(String::from).collect();
    let mut at = 0;
    while at < w.len() {
        let Some((to, others)) = others(&w, at) else {
            at += 1;
            continue;
        };
        let from = (0..=at).rev().find(|&i| begins(&w, i)).unwrap_or(0);
        // "High." says nothing by itself.
        let end = (to.max(from + 3)..w.len()).find(|&i| begins(&w, i)).unwrap_or(w.len());
        let mut ways = vec![w[from..end].join(" ")];
        ways.extend(others.iter().map(|o| [&w[from..at], o, &w[to..end]].concat().join(" ")));
        let (best, sure) = weigh(&ways)?;
        let short = best > 0 && others[best - 1].iter().any(|w| w.contains('\''));
        let new = if best > 0 && sure > if short { SURE_SHORT } else { SURE } { others[best - 1].clone() } else { w[at..to].to_vec() };
        let next = at + new.len();
        w.splice(at..to, new);
        at = next;
    }
    Ok(w.join(" "))
}

/// What else the word at `at` could have been, and where it ends.
fn others(w: &[String], at: usize) -> Option<(usize, Vec<Vec<String>>)> {
    let capital = w[at].starts_with(char::is_uppercase);
    if capital && !begins(w, at) || bare(&w[at]) == "to" {
        return None; // a name, or in every sentence and nearly always right
    }
    // "my-cell" is two words.
    let is = |p: &str| p.split('-').enumerate().all(|(i, p)| w.get(at + i).is_some_and(|w| bare(w) == p));
    let set = ALIKE.split('|').find(|set| set.split(' ').any(is))?;
    let said = set.split(' ').find(|p| is(p))?;
    let to = at + said.split('-').count();
    let end = &w[to - 1][w[to - 1].trim_end_matches(PAUSE).len()..];
    let others = set.split(' ').filter(|&p| p != said).map(|p| {
        let mut new: Vec<String> = p.split('-').map(String::from).collect();
        if capital {
            upper(&mut new[0]);
        }
        *new.last_mut().unwrap() += end;
        new
    });
    Some((to, others.collect()))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Everything the model gets to weigh when it says no to everything, and what it leads to when it says yes to `want`.
    fn read(line: &str, want: &str, sure: f32) -> (Vec<String>, String) {
        let mut seen = vec![];
        let out = alike(line, |ways| {
            seen.extend(ways[1..].to_vec());
            Ok(ways.iter().position(|w| w == want).filter(|&i| i > 0).map_or((0, 0.0), |i| (i, sure)))
        });
        (seen, out.unwrap())
    }

    #[test]
    fn words_that_sound_the_same() {
        let (seen, out) = read("High, Maya. I'm here.", "Hi, Maya. I'm here.", SURE + 1.0);
        assert_eq!(out, "Hi, Maya. I'm here.");
        assert_eq!(seen, ["Hi, Maya. I'm here.", "I'm hear."]);
        assert_eq!(read("High, Maya. I'm here.", "Hi, Maya. I'm here.", SURE - 1.0).1, "High, Maya. I'm here."); // not sure enough
        assert_eq!(read("Send it to my cell, please.", "Send it to myself, please.", 9.0).1, "Send it to myself, please.");
        assert_eq!(read("I wrote it, myself.", "I wrote it, my cell.", 9.0).1, "I wrote it, my cell.");
    }

    #[test]
    fn names_are_not_questioned() {
        assert!(read("Ask Red about the Docks to be sure.", "", 9.0).0.is_empty());
    }
}
