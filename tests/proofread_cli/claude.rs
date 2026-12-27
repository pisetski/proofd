use crate::support::{FakeHome, has_pair, lines, text};

// tests/real_clis.rs checks that these flags leave a real Claude Code no tools.
#[test]
fn claude_runs_without_tools_or_the_users_own_setup() {
    let home = FakeHome::with_claude_stub(
        "printf '%s\\n' \"$@\" > \"$HOME/args.txt\"\nenv > \"$HOME/env.txt\"\ncat >/dev/null\necho Fixed.",
    );

    let out = home.proofread("fixd");

    assert_eq!(text(&out.stdout), "Fixed.", "stderr: {}", text(&out.stderr));
    let args = lines(home.path("args.txt"));
    for (flag, value) in [
        ("--model", "haiku"),
        ("--tools", ""),
        ("--setting-sources", ""),
        ("--output-format", "text"),
    ] {
        assert!(has_pair(&args, flag, value), "{flag}: {args:?}");
    }
    for flag in [
        "-p",
        "--strict-mcp-config",
        "--no-session-persistence",
        "--disable-slash-commands",
        "--system-prompt",
    ] {
        assert!(args.contains(&flag.to_string()), "missing {flag}: {args:?}");
    }
    let env = lines(home.path("env.txt"));
    assert!(
        env.contains(&"CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1".to_string()),
        "env: {env:?}"
    );
}
