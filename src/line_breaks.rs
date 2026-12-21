const LINE_BREAKS: [char; 5] = ['\n', '\r', '\u{b}', '\u{2028}', '\u{2029}'];

pub fn with_plain_line_breaks(text: &str) -> String {
    text.replace("\r\n", "\n").replace(LINE_BREAKS, "\n")
}

pub fn with_line_breaks_of(selection: &str, revision: &str) -> String {
    let originals = line_breaks(selection);
    let lines: Vec<&str> = revision.split('\n').collect();
    if lines.len() != originals.len() + 1 {
        return revision.to_string();
    }
    lines
        .into_iter()
        .zip(originals.into_iter().chain([""]))
        .flat_map(|(line, line_break)| [line, line_break])
        .collect()
}

fn line_breaks(text: &str) -> Vec<&str> {
    text.match_indices(LINE_BREAKS)
        .filter(|&(at, found)| !(found == "\n" && text[..at].ends_with('\r')))
        .map(|(at, found)| {
            if text[at..].starts_with("\r\n") {
                "\r\n"
            } else {
                found
            }
        })
        .collect()
}
