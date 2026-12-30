const LINE_END_SPACES: [char; 2] = [' ', '\t'];
const LINE_BREAKS: [char; 5] = ['\n', '\r', '\u{b}', '\u{2028}', '\u{2029}'];

pub fn with_plain_line_breaks(text: &str) -> String {
    text.replace("\r\n", "\n").replace(LINE_BREAKS, "\n")
}

// Models also add two spaces to the end of a line, which is a line break in Markdown.
pub fn with_line_ends_of(original: &str, revision: &str) -> String {
    let originals = line_ends(original);
    let lines: Vec<&str> = revision.split('\n').collect();
    if lines.len() != originals.len() + 1 {
        return revision.to_string();
    }
    lines
        .into_iter()
        .zip(originals.into_iter().chain([""]))
        .flat_map(|(line, line_end)| [line.trim_end_matches(LINE_END_SPACES), line_end])
        .collect()
}

fn line_ends(text: &str) -> Vec<&str> {
    text.match_indices(LINE_BREAKS)
        .filter(|&(at, found)| !(found == "\n" && text[..at].ends_with('\r')))
        .map(|(at, found)| {
            let start = text[..at].trim_end_matches(LINE_END_SPACES).len();
            let is_crlf = text[at..].starts_with("\r\n");
            let end = at + if is_crlf { 2 } else { found.len() };
            &text[start..end]
        })
        .collect()
}
