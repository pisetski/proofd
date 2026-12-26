const MOST_CHANGED_FRACTION: f64 = 0.35;
const MOST_LOST_FRACTION: f64 = 0.1;
const EDITS_ALWAYS_ALLOWED: usize = 8;
const MOST_CHANGED_FRACTION_OF_SHORT_TEXT: f64 = 0.67;
const ZERO_WIDTH: [char; 2] = ['\u{200b}', '\u{feff}'];

pub fn looks_like_revision_of(selection: &str, revision: &str) -> bool {
    if !has_the_layout_of(selection, revision) || numbers(selection) != numbers(revision) {
        return false;
    }
    let selection = chars_with_single_spaces(selection);
    let revision = chars_with_single_spaces(revision);
    let longest = selection.len().max(revision.len());
    let allowed_edits = edits_within(MOST_CHANGED_FRACTION, longest);
    let allowed_loss = edits_within(MOST_LOST_FRACTION, selection.len());
    selection.len().saturating_sub(revision.len()) <= allowed_loss
        && revision.len().saturating_sub(selection.len()) <= allowed_edits
        && edit_distance(&selection, &revision) <= allowed_edits
        && !is_mostly_other_letters(&selection, &revision)
}

fn is_mostly_other_letters(selection: &[char], revision: &[char]) -> bool {
    let selection = lowercase(selection);
    let revision = lowercase(revision);
    let longest = selection.len().max(revision.len());
    let allowed_edits = longest as f64 * MOST_CHANGED_FRACTION_OF_SHORT_TEXT;
    if allowed_edits >= EDITS_ALWAYS_ALLOWED as f64 {
        return false; // MOST_CHANGED_FRACTION is stricter for a text this long.
    }
    edit_distance(&selection, &revision) as f64 > allowed_edits
}

fn lowercase(text: &[char]) -> Vec<char> {
    text.iter().flat_map(|c| c.to_lowercase()).collect()
}

// "1,500" is "1500", but "3,50" is not "350".
fn numbers(text: &str) -> Vec<String> {
    text.split(|c: char| !c.is_numeric() && c != ',')
        .flat_map(|run| {
            let parts: Vec<&str> = run.split(',').filter(|part| !part.is_empty()).collect();
            let commas_group_thousands = parts.iter().skip(1).all(|part| part.len() == 3);
            if commas_group_thousands {
                vec![parts.concat()]
            } else {
                parts.into_iter().map(String::from).collect()
            }
        })
        .filter(|number| !number.is_empty())
        .collect()
}

fn chars_with_single_spaces(text: &str) -> Vec<char> {
    let words: Vec<&str> = text.split_whitespace().collect();
    words.join(" ").chars().collect()
}

fn edits_within(fraction: f64, chars: usize) -> usize {
    EDITS_ALWAYS_ALLOWED.max((chars as f64 * fraction) as usize)
}

// Models join hard-wrapped lines, but a line they add is a preface or a comment.
fn has_the_layout_of(selection: &str, revision: &str) -> bool {
    let (selection_paragraphs, selection_lines) = paragraphs_and_lines(selection);
    let (revision_paragraphs, revision_lines) = paragraphs_and_lines(revision);
    revision_paragraphs == selection_paragraphs && revision_lines <= selection_lines
}

fn paragraphs_and_lines(text: &str) -> (usize, usize) {
    let (mut paragraphs, mut lines) = (0, 0);
    let mut after_blank_line = true;
    for line in text.lines() {
        let is_blank = line
            .chars()
            .all(|c| c.is_whitespace() || ZERO_WIDTH.contains(&c));
        if !is_blank {
            lines += 1;
            paragraphs += usize::from(after_blank_line);
        }
        after_blank_line = is_blank;
    }
    (paragraphs, lines)
}

fn edit_distance(a: &[char], b: &[char]) -> usize {
    let common_prefix = a.iter().zip(b).take_while(|(x, y)| x == y).count();
    let (a, b) = (&a[common_prefix..], &b[common_prefix..]);
    let common_suffix = a
        .iter()
        .rev()
        .zip(b.iter().rev())
        .take_while(|(x, y)| x == y)
        .count();
    let (a, b) = (&a[..a.len() - common_suffix], &b[..b.len() - common_suffix]);

    let mut previous: Vec<usize> = (0..=b.len()).collect();
    let mut current = vec![0; b.len() + 1];
    for (i, x) in a.iter().enumerate() {
        current[0] = i + 1;
        for (j, y) in b.iter().enumerate() {
            let substitution = previous[j] + usize::from(x != y);
            current[j + 1] = substitution.min(previous[j + 1] + 1).min(current[j] + 1);
        }
        std::mem::swap(&mut previous, &mut current);
    }
    previous[b.len()]
}

#[cfg(test)]
mod tests {
    use super::*;

    fn distance(a: &str, b: &str) -> usize {
        edit_distance(
            &a.chars().collect::<Vec<_>>(),
            &b.chars().collect::<Vec<_>>(),
        )
    }

    #[test]
    fn distance_counts_inserted_deleted_and_substituted_characters() {
        assert_eq!(distance("helo", "hello"), 1);
        assert_eq!(distance("hello", "helo"), 1);
        assert_eq!(distance("teh", "the"), 2);
        assert_eq!(distance("", "abc"), 3);
        assert_eq!(distance("same", "same"), 0);
        assert_eq!(distance("kitten", "sitting"), 3);
        assert_eq!(distance("naïve café", "naive cafe"), 2);
    }

    #[test]
    fn corrections_of_short_selections_are_revisions() {
        assert!(looks_like_revision_of("helo", "hello"));
        assert!(looks_like_revision_of("teh", "The"));
        assert!(looks_like_revision_of("i has a apple", "I have an apple."));
    }

    #[test]
    fn whitespace_around_the_selection_does_not_count_as_a_change() {
        assert!(looks_like_revision_of(
            "\n\n\n    helo\n\n\n\n\n\n\n",
            "hello"
        ));
        assert!(looks_like_revision_of(
            "helo",
            "\n\n\n\n\n\n\n\n\n\n\nhello\n"
        ));
    }

    #[test]
    fn a_refusal_is_not_a_revision_of_a_short_selection() {
        let refusal = "I'm sorry, but I can't help with that request.";
        assert!(!looks_like_revision_of("some text", refusal));
        assert!(!looks_like_revision_of("helo wrold", refusal));
    }

    #[test]
    fn a_short_reply_that_shares_little_with_the_selection_is_not_a_revision() {
        assert!(!looks_like_revision_of("yes", "I can't."));
        assert!(!looks_like_revision_of("no", "I can't"));
        assert!(!looks_like_revision_of("yes", "no"));
    }

    #[test]
    fn spelling_out_a_short_selection_is_a_revision() {
        assert!(looks_like_revision_of("i", "I"));
        assert!(looks_like_revision_of("u r", "You are"));
        assert!(looks_like_revision_of("ur", "You're"));
    }

    #[test]
    fn a_reply_with_another_number_is_not_a_revision() {
        let selection = "The invoice totl is $1,500 due May 3.";
        for changed in [
            "The invoice total is $1,900 due May 3.",
            "The invoice total is $1,500 due May 8.",
            "The invoice total is $1,500 due in May.",
            "The invoice total is $1,500 due May 3, 2026.",
        ] {
            assert!(!looks_like_revision_of(selection, changed), "{changed}");
        }
        assert!(!looks_like_revision_of(
            "It cost 3.50 yesterdy",
            "It cost 350 yesterday"
        ));
    }

    #[test]
    fn a_reply_that_merges_numbers_is_not_a_revision() {
        assert!(!looks_like_revision_of(
            "Es kostet 3,50 Euro",
            "Es kostet 350 Euro"
        ));
        assert!(!looks_like_revision_of(
            "open 10-12 dayly",
            "open 1012 daily"
        ));
        assert!(!looks_like_revision_of(
            "Pages 3,4000 and 5",
            "Pages 34000 and 5"
        ));
    }

    #[test]
    fn formatting_a_number_is_a_revision() {
        assert!(looks_like_revision_of(
            "It cost 1500 on the 3 rd.",
            "It cost 1,500 on the 3rd."
        ));
        assert!(looks_like_revision_of(
            "Pages 3,4 is missing",
            "Pages 3, 4 are missing."
        ));
        assert!(looks_like_revision_of("No.5 is broke", "No. 5 is broken"));
        assert!(looks_like_revision_of(
            "It cost 1500 not 2",
            "It cost 1,500, not 2"
        ));
        assert!(looks_like_revision_of(
            "Meet at 5.30pm tomorow",
            "Meet at 5:30 pm tomorrow"
        ));
        assert!(looks_like_revision_of(
            "Shipped in 2020.2021 was slow",
            "Shipped in 2020. 2021 was slow"
        ));
        assert!(looks_like_revision_of(
            "Moved to version 2.1",
            "Moved to version 2.1."
        ));
    }

    #[test]
    fn a_reply_that_splits_or_merges_an_amount_is_not_a_revision() {
        for (selection, changed) in [
            ("It cost 1,500", "It cost 1, 500"),
            ("It cost 150,200", "It cost 150, 200"),
            ("Read chapters 3, 500 pages", "Read chapters 3,500 pages"),
            ("It cost 1,500", "It cost 1.500"),
            ("Rooms 101, 102", "Rooms 101102"),
        ] {
            assert!(!looks_like_revision_of(selection, changed), "{changed}");
        }
    }

    #[test]
    fn a_preface_in_front_of_a_short_selection_is_not_a_revision() {
        assert!(!looks_like_revision_of(
            "helo wrold",
            "Here is the corrected text:\nHello world"
        ));
    }

    #[test]
    fn a_reply_cut_short_or_blown_up_is_not_a_revision() {
        let selection = "The quick brown fox jumps over the lazy dog. ".repeat(20);
        let truncated = &selection[..selection.len() / 10];
        assert!(!looks_like_revision_of(&selection, truncated));
        assert!(!looks_like_revision_of(truncated, &selection));
    }

    #[test]
    fn a_reply_missing_more_than_a_tenth_of_the_selection_is_not_a_revision() {
        let selection = "The quick brown fox jumps over the lazy dog. ".repeat(20);
        let missing_a_twentieth = &selection[..selection.len() * 19 / 20];
        let missing_a_seventh = &selection[..selection.len() * 6 / 7];
        assert!(looks_like_revision_of(&selection, missing_a_twentieth));
        assert!(!looks_like_revision_of(&selection, missing_a_seventh));
    }

    #[test]
    fn adding_the_words_a_sentence_lacks_is_a_revision() {
        assert!(looks_like_revision_of(
            "I going store tomorrow buy milk",
            "I am going to the store tomorrow to buy milk"
        ));
    }

    #[test]
    fn joining_hard_wrapped_lines_within_a_paragraph_is_still_a_revision() {
        assert!(looks_like_revision_of(
            "The importer have been running\nsince Monday without errors.\n \n- check teh parser\n- ask Dana",
            "The importer has been running since Monday without errors.\n\n- check the parser\n- ask Dana"
        ));
    }

    #[test]
    fn a_reply_that_added_a_line_is_not_a_revision_even_without_a_blank_line() {
        let body = "The quick brown fox jumps over the lazy dog. ".repeat(20);
        assert!(!looks_like_revision_of(
            &body,
            &format!("Here is the corrected text:\n{body}")
        ));
    }

    #[test]
    fn a_reply_that_lost_or_gained_a_paragraph_is_not_a_revision() {
        let body = "The quick brown fox jumps over the lazy dog. ".repeat(20);
        let selection = format!("{body}\n\nShip it on Friday.");
        let prefaced = format!("Here is the corrected text:\n\n{selection}");
        assert!(looks_like_revision_of(&selection, &selection));
        assert!(!looks_like_revision_of(&selection, &body));
        assert!(!looks_like_revision_of(&selection, &prefaced));
    }

    #[test]
    fn dropping_the_indentation_of_joined_lines_is_still_a_revision() {
        let selection = "The importer have run\n                since Monday\n                without errors\n                or warnings.";
        assert!(looks_like_revision_of(
            selection,
            "The importer has run since Monday without errors or warnings."
        ));
    }

    #[test]
    fn a_line_of_invisible_characters_is_blank() {
        for invisible in ["\u{200b}", "\u{feff}", " \u{200b} "] {
            assert!(looks_like_revision_of(
                &format!("First paragraf.\n{invisible}\nSecond."),
                "First paragraph.\n\nSecond."
            ));
        }
    }

    #[test]
    fn a_text_with_a_fifth_of_its_characters_wrong_is_still_a_revision_of_its_fix() {
        let fixed = "Nothing in the plan changed, except that the deadline moved to Friday. ";
        let typos: String = fixed
            .chars()
            .enumerate()
            .map(|(i, c)| if i % 5 == 0 && c != ' ' { 'x' } else { c })
            .collect();
        assert!(looks_like_revision_of(&typos.repeat(10), &fixed.repeat(10)));
    }
}
