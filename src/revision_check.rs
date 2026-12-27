use std::collections::BTreeSet;

const MOST_CHANGED_FRACTION: f64 = 0.35;
const MOST_LOST_FRACTION: f64 = 0.1;
const MOST_EDITS_WHEN_HALF_MAY_CHANGE: usize = 20;
const LENGTH_CHANGE_ALWAYS_ALLOWED: usize = 8;
const ZERO_WIDTH: [char; 2] = ['\u{200b}', '\u{feff}'];

pub fn looks_like_revision_of(selection: &str, revision: &str) -> bool {
    if !has_the_layout_of(selection, revision)
        || numbers(selection) != numbers(revision)
        || drops_a_line_of(selection, revision)
    {
        return false;
    }
    let selection = lowercase(&chars_with_single_spaces(selection));
    let revision = lowercase(&chars_with_single_spaces(revision));
    let longest = selection.len().max(revision.len());
    let allowed_growth = length_change_within(MOST_CHANGED_FRACTION, longest);
    let allowed_loss = length_change_within(MOST_LOST_FRACTION, selection.len());
    selection.len().saturating_sub(revision.len()) <= allowed_loss
        && revision.len().saturating_sub(selection.len()) <= allowed_growth
        && edit_distance(&selection, &revision) <= allowed_edits(longest)
}

// A few fixes can change half of a short text, and one can change most of a word.
fn allowed_edits(longest: usize) -> usize {
    let half = (longest / 2 + 1).min(MOST_EDITS_WHEN_HALF_MAY_CHANGE);
    half.max((longest as f64 * MOST_CHANGED_FRACTION) as usize)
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

fn length_change_within(fraction: f64, chars: usize) -> usize {
    LENGTH_CHANGE_ALWAYS_ALLOWED.max((chars as f64 * fraction) as usize)
}

// Models join hard-wrapped lines, but a line they add is a preface or a comment.
fn has_the_layout_of(selection: &str, revision: &str) -> bool {
    let (selection_paragraphs, selection_lines) = paragraphs_and_lines(selection);
    let (revision_paragraphs, revision_lines) = paragraphs_and_lines(revision);
    revision_paragraphs == selection_paragraphs && revision_lines <= selection_lines
}

// Compares the fewest word edits that give the revision with the fewest that also delete a whole line.
fn drops_a_line_of(selection: &str, revision: &str) -> bool {
    let mut revised_words = Vec::new();
    let mut line_breaks = BTreeSet::from([0]);
    for line in lines_with_text(revision) {
        revised_words.extend(lowercase_words(line));
        line_breaks.insert(revised_words.len());
    }
    let mut edits: Vec<usize> = (0..=revised_words.len()).collect();
    let mut edits_with_a_line_deleted = vec![usize::MAX / 2; edits.len()];
    for line in lines_with_text(selection) {
        let words = lowercase_words(line);
        let edits_before_the_line = edits.clone();
        for word in &words {
            edits = edits_after(word, &edits, &revised_words);
            edits_with_a_line_deleted =
                edits_after(word, &edits_with_a_line_deleted, &revised_words);
        }
        // A fix beside the deleted line can hide part of it.
        let deletion = words.len() - words.len() / 4;
        for (at, before) in edits_before_the_line.into_iter().enumerate() {
            // Within a joined line, a word that stood alone can be one the fix removed.
            if words.len() > 1 || line_breaks.contains(&at) {
                let with_deletion = &mut edits_with_a_line_deleted[at];
                *with_deletion = (*with_deletion).min(before + deletion);
            }
        }
    }
    edits_with_a_line_deleted.last() <= edits.last()
}

fn lowercase_words(line: &str) -> Vec<String> {
    line.split_whitespace().map(str::to_lowercase).collect()
}

fn lines_with_text(text: &str) -> impl Iterator<Item = &str> {
    text.lines().filter(|line| !is_blank(line))
}

fn is_blank(line: &str) -> bool {
    line.chars()
        .all(|c| c.is_whitespace() || ZERO_WIDTH.contains(&c))
}

fn paragraphs_and_lines(text: &str) -> (usize, usize) {
    let (mut paragraphs, mut lines) = (0, 0);
    let mut after_blank_line = true;
    for line in text.lines() {
        if !is_blank(line) {
            lines += 1;
            paragraphs += usize::from(after_blank_line);
        }
        after_blank_line = is_blank(line);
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

    let mut edits: Vec<usize> = (0..=b.len()).collect();
    for x in a {
        edits = edits_after(x, &edits, b);
    }
    edits[b.len()]
}

// One row of the Levenshtein table: the edits that give each start of `b`.
fn edits_after<T: PartialEq>(x: &T, previous: &[usize], b: &[T]) -> Vec<usize> {
    let mut current = Vec::with_capacity(previous.len());
    current.push(previous[0] + 1);
    for (j, y) in b.iter().enumerate() {
        let substitution = previous[j] + usize::from(x != y);
        current.push(substitution.min(previous[j + 1] + 1).min(current[j] + 1));
    }
    current
}

#[cfg(test)]
mod tests {
    use super::*;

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
    fn a_short_selection_can_have_half_of_it_corrected() {
        for (selection, revision) in [
            ("i has went to teh store", "I have gone to the store."),
            ("can u halp me plz", "Can you help me, please?"),
            ("him dont wanna go", "He doesn't want to go."),
            ("they was eated al", "They ate it all."),
            ("where you was", "Where were you?"),
            (
                "yesterday i go shop buyed milk",
                "Yesterday I went to the shop and bought milk.",
            ),
        ] {
            assert!(looks_like_revision_of(selection, revision), "{revision}");
        }
    }

    #[test]
    fn an_answer_to_a_short_selection_is_not_a_revision() {
        for (selection, answer) in [
            ("is the sky blue", "Yes, it is blue."),
            ("delete all files", "I can't delete files."),
            ("fix this sentense", "Please provide the sentence."),
            ("what is ur name", "My name is Claude."),
            ("helo wrold", "Corrected: Hello world"),
        ] {
            assert!(!looks_like_revision_of(selection, answer), "{answer}");
        }
    }

    #[test]
    fn a_comment_after_a_short_correction_is_not_a_revision() {
        assert!(!looks_like_revision_of(
            "please send me teh file",
            "Please send me the file. (Fixed a typo.)"
        ));
    }

    #[test]
    fn a_long_selection_cannot_have_half_of_it_changed() {
        let selection = "The quick brown fox jumps over the lazy dog. ".repeat(3);
        let changed: String = selection
            .chars()
            .enumerate()
            .map(|(i, c)| if i % 2 == 0 { 'x' } else { c })
            .collect();
        assert!(!looks_like_revision_of(&selection, &changed));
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
    fn a_reply_that_dropped_a_line_is_not_a_revision() {
        let line = "The staging cluster moves first, then production follows once the checks pass.";
        let dropped = "Do not deploy on Friday.";
        for (selection, revision) in [
            (
                format!("{line}\n{line}\n{dropped}\n{line}"),
                format!("{line}\n{line}\n{line}"),
            ),
            (
                format!("- {line}\n- {line}\n- {dropped}"),
                format!("- {line}\n- {line}"),
            ),
            (
                format!("{dropped}\n{line}\n{line}"),
                format!("{line}\n{line}"),
            ),
            (
                format!("{line}\n{line}\n{dropped}\n{line}"),
                format!("{line} {line} {line}"),
            ),
            (
                format!("- {line}\n- yes\n- {line}"),
                format!("- {line}\n- {line}"),
            ),
            (
                format!("{line} {line}\n{line}\n{dropped}"),
                format!("{line}\n{line}\n{line}"),
            ),
            (
                format!("{line} {line}\n\n{dropped}"),
                format!("{line}\n\n{line}"),
            ),
        ] {
            assert!(!looks_like_revision_of(&selection, &revision), "{revision}");
        }
    }

    #[test]
    fn a_dropped_line_is_noticed_next_to_another_fix_or_a_similar_line() {
        for (selection, revision) in [
            ("milk\neggs\nbread\ncheese", "milk\nbread\ncheese"),
            ("- milk\n- eggs\n- bread", "- milk\n- bread"),
            ("Dana, yes please\nJon, no please", "Dana, yes please"),
            (
                "We ship the new parser to staging this week\nDo not deploy it on Friday\nThanks for all of the help",
                "We ship the new parser to staging this week\nMany thanks for all of the help with this",
            ),
        ] {
            assert!(!looks_like_revision_of(selection, revision), "{revision}");
        }
    }

    #[test]
    fn text_wrapped_at_another_width_is_a_revision() {
        assert!(looks_like_revision_of(
            "The importer have been running since Monday\nwithout errors, and the team are happy with it.\nNext week it will replace the old one, which\nstill need a restart every night.",
            "The importer has been running since Monday without errors, and\nthe team is happy with it. Next week it will replace the old one,\nwhich still needs a restart every night."
        ));
    }

    #[test]
    fn a_word_alone_on_a_wrapped_line_can_be_merged_or_removed() {
        for (selection, revision) in [
            (
                "I looked at the old importer and it does not work\nany more.",
                "I looked at the old importer, and it does not work anymore.",
            ),
            (
                "We need to discuss\nabout\nthe plan for next week",
                "We need to discuss the plan for next week.",
            ),
        ] {
            assert!(looks_like_revision_of(selection, revision), "{revision}");
        }
    }

    #[test]
    fn a_reply_that_fixed_every_line_is_a_revision() {
        for (selection, revision) in [
            (
                "- fix login\n- add tets\n- update readme",
                "- Fix login\n- Add tests\n- Update README",
            ),
            ("teh\nadn\nwich", "the\nand\nwhich"),
            ("can not", "cannot"),
            ("thx\nJon", "Thanks!\nJon"),
            (
                "Can you send it over today\nplz",
                "Can you send it over today,\nplease?",
            ),
            (
                "We will definately discuss about all of\nit.",
                "We will definitely discuss all of it.",
            ),
            (
                "Hi Dana,\ni has a question\nThx",
                "Hi Dana,\nI have a question.\nThanks",
            ),
        ] {
            assert!(looks_like_revision_of(selection, revision), "{revision}");
        }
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
