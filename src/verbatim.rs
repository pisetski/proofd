const URL_SCHEMES: [&str; 2] = ["https://", "http://"];
const ENDS_A_URL: [char; 9] = ['<', '>', '"', '`', '|', '{', '}', '\\', '^'];
const PUNCTUATION_AFTER_A_URL: [char; 8] = ['.', ',', ';', ':', '!', '?', '\'', ']'];
const LIST_AND_QUOTE_MARKERS: &str = "-*+.)> \t0123456789";

pub fn keeps_code_and_addresses(selection: &str, revision: &str) -> bool {
    let mut copies = code_and_addresses(revision);
    code_and_addresses(selection).iter().all(|original| {
        let copy = copies.iter().position(|copy| copy == original);
        copy.map(|at| copies.swap_remove(at)).is_some()
    })
}

fn code_and_addresses(text: &str) -> Vec<String> {
    let mut found = fenced_blocks(text);
    found.extend(
        text.match_indices("http")
            .filter_map(|(at, _)| url_at(text, at)),
    );
    found.extend(
        text.match_indices('@')
            .filter_map(|(at, _)| email_address_around(text, at)),
    );
    let mut at = 0;
    while let Some(next) = text[at..].find('`') {
        at += next;
        let marks = backticks_at_start(&text[at..]);
        at += marks;
        if let Some(code) = inline_code_at(text, at, marks) {
            at += code.len() + marks;
            found.push(code.split_whitespace().collect::<Vec<_>>().join(" "));
        }
    }
    found
}

fn fenced_blocks(text: &str) -> Vec<String> {
    let mut blocks = Vec::new();
    let mut open: Option<(&str, &str, Vec<&str>)> = None;
    for line in text.lines() {
        let fence = fence_in(line);
        match (&mut open, fence) {
            (Some((marks, _, code)), Some((closing, ""))) if closing.starts_with(*marks) => {
                blocks.push(code.join("\n"));
                open = None;
            }
            // A fence without a language, before one that has it, closed a block above the text.
            (Some((marks, language, code)), Some((opening, _)))
                if !opening.starts_with(*marks) || !language.is_empty() =>
            {
                code.push(line.trim_end());
            }
            // Some people underline headings with tildes.
            (None, Some((marks, ""))) if marks.starts_with('~') => {}
            (_, Some((marks, language))) => open = Some((marks, language, Vec::new())),
            (Some((_, _, code)), None) => code.push(line.trim_end()),
            (None, None) => {}
        }
    }
    if let Some((_, language, code)) = open
        && !language.is_empty()
    {
        blocks.push(code.join("\n"));
    }
    blocks
}

fn fence_in(line: &str) -> Option<(&str, &str)> {
    let fence = line.trim_start_matches(|c| LIST_AND_QUOTE_MARKERS.contains(c));
    let mark = fence.chars().next().filter(|c| "`~".contains(*c))?;
    let language = fence.trim_start_matches(mark);
    let marks = &fence[..fence.len() - language.len()];
    (marks.len() >= 3 && !language.contains(mark)).then_some((marks, language.trim()))
}

fn backticks_at_start(text: &str) -> usize {
    text.len() - text.trim_start_matches('`').len()
}

// Some people type a backtick as an apostrophe, so one between two letters doesn't mark code.
fn inline_code_at(text: &str, start: usize, marks: usize) -> Option<&str> {
    let is_in_a_word = |before: &str, after: &str| {
        before.ends_with(is_part_of_a_word) && after.starts_with(is_part_of_a_word)
    };
    let rest = &text[start..];
    let mut end = rest.find('`')?;
    while backticks_at_start(&rest[end..]) != marks {
        end += backticks_at_start(&rest[end..]);
        end += rest[end..].find('`')?;
    }
    let (code, after) = (&rest[..end], &rest[end + marks..]);
    let after_plural = after.strip_prefix('s').unwrap_or(after);
    let is_code = code.trim() == code
        && !code.contains("\n\n")
        && !is_in_a_word(&text[..start - marks], code)
        && !is_in_a_word(code, after_plural);
    is_code.then_some(code)
}

fn is_part_of_a_word(c: char) -> bool {
    let is_chinese_japanese_or_korean = ('\u{2e80}'..='\u{d7ff}').contains(&c);
    c.is_alphanumeric() && !is_chinese_japanese_or_korean
}

fn url_at(text: &str, start: usize) -> Option<String> {
    let rest = &text[start..];
    if !URL_SCHEMES.iter().any(|scheme| rest.starts_with(scheme)) {
        return None;
    }
    let mut open_parentheses = 0;
    let end = rest.find(|c: char| {
        match c {
            '(' => open_parentheses += 1,
            ')' if open_parentheses == 0 => return true,
            ')' => open_parentheses -= 1,
            _ => {}
        }
        !(c.is_ascii_graphic() || is_part_of_a_word(c)) || ENDS_A_URL.contains(&c)
    });
    let url = rest[..end.unwrap_or(rest.len())].trim_end_matches(PUNCTUATION_AFTER_A_URL);
    Some(url.strip_suffix("'s").unwrap_or(url).to_string())
}

fn email_address_around(text: &str, at_sign: usize) -> Option<String> {
    let (before, after) = (&text[..at_sign], &text[at_sign + 1..]);
    let is_in_a_name = |c: char| is_part_of_a_word(c) || "._%+-".contains(c);
    let is_in_a_domain = |c: char| is_part_of_a_word(c) || ".-".contains(c);
    let name = &before[before.trim_end_matches(is_in_a_name).len()..];
    let name = name.rsplit("..").next()?.trim_start_matches('.');
    let domain = &after[..after.len() - after.trim_start_matches(is_in_a_domain).len()];
    let domain = without_next_sentence(domain).trim_end_matches(['.', '-']);
    let (_, top_level_domain) = domain.rsplit_once('.')?;
    let is_address = !name.is_empty() && top_level_domain.starts_with(char::is_alphabetic);
    is_address.then(|| format!("{name}@{domain}"))
}

// Some people leave out the space after a period, as in "jon@a.com.Then".
fn without_next_sentence(domain: &str) -> &str {
    let mut periods = domain.match_indices('.').map(|(at, _)| at);
    let end = periods.find(|&at| {
        domain[..at].ends_with(char::is_lowercase)
            && domain[at + 1..].starts_with(char::is_uppercase)
    });
    &domain[..end.unwrap_or(domain.len())]
}

#[cfg(test)]
mod tests {
    use super::*;

    fn assert_kept(cases: &[(&str, &str)]) {
        for (selection, revision) in cases {
            assert!(keeps_code_and_addresses(selection, revision), "{revision}");
        }
    }

    fn assert_changed(cases: &[(&str, &str)]) {
        for (selection, revision) in cases {
            assert!(!keeps_code_and_addresses(selection, revision), "{revision}");
        }
    }

    #[test]
    fn fixes_around_code_and_urls_keep_them() {
        assert_kept(&[
            ("Teh text", "The text"),
            ("Set `max_size` agian", "Set `max_size` again"),
            (
                "Run `git commit\n--amend` agian",
                "Run `git commit --amend` again",
            ),
            ("After `a_b` call `b_a`.", "Call `b_a` after `a_b`."),
            (
                "Set `max_size` and min_size.",
                "Set `max_size` and `min_size`.",
            ),
            ("See https://a.com/x agian", "See `https://a.com/x`, again."),
            (
                "[teh docs](https://a.com/x_(y))",
                "[the docs](https://a.com/x_(y))",
            ),
            (
                "See https://a.com’s docs agian",
                "See https://a.com's docs again",
            ),
            (
                "Heres it:\n```sh\nls  \n```\nIt work",
                "Here it is:\n```sh\nls\n```\nIt works",
            ),
        ]);
    }

    #[test]
    fn a_changed_or_lost_url_is_noticed() {
        assert_changed(&[
            ("At https://a.com/x_(y)_teh", "At https://a.com/x_(y)_the"),
            ("At https://a.com/teh", "At https://a.com/the"),
            ("At http://a.com/x", "At https://a.com/x"),
            (
                "At https://a.com/instal now",
                "At https://a.com/install now",
            ),
            ("At https://a.com/x agian", "At the site again"),
            (
                "At https://a.com/x or https://a.com/x",
                "At https://a.com/x",
            ),
            ("At https://a.com/my page", "At https://a.com/mypage"),
            (
                "At https://a.com/Rubik's_teh",
                "At https://a.com/Rubik's_the",
            ),
            ("At https://a.com/Müller_teh", "At https://a.com/Müller_the"),
            (
                "At https://youtu.be/abc_ now",
                "At https://youtu.be/abc now",
            ),
            ("At https://a.com/x_(teh)", "At https://a.com/x_(the)"),
            (
                "`Tis at https://a.com/x so y`all go",
                "'Tis at the site so y'all go",
            ),
        ]);
    }

    #[test]
    fn a_changed_or_lost_email_address_is_noticed() {
        assert_changed(&[
            (
                "Write to jon.smtih@example.com agian",
                "Write to jon.smith@example.com again",
            ),
            ("Write to jon@exmaple.com", "Write to jon@example.com"),
            ("Write to Jon@example.com", "Write to jon@example.com"),
            ("Write to jon@example.com agian", "Write to Jon again"),
            (
                "Write to <jon+teh@example.com>",
                "Write to <jon+the@example.com>",
            ),
            ("Write to mailto:jon@a.com", "Write to mailto:john@a.com"),
            ("Write to jn+x@example.com", "Write to jon+x@example.com"),
            ("Write to jürgn@example.com", "Write to jürgen@example.com"),
        ]);
    }

    #[test]
    fn fixes_around_an_email_address_keep_it() {
        assert_kept(&[
            ("Write to jon@a.com agian", "Write to jon@a.com again."),
            (
                "Write to jon@a.com,ann@a.com",
                "Write to jon@a.com, ann@a.com",
            ),
            ("(jon@a.com)teh", "(jon@a.com) the"),
            ("Write to jon@a.com.", "Write to jon@a.com!"),
            (
                "Write to jon@a.com.Then call",
                "Write to jon@a.com. Then call",
            ),
            ("Mail me...jon@a.com", "Mail me... jon@a.com"),
            ("Is it jon@a.com's fualt", "Is it jon@a.com's fault?"),
        ]);
    }

    #[test]
    fn an_at_sign_outside_an_email_address_can_change() {
        assert_kept(&[
            ("Meet @ noon tomorow", "Meet at noon tomorrow"),
            ("Ask @dnaa abuot it", "Ask @dana about it"),
            ("Lets meet@10.30 tomorow", "Let's meet at 10.30 tomorrow"),
            ("3 boxes@2.50 each", "3 boxes at 2.50 each"),
            ("Thanks @dana.i agree", "Thanks @dana. I agree"),
            ("3 aples @ 2 euros", "3 apples at 2 euros"),
            ("Meet me@teh cafe", "Meet me@the cafe"),
        ]);
    }

    #[test]
    fn changed_or_lost_inline_code_is_noticed() {
        assert_changed(&[
            ("Type ``a ` teh`` agian", "Type ``a ` the`` again"),
            ("Call ``x(`a`, teh)`` agian", "Call ``x(`a`, the)`` again"),
            ("Call `recieve` agian", "Call `receive` again"),
            ("Call ``recieve(`x`)`` agian", "Call ``receive(`x`)`` again"),
            ("Run `test` to test it", "Run `tests` to test it"),
            ("Run `make` agian", "Run make again"),
            ("Run `make` test agian", "Run `make test` again"),
            ("Please un `install` it", "Please `uninstall` it"),
            ("The `Widget`s are fien", "The `Widgets` are fine"),
            ("Call `foo()`x now", "Call `fo()`x now"),
            ("请运行`recieve`命令", "请运行`receive`命令"),
            ("Run `git comit\n--amend`", "Run `git commit\n--amend`"),
        ]);
    }

    #[test]
    fn a_changed_fenced_block_is_noticed() {
        assert_changed(&[
            ("```md\nteh\n```js\nx\n```", "```md\nthe\n```js\nx\n```"),
            (
                "````\n```\nx\n```\nteh\n````",
                "````\n```\nx\n```\nthe\n````",
            ),
            ("```\nteh\n```", "```\nthe\n```"),
            ("```py\nif x:\n    y()\n```", "```py\nif x:\ny()\n```"),
            ("Do:\n```\nls\n```", "Do:\nls"),
            ("````\n```\nteh\n```\n````", "````\n```\nthe\n```\n````"),
            (
                "Teh code:\n```py\ndef recieve():",
                "The code:\n```py\ndef receive():",
            ),
            (
                "- a\n  1. ```sh\n     mkae\n     ```",
                "- a\n  1. ```sh\n     make\n     ```",
            ),
            ("> ```\n> mkae\n> ```", "> ```\n> make\n> ```"),
            ("Teh code:\n~~~sh\nmkae\n~~~", "The code:\n~~~sh\nmake\n~~~"),
            ("~~~sh\n```\nteh\n~~~", "~~~sh\n```\nthe\n~~~"),
            ("```\nTitle\n~~~\nteh\n```", "```\nTitle\n~~~\nthe\n```"),
            ("~~~~sh\n~~~\nteh\n~~~~", "~~~~sh\n~~~\nthe\n~~~~"),
            ("Teh code:\n~~~sh\nmkae", "The code:\n~~~sh\nmake"),
        ]);
    }

    #[test]
    fn text_that_only_looks_like_code_or_a_url_can_change() {
        assert_kept(&[
            ("`\nteh text\n`", "`\nthe text\n`"),
            ("`a`/teh/`b`", "`a`/the/`b`"),
            ("(https://a.com/x)teh", "(https://a.com/x)the"),
            ("(https://a.com/x_(y))teh", "(https://a.com/x_(y))the"),
            ("I don`t know, it`s fine.", "I don't know, it's fine."),
            ("`Tis true, I can`t.", "'Tis true, I can't."),
            (
                "The dogs` bed adn cats` toys",
                "The dogs' bed and cats' toys",
            ),
            ("use`foo()` adn `--all` now", "use `foo()` and `--all` now"),
            ("A `mark.\n\nTeh end` here.", "A `mark.\n\nThe end` here."),
            ("``teh` cat", "``the` cat"),
            ("Type ```\nteh fence\n```", "Type ```\nthe fence\n```"),
            (
                "```ls``` lists\nteh files:\n```\nfoo\n```",
                "```ls``` lists\nthe files:\n```\nfoo\n```",
            ),
            (
                "ls\n```\nThat lists teh files.",
                "ls\n```\nThat lists the files.",
            ),
            (
                "ls\n```\nTeh text:\n```sh\nls\n```",
                "ls\n```\nThe text:\n```sh\nls\n```",
            ),
            (
                "Intro\n~~~\nTeh text\n\nUsage\n~~~",
                "Intro\n~~~\nThe text\n\nUsage\n~~~",
            ),
            (
                "~~~sh\nls\n~~~\nThat lists teh files.",
                "~~~sh\nls\n~~~\nThat lists the files.",
            ),
            ("~~~ Teh end ~~~\nBye", "~~~ The end ~~~\nBye"),
            (
                "请看https://a.com/x，然候回来",
                "请看https://a.com/x，然后回来",
            ),
            (
                "<https://a.com/x>teh \"https://a.com/y\"teh",
                "<https://a.com/x>the \"https://a.com/y\"the",
            ),
            (
                "\\href{https://a.com/x}{teh}",
                "\\href{https://a.com/x}{the}",
            ),
            ("| https://a.com/x|teh |", "| https://a.com/x|the |"),
            ("See https://a.com/x.", "See https://a.com/x!"),
        ]);
    }
}
