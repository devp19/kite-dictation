//! What to do with selected text, and what needs no model for it.

use crate::tidy::bare;

/// "Kite, make this shorter" -> "make this shorter"
pub fn addressed(spoken: &str) -> Option<&str> {
    let s = spoken.trim_start();
    let s = s.strip_prefix("Hey ").or(s.strip_prefix("hey ")).unwrap_or(s);
    let end = s.find(|c: char| !c.is_alphabetic()).unwrap_or(s.len());
    matches!(s[..end].to_lowercase().as_str(), "kite" | "kites").then(|| s[end..].trim_start_matches([',', '.', ' ', '!'])).filter(|rest| !rest.is_empty())
}

/// What to do with the text they selected, if that is what they said: "Kite, …", or plainly about it, as in "make this shorter".
pub fn edit(spoken: &str) -> Option<&str> {
    if let Some(edit) = addressed(spoken) {
        return Some(edit);
    }
    let words: Vec<String> = spoken.split_whitespace().take(6).map(bare).collect();
    let words: Vec<&str> = words.iter().map(String::as_str).skip_while(|w| matches!(*w, "please" | "can" | "could" | "you" | "hey" | "okay" | "ok" | "just" | "now")).collect();
    let verb = matches!(
        words.first(),
        Some(
            &("make"
                | "turn"
                | "fix"
                | "translate"
                | "shorten"
                | "rewrite"
                | "rephrase"
                | "change"
                | "put"
                | "correct"
                | "simplify"
                | "expand"
                | "summarize"
                | "summarise"
                | "clean")
        )
    );
    (verb && words.iter().skip(1).take(2).any(|w| matches!(*w, "this" | "it" | "that" | "these"))).then(|| spoken.trim())
}

/// Changes that need no model: "say June instead of July", "replace car with bike" when the text has those very words,
/// and "remove the last sentence".
pub fn by_hand(change: &str, selected: &str) -> Option<String> {
    let c = change.trim().trim_end_matches(['.', '!']);
    let lower = c.to_lowercase();
    if lower.len() != c.len() {
        return None;
    }
    if let Some(which) = ["remove the ", "delete the ", "cut the ", "drop the "].iter().find_map(|v| lower.strip_prefix(v)).and_then(|w| w.strip_suffix(" sentence")) {
        let words: Vec<String> = selected.split(' ').map(String::from).collect();
        let mut starts = (1..words.len()).filter(|&i| crate::tidy::begins(&words, i));
        return match which {
            _ if selected.contains('\n') => None,
            "first" => starts.next().map(|i| words[i..].join(" ")),
            "last" => starts.next_back().map(|i| words[..i].join(" ")),
            _ => None,
        };
    }
    let after = |words: &[&str]| words.iter().find_map(|w| lower.starts_with(w).then_some(w.len()));
    let (old, new) = if let (Some(from), Some(mid)) = (after(&["say ", "use ", "write ", "put "]), lower.find(" instead of ")) {
        (&c[mid + 12..], c.get(from..mid)?)
    } else if let (Some(from), Some(mid)) = (after(&["replace "]), lower.find(" with ")) {
        (c.get(from..mid)?, &c[mid + 6..])
    } else if let (Some(from), Some(mid)) = (after(&["change the name ", "change the word ", "change "]), lower.find(" to ")) {
        (c.get(from..mid)?, &c[mid + 4..])
    } else {
        return None;
    };
    let new = ["everywhere", "please"].iter().fold(new, |n, w| n.trim_end().trim_end_matches(w).trim_end_matches([' ', ',']));
    // Swapping "I" for "he" or "a" for "the" changes the grammar around it.
    if old.len() < 3
        || new.is_empty()
        || new.contains(" and ")
        || ["the ", "all ", "it ", "this ", "she", "they", "you", "him", "her"].iter().any(|w| old.to_lowercase().starts_with(w))
    {
        return None;
    }
    let (mut out, mut rest, mut found) = (String::new(), selected, false);
    while let Some(at) = find(rest, old) {
        let (before, here) = rest.split_at(at);
        let whole = !before.ends_with(char::is_alphanumeric) && !here[old.len()..].starts_with(char::is_alphanumeric);
        out += before;
        if whole {
            let up = here.starts_with(char::is_uppercase) && old.starts_with(char::is_lowercase);
            let mut n = new.chars();
            out.extend(n.next().into_iter().flat_map(|c| if up { c.to_uppercase().collect::<Vec<_>>() } else { vec![c] }).chain(n));
            found = true;
        } else {
            out += &here[..old.len()];
        }
        rest = &here[old.len()..];
    }
    found.then(|| out + rest)
}

fn find(text: &str, word: &str) -> Option<usize> {
    text.char_indices().map(|(i, _)| i).find(|&i| text.get(i..i + word.len()).is_some_and(|t| t.eq_ignore_ascii_case(word)))
}

/// Asked to make a question nicer, the model may answer it. Worth asking again, then.
pub fn answered(change: &str, selected: &str, reply: &str) -> bool {
    let change = change.to_lowercase();
    selected.trim_end().ends_with('?') && !reply.contains(['?', '？', ';']) && !["statement", "answer", "sentence", "list", "remove", "delete"].iter().any(|w| change.contains(w))
}

/// The rewritten text without what the model wraps around it: spaces at line ends, quotes, a code fence, "Sure! Here it is:".
pub fn unwrap(reply: &str, selected: &str) -> String {
    let mut s = reply.rsplit("</think>").next().unwrap_or(reply).trim();
    if let Some((first, rest)) = s.split_once('\n').filter(|(f, _)| f.trim_end().ends_with(':') && !selected.contains(f.trim())) {
        let first = first.to_lowercase();
        if ["sure", "here", "certainly", "of course"].iter().any(|w| first.starts_with(w)) {
            s = rest.trim();
        }
    }
    if let Some(inner) = s.strip_prefix("```").and_then(|s| s.strip_suffix("```")).filter(|_| !selected.contains("```")) {
        s = inner.split_once('\n').map_or(inner, |(_, code)| code).trim();
    }
    if let Some(inner) = s.strip_prefix('"').and_then(|s| s.strip_suffix('"')).filter(|i| !i.contains('"') && !selected.starts_with('"')) {
        s = inner;
    }
    s.lines().map(str::trim_end).collect::<Vec<_>>().join("\n")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn swaps_only_the_very_words() {
        let swapped = |c, s| by_hand(c, s).unwrap_or_default();
        assert_eq!(swapped("say June instead of July", "2 July to 30 July."), "2 June to 30 June.");
        assert_eq!(swapped("replace car with bike", "Car parts for my car, not the cart."), "Bike parts for my bike, not the cart.");
        assert_eq!(swapped("change the name Holt to Baker everywhere", "Holt and Sons"), "Baker and Sons");
        assert_eq!(swapped("remove the last sentence", "We land at noon. Mr. Holt picks us up. Bye."), "We land at noon. Mr. Holt picks us up.");
        assert_eq!(by_hand("change the day to Friday", "The demo is on Tuesday."), None);
        assert_eq!(by_hand("use he instead of I", "I lost it."), None);
        assert_eq!(by_hand("change this to a list", "a, b"), None);
    }

    #[test]
    fn unwraps_only_what_was_added() {
        assert_eq!(unwrap("Sure! Here's a shorter one:\n\n\"Come at six.\"", "Please come at six."), "Come at six.");
        assert_eq!(unwrap("One.  \nTwo.", "One. Two."), "One.\nTwo.");
        assert_eq!(unwrap("```js\nlet a = 1;\n```", "let a = 1"), "let a = 1;");
        assert_eq!(unwrap("Here is the list:\n- a", "Here is the list:\na"), "Here is the list:\n- a");
    }

    #[test]
    fn a_change_to_the_selected_text_needs_no_name() {
        for yes in ["Kite, translate to French", "Make this friendlier.", "Can you make it shorter?", "Clean up this text", "Turn that into a list"] {
            assert!(edit(yes).is_some(), "{yes}");
        }
        for no in ["Fix the login bug", "Make sure you call Ana", "This is fine", "I'd change this", "Translate"] {
            assert!(edit(no).is_none(), "{no}");
        }
    }

    #[test]
    fn wake_word_only_at_the_start() {
        assert_eq!(addressed("Kite, make this shorter"), Some("make this shorter"));
        assert_eq!(addressed("hey kite fix it"), Some("fix it"));
        assert_eq!(addressed("Kites, fix it"), Some("fix it"));
        assert_eq!(addressed("tell kite hello"), None);
        assert_eq!(addressed("Kite."), None);
    }
}
