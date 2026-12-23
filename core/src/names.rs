//! Names on the screen, checked by ear. The engine hears the same sound a second time, leaning hard towards those names.
//! It finds many that way, and makes some up. Others only sound a little like what it wrote. So every one of them is put into
//! the first text and the engine says how much less likely that sentence is, given the sound. A name that was said costs
//! little; one that was not costs a lot. On 570 recordings without any of the 100 names on screen, one word changed.

/// Bonus for beginning a name and for going on with one, in nats.
pub const LEAN: (f32, f32) = (4.0, 4.0);
/// A sentence with the name may be this much less likely than the one without. Rare names are always a bit unlikely.
const COST: f32 = 8.0;
/// More would make them compete with each other. The ones near the cursor come first.
pub const MOST: usize = 100;

/// `plain[at..at + count]`, counted in words, may have been `with`.
#[derive(Debug, PartialEq)]
pub struct Change {
    at: usize,
    count: usize,
    with: String,
}

pub fn words(text: &str) -> Vec<&str> {
    text.split_whitespace().collect()
}

/// What is around a name: a bracket or quote before it, and "'s" and marks after it.
pub fn parts(s: &str) -> (&str, &str, &str) {
    let inside = s.trim_start_matches(|c: char| !c.is_alphanumeric());
    let core = inside.trim_end_matches(|c: char| !c.is_alphanumeric());
    let core = ["'s", "’s"].iter().find_map(|e| core.strip_suffix(e)).unwrap_or(core);
    (&s[..s.len() - inside.len()], core, &inside[core.len()..])
}

/// Which words of `a` are the same word of `b`, for the longest row of them.
pub fn same(a: &[&str], b: &[&str]) -> Vec<Option<usize>> {
    let mut best = vec![vec![0u16; b.len() + 1]; a.len() + 1];
    for i in (0..a.len()).rev() {
        for j in (0..b.len()).rev() {
            best[i][j] = if a[i] == b[j] { best[i + 1][j + 1] + 1 } else { best[i + 1][j].max(best[i][j + 1]) };
        }
    }
    let (mut i, mut j, mut out) = (0, 0, vec![None; a.len()]);
    while i < a.len() && j < b.len() {
        if a[i] == b[j] {
            out[i] = Some(j);
            (i, j) = (i + 1, j + 1);
        } else if best[i + 1][j] >= best[i][j + 1] {
            i += 1;
        } else {
            j += 1;
        }
    }
    out
}

/// The names in `leaning` that `plain` has other words for.
pub fn find(plain: &str, leaning: &str, terms: &[&str]) -> Vec<Change> {
    let (a, mut b) = (words(plain), words(leaning));
    b.truncate(a.len() * 2 + 10);
    let pairs = same(&a, &b);
    let mut out: Vec<Change> = vec![];
    // Every stretch between two words that are in both.
    let (mut i, mut j) = (0, 0);
    for (k, pair) in pairs.iter().copied().chain([Some(b.len())]).enumerate() {
        let Some(next) = pair else { continue };
        if next > j && k - i <= 6 {
            for count in 1..=4 {
                for s in (j + 1).saturating_sub(count)..next {
                    let Some(said) = b.get(s..s + count) else { continue };
                    let said = said.join(" ");
                    let (_, core, after) = parts(&said);
                    let Some(term) = terms.iter().find(|t| t.to_lowercase() == core.to_lowercase()) else { continue };
                    // Words before and after the stretch may belong to the name too.
                    let (Some(from), to) = (i.checked_sub(j.saturating_sub(s)), k + (s + count).saturating_sub(next)) else { continue };
                    if to > a.len() || to < from {
                        continue;
                    }
                    let old = a[from..to].join(" ");
                    let (before, had, end) = parts(&old);
                    if had == *term {
                        continue;
                    }
                    let own = |s: &str| ["'s", "’s"].iter().find(|e| s.starts_with(**e)).copied();
                    let marks = if old.is_empty() { after } else { end };
                    let marks = &marks[own(marks).map_or(0, str::len)..];
                    let with = [before, term, own(after).unwrap_or(""), marks].concat();
                    let change = Change { at: from, count: to - from, with };
                    if !out.contains(&change) {
                        out.push(change);
                    }
                }
            }
        }
        (i, j) = (k + 1, next + 1);
    }
    out.truncate(24);
    out
}

/// The names that sound a little like something in `plain`: what leaning did not turn up.
pub fn alike(plain: &str, terms: &[&str]) -> Vec<Change> {
    let mut ends = vec![];
    let mut at = 0;
    for w in words(plain) {
        at += plain[at..].find(w).unwrap_or(0) + w.len();
        ends.push((at - w.len(), at));
    }
    let word = |byte: usize| ends.iter().position(|e| byte < e.1).unwrap_or(0);
    let mut out = vec![];
    for n in crate::terms::near(plain, terms) {
        let (first, last) = (word(n.from), word(n.to - 1));
        let with = [&plain[ends[first].0..n.from], terms[n.term], n.ending, &plain[n.to..ends[last].1]].concat();
        if with != words(plain)[first..=last].join(" ") {
            out.push(Change { at: first, count: last + 1 - first, with });
        }
    }
    out
}

pub fn put(plain: &str, changes: &[&Change]) -> String {
    let mut w: Vec<&str> = words(plain);
    let mut sorted = changes.to_vec();
    sorted.sort_by_key(|c| std::cmp::Reverse((c.at, c.count)));
    for c in sorted {
        w.splice(c.at..c.at + c.count, [c.with.as_str()]);
    }
    w.join(" ")
}

/// `fits`: how likely each change makes the sentence, compared with none.
pub fn choose<'a>(changes: &'a [Change], fits: &[f32]) -> Vec<&'a Change> {
    let mut order: Vec<usize> = (0..changes.len()).filter(|&i| fits[i] > -COST).collect();
    order.sort_by(|&a, &b| fits[b].total_cmp(&fits[a]));
    let mut out: Vec<&Change> = vec![];
    for c in order.into_iter().map(|i| &changes[i]) {
        let apart = |o: &&Change| c.at + c.count <= o.at && c.at != o.at || o.at + o.count <= c.at && c.at != o.at;
        if out.iter().all(apart) {
            out.push(c);
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn found(plain: &str, leaning: &str, terms: &[&str]) -> Vec<String> {
        find(plain, leaning, terms).iter().map(|c| put(plain, &[c])).collect()
    }

    #[test]
    fn a_name_goes_where_the_other_words_were() {
        assert_eq!(found("The super base project is paused.", "The Supabase project is paused.", &["Supabase"]), ["The Supabase project is paused."]);
        assert_eq!(found("Vahakin has the ball.", "Joaquín has the ball.", &["Joaquín"]), ["Joaquín has the ball."]);
        assert_eq!(found("It was (Ashling's) car.", "It was Aisling's car.", &["Aisling"]), ["It was (Aisling's) car."]);
        assert_eq!(found("Is that Shivon?", "Is that Siobhán.", &["Siobhán"]), ["Is that Siobhán?"], "their marks, not the second hearing's");
        assert_eq!(found("Look at grok bought now.", "Look at Grok Bot now.", &["Grok", "Grok Bot"]).last().unwrap(), "Look at Grok Bot now.");
    }

    #[test]
    fn other_differences_are_ignored() {
        assert!(found("Can't you manage it?", "Could you manage it?", &["Raymond"]).is_empty());
        assert!(found("Ask Priya.", "Ask Priya.", &["Priya"]).is_empty());
        assert!(found("", "Raymond", &["Raymond"]).len() <= 1);
    }

    #[test]
    fn names_that_sound_a_little_like_it() {
        let near = |plain: &str, terms: &[&str]| alike(plain, terms).iter().map(|c| put(plain, &[c])).collect::<Vec<_>>();
        assert_eq!(near("New clients for Bank Columbia, in case.", &["Bancolombia"]), ["New clients for Bancolombia, in case."]);
        assert_eq!(near("That is (Neci's) plan.", &["Nequi"]), ["That is (Nequi's) plan."]);
        assert!(near("Nothing of the kind.", &["Prysmian"]).is_empty());
    }

    #[test]
    fn only_what_fits_the_sound() {
        let c = find("We met four men and Jon.", "Metformin and John.", &["Metformin", "John"]);
        let fits: Vec<f32> = c.iter().map(|c| if c.with.starts_with("John") { -3.0 } else { -23.0 }).collect();
        assert_eq!(put("We met four men and Jon.", &choose(&c, &fits)), "We met four men and John.");
    }
}
