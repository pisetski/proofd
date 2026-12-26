use super::cli_resolver::path_for_child;
use std::path::Path;
use std::process::{Command, Output, Stdio};

// opencode 2 rejects --pure and --dir. Without --standalone it ignores the config proofd passes,
// and its session commands leave a server running.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum OpencodeVersion {
    One,
    TwoOrLater,
}

impl OpencodeVersion {
    pub(super) fn command_to_ask(opencode: &Path, cwd: &Path) -> Command {
        let mut command = Command::new(opencode);
        command
            .arg("--version")
            .env("PATH", path_for_child(opencode))
            .current_dir(cwd)
            .stdin(Stdio::null());
        command
    }

    pub(super) fn from_answer(answer: std::io::Result<Output>) -> Self {
        answer.map_or(Self::TwoOrLater, |output| {
            Self::parse(&String::from_utf8_lossy(&output.stdout))
        })
    }

    // 1.x prints "1.19.6", 2.x prints "opencode v2.4.5".
    fn parse(version: &str) -> Self {
        let number = version.trim().trim_start_matches("opencode v");
        match number.split('.').next().and_then(|n| n.parse::<u32>().ok()) {
            Some(0 | 1) => Self::One,
            _ => Self::TwoOrLater,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_known_old_version_counts_as_one() {
        for (printed, version) in [
            ("1.19.6\n", OpencodeVersion::One),
            ("0.15.0\n", OpencodeVersion::One),
            ("opencode v2.4.5\n", OpencodeVersion::TwoOrLater),
            ("2.0.0\n", OpencodeVersion::TwoOrLater),
            ("opencode v10.1.0\n", OpencodeVersion::TwoOrLater),
            ("", OpencodeVersion::TwoOrLater),
        ] {
            assert_eq!(OpencodeVersion::parse(printed), version, "{printed:?}");
        }
    }
}
