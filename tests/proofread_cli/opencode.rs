use crate::cli_lookup::{CLI_NEEDING_NODE_BESIDE_IT, node_stub_answering};
use crate::support::{
    FakeHome, KillProcessOnDrop, eventually, failure_pill_shown_for, has_pair, lines, send_signal,
    text, write_executable,
};
use std::os::unix::fs::symlink;
use std::process::Output;
use std::time::Duration;

const OPENCODE_1: &str = "1.19.6";

const OPENCODE_2: &str = "opencode v2.4.5";

fn opencode_stub_with_proofd_and_user_sessions(version: &str, on_run: &str) -> String {
    opencode_stub_with_session_commands(
        version,
        on_run,
        r#"printf '[{"id":"ses_proofd","directory":"%s","created":1,"updated":1,"title":"t"},{"id":"ses_user","directory":"/Users/me/project","created":1,"updated":1,"title":"t"}]' "$HOME/Library/Caches/proofd/cli-sandbox""#,
        r#"echo "$3" >> "$HOME/deleted.txt""#,
    )
}

fn opencode_stub_with_session_commands(
    version: &str,
    on_run: &str,
    on_list: &str,
    on_delete: &str,
) -> String {
    format!(
        r#"case "$1" in
--version) echo '{version}' ;;
run)
  printf '%s\n' "$@" > "$HOME/args.txt"
  printf '%s' "$OPENCODE_CONFIG_CONTENT" > "$HOME/config.json"
  env | grep '^OPENCODE_DISABLE' > "$HOME/env.txt"
  {on_run}
  ;;
session)
  printf '%s\n' "$*" >> "$HOME/session_args.txt"
  case "$2" in
  list) {on_list} ;;
  delete) {on_delete} ;;
  esac
  ;;
esac"#
    )
}

fn opencode_home(on_run: &str, extra_config: &str) -> FakeHome {
    opencode_home_with_version(OPENCODE_2, on_run, extra_config)
}

fn opencode_home_with_version(version: &str, on_run: &str, extra_config: &str) -> FakeHome {
    FakeHome::with_cli_stub(
        "opencode",
        "opencode/some-model",
        &opencode_stub_with_proofd_and_user_sessions(version, on_run),
        extra_config,
    )
}

fn wait_for_deleted_sessions(home: &FakeHome) -> Vec<String> {
    let deleted = home.path("deleted.txt");
    if !eventually(|| deleted.exists()) {
        return Vec::new();
    }
    let time_to_delete_another_by_mistake = Duration::from_millis(100);
    std::thread::sleep(time_to_delete_another_by_mistake);
    lines(deleted)
}

#[test]
fn opencode_runs_a_tool_less_agent_and_prints_its_reply() {
    let home = opencode_home(
        r#"cat > "$HOME/stdin.txt"
  echo '{"type":"step_start","sessionID":"ses_proofd","part":{"type":"step-start"}}'
  echo '{"type":"text","sessionID":"ses_proofd","part":{"type":"text","text":"This is "}}'
  echo 'not json'
  echo '{"type":"text","sessionID":"ses_proofd","part":{"type":"text","text":"a sentence."}}'
  echo '{"type":"step_finish","sessionID":"ses_proofd","part":{"type":"step-finish"}}'"#,
        "timeout_secs = 10",
    );

    let out = home.proofread("this are a sentense");

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    assert_eq!(text(&out.stdout), "This is a sentence.");

    let args = lines(home.path("args.txt"));
    assert_eq!(
        args.first().map(String::as_str),
        Some("run"),
        "args: {args:?}"
    );
    assert!(has_pair(&args, "--agent", "proofd"), "args: {args:?}");
    assert!(
        has_pair(&args, "--model", "opencode/some-model"),
        "args: {args:?}"
    );
    assert!(has_pair(&args, "--format", "json"), "args: {args:?}");
    let config: serde_json::Value =
        serde_json::from_str(&std::fs::read_to_string(home.path("config.json")).unwrap()).unwrap();
    let agent = &config["agent"]["proofd"];
    assert_eq!(agent["permission"]["*"], "deny", "config: {config}");
    let system = agent["prompt"].as_str().unwrap_or_default();
    assert!(
        system.contains("Return ONLY the corrected text."),
        "config: {config}"
    );
    assert_eq!(config["agent"]["title"]["disable"], true);
    assert_eq!(config["share"], "disabled");
    assert_eq!(config["autoupdate"], false);
    let env = lines(home.path("env.txt"));
    for unwanted in [
        "PROJECT_CONFIG",
        "CLAUDE_CODE",
        "EXTERNAL_SKILLS",
        "SHARE",
        "AUTOUPDATE",
    ] {
        let variable = format!("OPENCODE_DISABLE_{unwanted}=1");
        assert!(env.contains(&variable), "missing {variable}: {env:?}");
    }

    let stdin = std::fs::read_to_string(home.path("stdin.txt")).unwrap();
    assert_eq!(
        stdin,
        "<text_to_revise>\nthis are a sentense\n</text_to_revise>"
    );
}

const REPLY_FIXED: &str = r#"cat >/dev/null
  echo '{"type":"text","part":{"type":"text","text":"Fixed."}}'"#;

#[test]
fn opencode_2_runs_its_own_server_so_that_it_reads_the_config_with_the_locked_down_agent() {
    let home = opencode_home(REPLY_FIXED, "timeout_secs = 10");

    let out = home.proofread("fixd");

    assert_eq!(text(&out.stdout), "Fixed.", "stderr: {}", text(&out.stderr));
    let args = lines(home.path("args.txt"));
    assert!(args.contains(&"--standalone".to_string()), "args: {args:?}");
    for removed in ["--pure", "--dir"] {
        assert!(!args.contains(&removed.to_string()), "args: {args:?}");
    }
    let config: serde_json::Value =
        serde_json::from_str(&std::fs::read_to_string(home.path("config.json")).unwrap()).unwrap();
    assert_eq!(
        config["plugins"],
        serde_json::json!(["-*", "opencode.*", "-opencode.config.instruction"]),
        "no plugin of the user may see the text, and no AGENTS.md may join the prompt"
    );
    assert_eq!(wait_for_deleted_sessions(&home), ["ses_proofd"]);
    for command in lines(home.path("session_args.txt")) {
        assert!(
            command.ends_with(" --standalone"),
            "`opencode {command}` leaves a server running"
        );
    }
}

#[test]
fn opencode_1_still_gets_its_own_flags() {
    let home = opencode_home_with_version(OPENCODE_1, REPLY_FIXED, "timeout_secs = 10");

    let out = home.proofread("fixd");

    assert_eq!(text(&out.stdout), "Fixed.", "stderr: {}", text(&out.stderr));
    let args = lines(home.path("args.txt"));
    assert!(args.contains(&"--pure".to_string()), "args: {args:?}");
    assert!(
        !args.contains(&"--variant".to_string()),
        "a model without a # sets no reasoning: {args:?}"
    );
    let dir = args.iter().skip_while(|arg| *arg != "--dir").nth(1);
    assert!(
        dir.is_some_and(|dir| dir.ends_with("proofd/cli-sandbox")),
        "args: {args:?}"
    );
    let config = std::fs::read_to_string(home.path("config.json")).unwrap();
    assert!(!config.contains("plugins"), "config: {config}");
    assert_eq!(wait_for_deleted_sessions(&home), ["ses_proofd"]);
    let session_args = lines(home.path("session_args.txt"));
    for args in [&args, &session_args] {
        assert!(!args.join(" ").contains("--standalone"), "args: {args:?}");
    }
}

#[test]
fn the_part_of_an_opencode_model_after_the_hash_sets_its_reasoning() {
    for (version, expected, unexpected) in [
        (
            OPENCODE_2,
            vec![("--model", "opencode/m#none")],
            "--variant",
        ),
        (
            OPENCODE_1,
            vec![("--model", "opencode/m"), ("--variant", "none")],
            "opencode/m#none",
        ),
    ] {
        let home = FakeHome::with_cli_stub(
            "opencode",
            "opencode/m#none",
            &opencode_stub_with_proofd_and_user_sessions(version, REPLY_FIXED),
            "timeout_secs = 10",
        );

        let out = home.proofread("fixd");

        assert_eq!(text(&out.stdout), "Fixed.", "stderr: {}", text(&out.stderr));
        let args = lines(home.path("args.txt"));
        for (flag, value) in expected {
            assert!(has_pair(&args, flag, value), "{version}: {args:?}");
        }
        assert!(
            !args.contains(&unexpected.to_string()),
            "{version}: {args:?}"
        );
    }
}

#[test]
fn each_opencode_session_gets_a_title_of_its_own() {
    let home = opencode_home(REPLY_FIXED, "timeout_secs = 10");
    let title_of_a_new_session = || {
        home.proofread("fixd");
        let args = lines(home.path("args.txt"));
        let title = args.iter().skip_while(|arg| *arg != "--title").nth(1);
        title.expect("a --title").clone()
    };

    assert_ne!(title_of_a_new_session(), title_of_a_new_session());
}

#[test]
fn opencode_cleanup_spares_the_session_of_another_running_proofd() {
    for version in [OPENCODE_1, OPENCODE_2] {
        let home = FakeHome::with_cli_stub(
            "opencode",
            "opencode/m",
            &opencode_stub_with_session_commands(
                version,
                REPLY_FIXED,
                r#"mine=$(sed -n '/^--title$/{n;p;}' "$HOME/args.txt")
    session() { printf '{"id":"%s","title":"%s","created":%s,"directory":"%s"}' "$1" "$2" "$3" "$HOME/Library/Caches/proofd/cli-sandbox"; }
    now=$(date +%s)
    echo "[$(session ses_mine "$mine" "${now}000"),$(session ses_running "proofd other" "$((now - 500))000"),$(session ses_crashed "proofd old" "$((now - 700))000")]""#,
                r#"echo "$3" >> "$HOME/deleted.txt""#,
            ),
            "timeout_secs = 10",
        );

        let out = home.proofread("fixd");

        assert_eq!(text(&out.stdout), "Fixed.", "stderr: {}", text(&out.stderr));
        assert!(eventually(|| home.path("deleted.txt").exists()));
        assert!(
            eventually(|| lines(home.path("deleted.txt")).len() >= 2),
            "{version}: {:?}",
            lines(home.path("deleted.txt"))
        );
        std::thread::sleep(Duration::from_millis(100));
        assert_eq!(
            lines(home.path("deleted.txt")),
            ["ses_mine", "ses_crashed"],
            "{version}"
        );
    }
}

#[test]
fn opencode_2_stops_at_the_first_failure_in_its_json_events() {
    for event in [
        r#"{"type":"error","error":{"type":"provider.quota","message":"Connection lost.","status":429}}"#,
        r#"{"type":"retry","attempt":2,"error":{"type":"provider.network","message":"Connection lost."}}"#,
    ] {
        let home = opencode_home(
            &format!(
                r#"cat >/dev/null
  echo '{{"type":"text","part":{{"type":"text","text":"Hel"}}}}'
  echo '{event}'
  exec sleep 30"#
            ),
            "timeout_secs = 10",
        );

        let out = home.proofread("Helo.");

        assert_eq!(failure_pill_shown_for(&out), "Provider error");
        assert_eq!(text(&out.stdout), "", "{event}");
        assert_eq!(
            text(&out.stderr),
            "proofd: provider failed: opencode: Connection lost.\n"
        );
    }
}

#[test]
fn opencode_sessions_in_the_sandbox_are_deleted_after_success_failure_and_timeout() {
    let cases = [
        (
            r#"cat >/dev/null
  echo '{"type":"text","part":{"type":"text","text":"Fixed."}}'"#,
            "timeout_secs = 10",
        ),
        (
            "cat >/dev/null\n  echo 'model not found' >&2\n  exit 1",
            "timeout_secs = 10",
        ),
        // Under load, a shorter timeout can end before opencode runs and has a session to delete.
        ("exec sleep 30", "timeout_secs = 5"),
    ];

    for (on_run, config) in cases {
        let home = opencode_home(on_run, config);
        let out = home.proofread("some text");
        assert_eq!(
            wait_for_deleted_sessions(&home),
            vec!["ses_proofd".to_string()],
            "case {on_run:?}, stderr: {}",
            text(&out.stderr)
        );
    }
}

const SERVICE_LOG: &str = "Library/Logs/proofd-service.log";

fn forget_sessions_with(on_list: &str, on_delete: &str) -> (FakeHome, Output) {
    let home = FakeHome::with_cli_stub(
        "opencode",
        "opencode/some-model",
        &opencode_stub_with_session_commands(OPENCODE_2, "", on_list, on_delete),
        "",
    );
    std::fs::create_dir(home.path("sandbox")).unwrap();
    symlink(home.path("sandbox"), home.path("link-to-sandbox")).unwrap();
    let out = home
        .proofd()
        .arg("--forget-opencode-sessions")
        .arg(home.path("fake-opencode"))
        .arg(home.path("sandbox"))
        .arg("proofd 3")
        .arg("200")
        .output()
        .unwrap();
    (home, out)
}

#[test]
fn only_the_named_session_and_old_ones_in_the_sandbox_are_forgotten() {
    let list = r#"session() { printf '{"id":"%s","directory":"%s","created":%s,"updated":1%s}' "$1" "$2" "$3" "$4"; }
    echo "[$(session ses_old "$HOME/sandbox" 100 ',"title":"proofd 1"'),"
    echo "$(session ses_old_by_another_path "$HOME/link-to-sandbox" 100),"
    echo "$(session ses_just_young_enough "$HOME/sandbox" 200),"
    echo "$(session ses_running "$HOME/sandbox" 300 ',"title":"proofd 2"'),"
    echo "$(session ses_own "$HOME/sandbox" 300 ',"title":"proofd 3"'),"
    echo "$(session ses_running_untitled "$HOME/sandbox" 300),"
    echo "$(session ses_old_untitled "$HOME/sandbox" 100),"
    echo "$(session ses_of_the_user /Users/me/project 100 ',"title":"proofd 3"')]""#;

    let (home, out) = forget_sessions_with(list, r#"echo "$3" >> "$HOME/deleted.txt""#);

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    assert_eq!(
        lines(home.path("deleted.txt")),
        [
            "ses_old",
            "ses_old_by_another_path",
            "ses_own",
            "ses_old_untitled"
        ]
    );
}

#[test]
fn an_unrecognized_session_list_is_an_error_that_leaks_no_titles() {
    let list = r#"printf '[{"id":"ses_1","directory":"/x","created":"SECRET TITLE"}]'"#;

    let (_home, out) = forget_sessions_with(list, "exit 0");

    assert_eq!(out.status.code(), Some(1));
    let stderr = text(&out.stderr);
    assert!(
        stderr.contains("list opencode sessions"),
        "stderr: {stderr}"
    );
    assert!(!stderr.contains("SECRET TITLE"), "stderr: {stderr}");
}

#[test]
fn a_failed_session_delete_is_an_error_naming_the_session() {
    let list =
        r#"printf '[{"id":"ses_stuck","directory":"%s","created":1,"title":"t"}]' "$HOME/sandbox""#;

    let (_home, out) = forget_sessions_with(list, "echo 'database is locked' >&2; exit 3");

    assert_eq!(out.status.code(), Some(1));
    let stderr = text(&out.stderr);
    assert!(stderr.contains("ses_stuck"), "stderr: {stderr}");
    assert!(stderr.contains("database is locked"), "stderr: {stderr}");
}

#[test]
fn session_cleanup_of_an_npm_installed_opencode_finds_the_node_beside_it() {
    let home = FakeHome::with_config("");
    let bin = home.path("npm/bin");
    write_executable(bin.join("opencode"), CLI_NEEDING_NODE_BESIDE_IT);
    write_executable(bin.join("node"), &node_stub_answering("[]"));
    std::fs::create_dir(home.path("sandbox")).unwrap();

    let out = home
        .proofd()
        .arg("--forget-opencode-sessions")
        .arg(bin.join("opencode"))
        .arg(home.path("sandbox"))
        .arg("proofd title")
        .arg("99999999999999")
        .output()
        .unwrap();

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
}

#[test]
fn the_detached_session_cleanup_reports_its_failure_in_the_service_log() {
    let home = FakeHome::with_cli_stub(
        "opencode",
        "opencode/some-model",
        &opencode_stub_with_session_commands(
            OPENCODE_2,
            "cat >/dev/null\n  echo '{\"type\":\"text\",\"part\":{\"type\":\"text\",\"text\":\"Fixed.\"}}'",
            "echo 'not json'",
            "exit 0",
        ),
        "timeout_secs = 10",
    );
    let log = home.path(SERVICE_LOG);
    std::fs::create_dir_all(log.parent().unwrap()).unwrap();
    std::fs::write(&log, "[earlier] Service invoked\n").unwrap();

    let out = home.proofread("Fixd.");

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    assert!(
        eventually(|| std::fs::read_to_string(&log)
            .is_ok_and(|log| log.contains("list opencode sessions"))),
        "service log: {:?}",
        std::fs::read_to_string(&log)
    );
    assert!(
        std::fs::read_to_string(&log)
            .unwrap()
            .starts_with("[earlier] Service invoked\n")
    );
}

#[test]
fn host_deadline_sigterm_and_ctrl_c_sigint_stop_the_provider_and_still_delete_its_session() {
    for signal in ["TERM", "INT"] {
        stops_the_provider_and_still_deletes_its_session(signal);
    }
}

fn stops_the_provider_and_still_deletes_its_session(signal: &str) {
    let home = opencode_home(
        "echo $$ > \"$HOME/provider.pid\"\n  exec sleep 30",
        "timeout_secs = 60",
    );
    let pid_file = home.path("provider.pid");
    let read_pid = || std::fs::read_to_string(&pid_file).unwrap_or_default();

    let proofd = home.spawn_proofread("some text", &[]);
    let _proofd_guard = KillProcessOnDrop(proofd.id().to_string());
    assert!(
        eventually(|| !read_pid().trim().is_empty()),
        "provider never started"
    );
    let provider = KillProcessOnDrop(read_pid().trim().to_string());
    send_signal(&format!("-{signal}"), &proofd.id().to_string());

    let out = proofd.wait_with_output().unwrap();
    assert_eq!(out.status.code(), Some(1));
    assert_eq!(text(&out.stdout), "");
    assert!(
        text(&out.stderr).ends_with(&format!("proofd: stopped by SIG{signal}\n")),
        "stderr: {}",
        text(&out.stderr)
    );
    assert!(
        eventually(|| !send_signal("-0", &provider.0)),
        "provider {} outlived proofd",
        provider.0
    );
    assert_eq!(
        wait_for_deleted_sessions(&home),
        vec!["ses_proofd".to_string()]
    );
}

#[test]
fn opencode_1_rejected_request_fails_at_once_instead_of_retrying_until_timeout() {
    for (log_line, reason) in [
        (
            r#"timestamp=2026-11-14T15:17:58.057Z level=ERROR message="stream error" agent=proofd error.error="AI_APICallError: Free usage limit reached.""#,
            "AI_APICallError: Free usage limit reached.",
        ),
        (
            r#"level=ERROR message="stream error" code=429"#,
            r#"level=ERROR message="stream error" code=429"#,
        ),
    ] {
        let home = opencode_home_with_version(
            OPENCODE_1,
            &format!("cat >/dev/null\n  echo '{log_line}' >&2\n  exec sleep 30"),
            "timeout_secs = 20",
        );

        let out = home.proofread("some text");

        assert_eq!(text(&out.stdout), "");
        let stderr = text(&out.stderr);
        assert!(
            stderr.ends_with(&format!("opencode: {reason}\n")),
            "stderr: {stderr}"
        );
        assert_eq!(failure_pill_shown_for(&out), "Provider error");
        let args = lines(home.path("args.txt"));
        assert!(args.contains(&"--print-logs".to_string()), "args: {args:?}");
        assert!(has_pair(&args, "--log-level", "ERROR"), "args: {args:?}");
    }
}

#[test]
fn opencode_1_may_log_an_error_that_is_not_about_the_request() {
    let home = opencode_home_with_version(
        OPENCODE_1,
        &format!("echo 'level=ERROR message=\"plugin failed\"' >&2\n  {REPLY_FIXED}"),
        "timeout_secs = 10",
    );

    let out = home.proofread("fixd");

    assert_eq!(text(&out.stdout), "Fixed.", "stderr: {}", text(&out.stderr));
}

#[test]
fn opencode_failure_reports_its_stderr() {
    let home = opencode_home(
        "cat >/dev/null\n  echo 'model not found' >&2\n  exit 1",
        "timeout_secs = 10",
    );

    let out = home.proofread("some text");

    assert_eq!(failure_pill_shown_for(&out), "Provider error");
    assert_eq!(text(&out.stdout), "");
    assert!(
        text(&out.stderr).contains("model not found"),
        "stderr: {}",
        text(&out.stderr)
    );
}
