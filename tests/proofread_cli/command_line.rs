use crate::support::{
    FakeHome, KillProcessOnDrop, failure_pill_shown_for, lines, reply_of, send_signal, text,
};
use std::io::Write;
use std::process::{Command, Stdio};
use std::time::Duration;

#[test]
fn passes_input_to_provider_and_prints_only_revised_text() {
    let home = FakeHome::with_claude_stub("cat > \"$HOME/stdin.txt\"\necho 'This is a sentence.'");

    let out = home.proofread("this are a sentense");

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    assert_eq!(text(&out.stdout), "This is a sentence.");
    let received = std::fs::read_to_string(home.path("stdin.txt")).unwrap();
    assert!(
        received.contains("this are a sentense"),
        "provider never received the selection: {received:?}"
    );
}

#[test]
fn logs_go_to_stderr_not_stdout() {
    let home = FakeHome::with_claude_stub("cat >/dev/null\necho 'Fixed.'");

    let out = home.proofread_with_env("fixd", &[("RUST_LOG", "info")]);

    let stderr = text(&out.stderr);
    assert!(
        stderr.contains("proofread start (provider=claude model=haiku "),
        "stderr: {stderr}"
    );
    assert!(stderr.contains("proofread ok"), "stderr: {stderr}");
    assert!(
        !stderr.contains('\u{1b}'),
        "ANSI escapes in non-terminal stderr: {stderr:?}"
    );
    assert_eq!(text(&out.stdout), "Fixed.");
}

#[test]
fn a_provider_failure_says_how_it_ended_and_why() {
    for (ending, reason) in [
        (
            "echo 'key expired' >&2; exit 1",
            "claude exited with code 1: key expired",
        ),
        ("echo ' ' >&2; exit 1", "claude exited with code 1"),
        ("kill -KILL $$", "claude was killed by signal 9"),
    ] {
        let home = FakeHome::with_claude_stub(&format!("cat >/dev/null\n{ending}"));

        let out = home.proofread("some text");

        assert_eq!(
            text(&out.stderr),
            format!("proofd: provider failed: {reason}\n")
        );
    }
}

#[test]
fn a_cli_that_stops_before_it_read_the_text_is_reported_with_its_own_reason() {
    let home = FakeHome::with_claude_stub_and_config(
        "echo 'key expired' >&2; exit 1",
        "max_input_chars = 50000",
    );
    let more_bytes_than_a_pipe_holds = "é".repeat(50_000);

    let out = home.proofread(&more_bytes_than_a_pipe_holds);

    assert_eq!(
        text(&out.stderr),
        "proofd: provider failed: claude exited with code 1: key expired\n"
    );
}

#[test]
fn rejects_blank_input_without_calling_provider() {
    let home = FakeHome::with_claude_stub("touch \"$HOME/called\"");

    let out = home.proofread("  \n ");

    assert!(!out.status.success());
    assert_eq!(text(&out.stdout), "");
    assert!(!home.path("called").exists());
}

#[test]
fn default_stderr_stays_empty_for_editor_filters() {
    let home = FakeHome::with_claude_stub("cat >/dev/null\necho 'Fixed.'");

    let out = home.proofread("fixd");

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    assert_eq!(text(&out.stderr), "");
}

#[test]
fn unknown_argument_prints_usage_and_exits_2() {
    let out = Command::new(env!("CARGO_BIN_EXE_proofd"))
        .arg("bogus")
        .output()
        .unwrap();

    assert_eq!(out.status.code(), Some(2));
    assert!(text(&out.stderr).contains("usage: proofd"));
}

#[test]
fn without_text_or_arguments_in_a_terminal_it_prints_usage_instead_of_waiting() {
    let home = FakeHome::with_claude_stub("exit 1");

    let out = Command::new("/usr/bin/script")
        .args(["-q", "/dev/null", env!("CARGO_BIN_EXE_proofd")])
        .env("HOME", home.dir.path())
        .stdin(Stdio::null())
        .output()
        .unwrap();

    assert!(text(&out.stdout).contains("usage: proofd"), "{out:?}");
    assert_eq!(out.status.code(), Some(2));
}

#[test]
fn version_flag_prints_version() {
    let out = Command::new(env!("CARGO_BIN_EXE_proofd"))
        .arg("--version")
        .output()
        .unwrap();

    assert!(out.status.success());
    assert!(text(&out.stdout).starts_with("proofd "));
}

#[test]
fn the_selection_and_the_result_never_reach_stderr_or_world_readable_argv() {
    let marker = "kiwi4921";
    let result = format!("My PIN is {marker}.");
    for provider in ["claude", "codex", "opencode"] {
        let reply = reply_of(provider, &result);
        for (ending, succeeds) in [(format!("echo '{reply}'"), true), ("exit 1".into(), false)] {
            let home = FakeHome::with_cli_stub(
                provider,
                "m",
                &format!("printf '%s\\n' \"$@\" >> \"$HOME/args.txt\"\ncat >/dev/null\n{ending}"),
                "timeout_secs = 10",
            );

            let out =
                home.proofread_with_env(&format!("my pin is {marker}"), &[("RUST_LOG", "trace")]);

            let stderr = text(&out.stderr);
            assert_eq!(out.status.success(), succeeds, "{provider}: {stderr}");
            assert!(!stderr.contains(marker), "{provider}: {stderr}");
            let args = lines(home.path("args.txt"));
            assert!(
                !args.iter().any(|arg| arg.contains(marker)),
                "{provider}: {args:?}"
            );
        }
    }
}

#[test]
fn every_proofd_error_gets_its_own_failure_pill() {
    let missing_bin =
        FakeHome::with_config("provider = \"claude\"\nprovider_bin = \"/nonexistent/claude\"");
    let not_executable = FakeHome::with_config("");
    std::fs::write(not_executable.path("claude"), "").unwrap();
    not_executable.write_config(&format!(
        "provider = \"claude\"\nprovider_bin = \"{}\"",
        not_executable.path("claude").display()
    ));
    let unreadable_config = FakeHome::with_config("");
    std::fs::remove_file(unreadable_config.path("xdg/proofd/config.toml")).unwrap();
    std::fs::create_dir(unreadable_config.path("xdg/proofd/config.toml")).unwrap();

    let cases = [
        (
            FakeHome::with_claude_stub_and_config("sleep 5", "timeout_secs = 1"),
            "some text",
            "Timed out",
        ),
        (missing_bin, "some text", "Can't start provider"),
        (not_executable, "some text", "Can't start provider"),
        (
            FakeHome::with_config(
                "provider = \"openai-compat\"\nmodel = \"local-model\"\nbase_url = \"http://127.0.0.1:1/v1\"\ntimeout_secs = 5",
            ),
            "some text",
            "Can't reach provider",
        ),
        (
            FakeHome::with_claude_stub("cat >/dev/null\necho 'model \"x\" not found' >&2\nexit 1"),
            "some text",
            "Provider error",
        ),
        (
            FakeHome::with_config("timeout_secs = 0"),
            "some text",
            "Check proofd config",
        ),
        (unreadable_config, "some text", "Check proofd config"),
        (
            FakeHome::with_config("max_input_chars = 3"),
            "some text",
            "Selection too long",
        ),
        (
            FakeHome::with_claude_stub("touch \"$HOME/called\""),
            "  \n ",
            "No text selected",
        ),
        (
            FakeHome::with_claude_stub("cat >/dev/null\necho '   '"),
            "some text",
            "Empty response",
        ),
        (
            FakeHome::with_claude_stub("cat >/dev/null\nprintf '```\\n \\n```'"),
            "some text",
            "Empty response",
        ),
        (
            FakeHome::with_claude_stub(
                "cat >/dev/null\necho \"I'm sorry, but I can't help with that request.\"",
            ),
            "some text",
            "Unexpected reply",
        ),
        (
            FakeHome::with_claude_stub("cat >/dev/null\necho 'Hello, `let variable = 1`'"),
            "Helo, `let varible = 1`",
            "Reply altered code",
        ),
        (
            FakeHome::with_claude_stub("cat >/dev/null\necho 'Hello, see https://a.com/the'"),
            "Helo, see https://a.com/teh",
            "Reply altered code",
        ),
    ];

    for (home, input, expected) in cases {
        let out = home.proofread(input);

        let stderr = text(&out.stderr);
        assert_eq!(failure_pill_shown_for(&out), expected, "stderr: {stderr}");
        assert_eq!(text(&out.stdout), "", "{expected}, stderr: {stderr}");
    }
}

// SIGTERM only: a test run started in the background ignores SIGINT, and so does its proofd.
#[test]
fn a_signal_stops_proofd_while_it_waits_for_input() {
    let home = FakeHome::with_claude_stub("exit 1");
    let mut proofd = home
        .proofd()
        .stdin(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    let _guard = KillProcessOnDrop(proofd.id().to_string());
    let more_than_a_pipe_holds = vec![b'a'; 1024 * 1024];
    let mut input = proofd.stdin.take().unwrap();
    input.write_all(&more_than_a_pipe_holds).unwrap();

    send_signal("-TERM", &proofd.id().to_string());

    let stopped = (0..200).any(|_| {
        std::thread::sleep(Duration::from_millis(50));
        proofd.try_wait().unwrap().is_some()
    });
    assert!(stopped, "still waiting for input");
}

#[test]
fn a_reader_that_went_away_is_an_error_not_a_crash() {
    let home = FakeHome::with_claude_stub("cat >/dev/null\nsleep 0.3\necho Fixed.");
    let mut proofd = home.spawn_proofread("fixd", &[]);
    drop(proofd.stdout.take());

    let out = proofd.wait_with_output().unwrap();

    assert_eq!(out.status.code(), Some(1));
    let stderr = text(&out.stderr);
    assert!(stderr.starts_with("proofd: "), "stderr: {stderr}");
    assert_eq!(stderr.lines().count(), 1, "stderr: {stderr}");
}
