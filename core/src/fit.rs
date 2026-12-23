//! Makes a dictation fit the place it is typed into: "I think" + "We should go." + "tomorrow" reads "I think we should go tomorrow".
//! Plain code. Where it is not clear that a sentence goes on, nothing changes but the space.

use crate::terms;

/// Nothing to see, but some apps keep them in empty fields.
const HIDDEN: [char; 4] = ['\u{200b}', '\u{200c}', '\u{feff}', '\u{fffc}'];
const MARKS: [char; 6] = ['.', ',', ';', ':', '!', '?'];

/// `before` and `after`: what is around the cursor, a line or more of it.
pub fn fit(text: &str, before: &str, after: &str) -> String {
    let before = before.trim_end_matches(HIDDEN);
    let after = after.trim_start_matches(HIDDEN);
    let line = before.rsplit('\n').next().unwrap_or("");
    // A new line, or an empty field: what is "after" may only be its hint, "Message #general".
    if text.is_empty() || line.trim().is_empty() {
        return text.into();
    }
    let mut out = text.to_owned();
    let one = !text.contains('\n');
    let last = line.trim_end().chars().last().unwrap_or(' ');
    if one && (last.is_alphanumeric() || matches!(last, ',' | ';' | '–' | '—')) {
        out = small(&out);
    }
    let rest = after.split('\n').next().unwrap_or("");
    let next = rest.trim_start().chars().next();
    if one && let Some(next) = next {
        // "tomorrow" goes on, "Tomorrow" is another sentence.
        let goes_on = next.is_lowercase() || next.is_ascii_digit() || MARKS.contains(&next);
        let single = !text.trim_end_matches('.').contains(['.', '!', '?']);
        if goes_on && out.ends_with('.') && !out.ends_with("..") && (single || MARKS.contains(&next)) {
            out.pop();
        }
        if rest.starts_with(char::is_alphanumeric) {
            out.push(' ');
        }
    }
    let first = out.chars().next().unwrap_or(' ');
    let stuck = line.ends_with(|c: char| c.is_whitespace() || matches!(c, '(' | '[' | '{' | '“' | '‘' | '/' | '@' | '#' | '-' | '_' | '$' | '='));
    // A straight quote opens when there is a space before it.
    let opens = line.ends_with(['"', '\'']) && line[..line.len() - 1].chars().last().is_none_or(char::is_whitespace);
    // No spaces between words in Chinese and Japanese.
    let wide = |c: char| ('\u{3000}'..='\u{9fff}').contains(&c) || ('\u{ff00}'..='\u{ffef}').contains(&c);
    if !stuck && !opens && !first.is_whitespace() && !MARKS.contains(&first) && !wide(first) && !wide(last) {
        out.insert(0, ' ');
    }
    out
}

/// Without the capital that only a beginning explains.
fn small(text: &str) -> String {
    let end = text.find(|c: char| !c.is_alphanumeric() && !matches!(c, '\'' | '’' | '-')).unwrap_or(text.len());
    let word = &text[..end];
    let mut rest = word.chars();
    let first = rest.next().unwrap_or(' ');
    let me = word == "I" || word.starts_with("I'") || word.starts_with("I’");
    if me || !first.is_uppercase() || rest.clone().any(char::is_uppercase) || !terms::ordinary(word) || !terms::ordinary(&word.to_lowercase()) {
        return text.into();
    }
    first.to_lowercase().chain(rest).collect::<String>() + &text[end..]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn it_reads_as_one() {
        for (before, text, after, all) in [
            ("", "Hello there.", "", "Hello there."),
            ("Hello there.", "How are you?", "", "Hello there. How are you?"),
            ("Hello there. ", "How are you?", "", "Hello there. How are you?"),
            ("I think ", "We should go.", "", "I think we should go."),
            ("I think", "We should go.", " tomorrow.", "I think we should go tomorrow."),
            ("I think ", "We should go.", "tomorrow.", "I think we should go tomorrow."),
            ("Let's meet ", "Friday.", ", if that works.", "Let's meet Friday, if that works."),
            ("Ask ", "Priya about it.", "", "Ask Priya about it."),
            ("So, ", "I'm late.", "", "So, I'm late."),
            ("First one. ", "A second one.", "Then a third.", "First one. A second one. Then a third."),
            ("Dear Maria,\n", "Thanks for the photos.", "", "Dear Maria,\nThanks for the photos."),
            ("- ", "Buy milk.", "", "- Buy milk."),
            ("She said \"", "We are done.", "", "She said \"We are done."),
            ("the button (", "The blue one.", ") is gone", "the button (The blue one.) is gone"),
            ("Subject: ", "Lunch on Friday", "", "Subject: Lunch on Friday"),
            ("Things:", "1. Milk\n2. Eggs", "", "Things: 1. Milk\n2. Eggs"),
            ("今日は", "天気がいい。", "", "今日は天気がいい。"),
            ("We use ", "NASA data.", "", "We use NASA data."),
        ] {
            assert_eq!(format!("{before}{}{after}", fit(text, before, after)), all);
        }
    }

    #[test]
    fn a_hint_in_an_empty_field_is_not_text() {
        assert_eq!(fit("Hello.", "", "message #general"), "Hello.");
        assert_eq!(fit("Hello.", "\u{feff}", "\n"), "Hello.");
    }
}
