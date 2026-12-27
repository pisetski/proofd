#![cfg(unix)]

use std::io::{BufRead, BufReader, ErrorKind, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::os::unix::fs::{PermissionsExt, symlink};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Output, Stdio};
use std::sync::LazyLock;
use std::thread::JoinHandle;
use std::time::{Duration, Instant};
use tempfile::TempDir;

struct FakeHome {
    dir: TempDir,
}

impl FakeHome {
    fn with_claude_stub(script: &str) -> Self {
        Self::with_claude_stub_and_config(script, "timeout_secs = 10")
    }

    fn with_claude_stub_and_config(script: &str, extra_config: &str) -> Self {
        Self::with_cli_stub("claude", "haiku", script, extra_config)
    }

    fn with_cli_stub(provider: &str, model: &str, script: &str, extra_config: &str) -> Self {
        let home = Self::with_config("");
        let stub = home.path(&format!("fake-{provider}"));
        std::fs::write(&stub, format!("#!/bin/sh\n{script}\n")).unwrap();
        std::fs::set_permissions(&stub, std::fs::Permissions::from_mode(0o755)).unwrap();
        home.write_config(&format!(
            "provider = \"{provider}\"\nmodel = \"{model}\"\nprovider_bin = \"{}\"\n{extra_config}\n",
            stub.display()
        ));
        home
    }

    fn with_openai_server(base_url: &str) -> Self {
        Self::with_config(&format!(
            "provider = \"openai-compat\"\nmodel = \"local-model\"\nbase_url = \"{base_url}\"\ntimeout_secs = 10"
        ))
    }

    fn with_config(config: &str) -> Self {
        let home = Self {
            dir: tempfile::tempdir().unwrap(),
        };
        std::fs::create_dir_all(home.path("xdg/proofd")).unwrap();
        home.write_config(config);
        home
    }

    fn write_config(&self, config: &str) {
        std::fs::write(self.path("xdg/proofd/config.toml"), config).unwrap();
    }

    fn path(&self, rel: &str) -> PathBuf {
        self.dir.path().join(rel)
    }

    fn proofread(&self, input: &str) -> Output {
        self.proofread_with_env(input, &[])
    }

    fn proofread_with_env(&self, input: &str, env: &[(&str, &str)]) -> Output {
        self.spawn_proofread(input, env).wait_with_output().unwrap()
    }

    fn spawn_proofread(&self, input: &str, env: &[(&str, &str)]) -> Child {
        let mut child = Command::new(env!("CARGO_BIN_EXE_proofd"))
            .envs(env.iter().copied())
            .env("HOME", self.dir.path())
            .env("XDG_CONFIG_HOME", self.path("xdg"))
            .current_dir(self.dir.path())
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        let written = child.stdin.take().unwrap().write_all(input.as_bytes());
        // proofd reports a bad config without reading its input.
        if let Err(e) = written {
            assert_eq!(e.kind(), ErrorKind::BrokenPipe);
        }
        child
    }
}

fn text(bytes: &[u8]) -> String {
    String::from_utf8_lossy(bytes).into_owned()
}

fn lines(path: PathBuf) -> Vec<String> {
    std::fs::read_to_string(path)
        .unwrap()
        .lines()
        .map(String::from)
        .collect()
}

fn has_pair(args: &[String], flag: &str, value: &str) -> bool {
    args.windows(2)
        .any(|pair| pair[0] == flag && pair[1] == value)
}

struct RecordedRequest {
    head: String,
    body: String,
}

const REQUEST_DEADLINE: Duration = Duration::from_secs(5);

fn accept_within(listener: &TcpListener, deadline: Duration) -> TcpStream {
    listener.set_nonblocking(true).unwrap();
    let started = Instant::now();
    loop {
        match listener.accept() {
            Ok((stream, _)) => {
                stream.set_nonblocking(false).unwrap();
                stream.set_read_timeout(Some(deadline)).unwrap();
                return stream;
            }
            Err(e) if e.kind() != ErrorKind::WouldBlock => panic!("accept: {e}"),
            Err(_) if started.elapsed() > deadline => {
                panic!("proofd sent no request within {deadline:?}")
            }
            Err(_) => std::thread::sleep(Duration::from_millis(5)),
        }
    }
}

fn serve_one_request(status: &str, body: &str) -> (String, JoinHandle<RecordedRequest>) {
    let (base_url, server) = serve_requests([(status, body)]);
    let only_request = std::thread::spawn(move || {
        let [request] = server.join().unwrap();
        request
    });
    (base_url, only_request)
}

fn serve_requests<const N: usize>(
    replies: [(&str, &str); N],
) -> (String, JoinHandle<[RecordedRequest; N]>) {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let base_url = format!("http://{}/v1", listener.local_addr().unwrap());
    let responses = replies.map(|(status, body)| {
        format!(
            "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
            body.len()
        )
    });
    let handle = std::thread::spawn(move || {
        responses.map(|response| {
            let mut stream = accept_within(&listener, REQUEST_DEADLINE);
            let mut reader = BufReader::new(stream.try_clone().unwrap());
            let mut head = String::new();
            loop {
                let mut line = String::new();
                reader.read_line(&mut line).unwrap();
                if line.trim().is_empty() {
                    break;
                }
                head.push_str(&line);
            }
            let content_length = head
                .lines()
                .find_map(|line| {
                    let (name, value) = line.split_once(':')?;
                    name.eq_ignore_ascii_case("content-length")
                        .then(|| value.trim().parse::<usize>().unwrap())
                })
                .unwrap_or(0);
            let mut body = vec![0; content_length];
            reader.read_exact(&mut body).unwrap();
            stream.write_all(response.as_bytes()).unwrap();
            RecordedRequest {
                head,
                body: String::from_utf8(body).unwrap(),
            }
        })
    });
    (base_url, handle)
}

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
    assert!(stderr.contains("proofread start"), "stderr: {stderr}");
    assert!(stderr.contains("proofread ok"), "stderr: {stderr}");
    assert!(
        !stderr.contains('\u{1b}'),
        "ANSI escapes in non-terminal stderr: {stderr:?}"
    );
    assert_eq!(text(&out.stdout), "Fixed.");
}

#[test]
fn provider_failure_exits_nonzero_with_empty_stdout() {
    let home = FakeHome::with_claude_stub("cat >/dev/null\necho 'key expired' >&2\nexit 1");

    let out = home.proofread("some text");

    assert_eq!(failure_pill_shown_for(&out), "Provider error");
    assert_eq!(text(&out.stdout), "", "nothing may be pasted on failure");
    assert!(
        text(&out.stderr).contains("key expired"),
        "provider error must reach stderr for the service log: {}",
        text(&out.stderr)
    );
}

#[test]
fn empty_output_from_provider_is_an_error() {
    let home = FakeHome::with_claude_stub("cat >/dev/null\necho '   '");

    let out = home.proofread("some text");

    assert!(!out.status.success());
    assert_eq!(text(&out.stdout), "");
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
fn version_flag_prints_version() {
    let out = Command::new(env!("CARGO_BIN_EXE_proofd"))
        .arg("--version")
        .output()
        .unwrap();

    assert!(out.status.success());
    assert!(text(&out.stdout).starts_with("proofd "));
}

#[test]
fn config_error_is_reported_once_in_plain_words() {
    let out = FakeHome::with_config("timeout_secs = 0").proofread("some text");

    assert_eq!(failure_pill_shown_for(&out), "Check proofd config");
    let stderr = text(&out.stderr);
    assert!(
        stderr.starts_with("proofd: invalid config at "),
        "stderr: {stderr}"
    );
    assert_eq!(stderr.lines().count(), 1, "stderr: {stderr}");
}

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
    let path = home.path("deleted.txt");
    for _ in 0..100 {
        if path.exists() {
            std::thread::sleep(Duration::from_millis(100));
            return lines(path);
        }
        std::thread::sleep(Duration::from_millis(50));
    }
    Vec::new()
}

#[test]
fn opencode_runs_a_tool_less_agent_and_prints_its_reply() {
    let home = opencode_home(
        r#"cat > "$HOME/stdin.txt"
  echo '{"type":"step_start","sessionID":"ses_proofd","part":{"type":"step-start"}}'
  echo '{"type":"text","sessionID":"ses_proofd","part":{"type":"text","text":"This is a sentence."}}'"#,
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
    let env = lines(home.path("env.txt"));
    assert!(
        env.contains(&"OPENCODE_DISABLE_PROJECT_CONFIG=1".to_string()),
        "env: {env:?}"
    );
    assert!(
        env.contains(&"OPENCODE_DISABLE_CLAUDE_CODE=1".to_string()),
        "env: {env:?}"
    );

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
  sleep 5
  echo '{{"type":"text","part":{{"type":"text","text":"Hello."}}}}'"#
            ),
            "timeout_secs = 10",
        );
        let started = Instant::now();

        let out = home.proofread("Helo.");

        assert!(started.elapsed() < Duration::from_secs(4), "{event}");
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
        ("sleep 5", "timeout_secs = 3"),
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

fn eventually(condition: impl Fn() -> bool) -> bool {
    (0..100).any(|_| {
        std::thread::sleep(Duration::from_millis(50));
        condition()
    })
}

const SERVICE_LOG: &str = "Library/Logs/proofd-service.log";

fn forget_sessions_with(on_list: &str, on_delete: &str) -> Output {
    let home = FakeHome::with_cli_stub(
        "opencode",
        "opencode/some-model",
        &opencode_stub_with_session_commands(OPENCODE_2, "", on_list, on_delete),
        "",
    );
    std::fs::create_dir(home.path("sandbox")).unwrap();
    Command::new(env!("CARGO_BIN_EXE_proofd"))
        .arg("--forget-opencode-sessions")
        .arg(home.path("fake-opencode"))
        .arg(home.path("sandbox"))
        .arg("proofd title")
        .arg("99999999999999")
        .env("HOME", home.dir.path())
        .output()
        .unwrap()
}

#[test]
fn an_unrecognized_session_list_is_an_error_that_leaks_no_titles() {
    let list = r#"printf '[{"id":"ses_1","directory":"/x","created":"SECRET TITLE"}]'"#;

    let out = forget_sessions_with(list, "exit 0");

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

    let out = forget_sessions_with(list, "echo 'database is locked' >&2; exit 3");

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

    let out = Command::new(env!("CARGO_BIN_EXE_proofd"))
        .arg("--forget-opencode-sessions")
        .arg(bin.join("opencode"))
        .arg(home.path("sandbox"))
        .arg("proofd title")
        .arg("99999999999999")
        .env("HOME", home.dir.path())
        .env("PATH", GUI_APP_PATH)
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

fn send_signal(signal: &str, pid: &str) -> bool {
    Command::new("kill")
        .args([signal, pid])
        .stderr(Stdio::null())
        .status()
        .unwrap()
        .success()
}

struct KillProcessOnDrop(String);

impl Drop for KillProcessOnDrop {
    fn drop(&mut self) {
        send_signal("-KILL", &self.0);
    }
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
    let home = opencode_home_with_version(
        OPENCODE_1,
        r#"cat >/dev/null
  echo 'timestamp=2026-11-14T15:17:58.057Z level=ERROR message="stream error" agent=proofd error.error="AI_APICallError: Free usage limit reached."' >&2
  exec sleep 30"#,
        "timeout_secs = 20",
    );

    let started = Instant::now();
    let out = home.proofread("some text");

    assert!(
        started.elapsed() < Duration::from_secs(5),
        "waited {:?} for the timeout",
        started.elapsed()
    );
    assert_eq!(text(&out.stdout), "");
    let stderr = text(&out.stderr);
    assert!(
        stderr.ends_with("opencode: AI_APICallError: Free usage limit reached.\n"),
        "stderr: {stderr}"
    );
    assert_eq!(failure_pill_shown_for(&out), "Provider error");
    let args = lines(home.path("args.txt"));
    assert!(args.contains(&"--print-logs".to_string()), "args: {args:?}");
    assert!(has_pair(&args, "--log-level", "ERROR"), "args: {args:?}");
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

const GUI_APP_PATH: &str = "/usr/bin:/bin:/usr/sbin:/sbin";

fn codex_home(on_run: &str, extra_config: &str) -> FakeHome {
    FakeHome::with_cli_stub("codex", "gpt-x", on_run, extra_config)
}

const RECORD_CODEX_CALL: &str = r#"printf '%s\n' "$@" > "$HOME/args.txt"
cat > "$HOME/stdin.txt"
for arg in "$@"; do
  case "$arg" in model_catalog_json=*)
    catalog="${arg#model_catalog_json=\"}"
    catalog="${catalog%\"}"
    printf '%s' "$catalog" > "$HOME/catalog-path.txt"
    cp "$catalog" "$HOME/catalog.json" ;;
  esac
done"#;

#[test]
fn codex_gets_the_text_on_stdin_and_only_its_reply_is_printed() {
    let home = codex_home(
        &format!(
            r#"{RECORD_CODEX_CALL}
echo '{{"type":"thread.started","thread_id":"1"}}'
echo '{{"type":"item.completed","item":{{"type":"reasoning","text":"Fix a typo"}}}}'
echo '{{"type":"item.completed","item":{{"type":"error","message":"a warning"}}}}'
echo '{{"type":"item.completed","item":{{"type":"agent_message","text":"This is a sentence."}}}}'
echo '{{"type":"item.completed","item":{{"type":"reasoning","text":"Done"}}}}'
echo '{{"type":"turn.completed","usage":{{"input_tokens":47}}}}'"#
        ),
        "timeout_secs = 10",
    );

    let out = home.proofread("This is an sentence.");

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    assert_eq!(text(&out.stdout), "This is a sentence.");
    let stdin = std::fs::read_to_string(home.path("stdin.txt")).unwrap();
    assert!(stdin.contains("This is an sentence."), "stdin: {stdin}");
    let args = lines(home.path("args.txt"));
    assert!(!args.iter().any(|arg| arg.contains("This is an sentence")));
}

// What a real codex sends was captured with a stand-in server: these settings leave it no tools.
#[test]
fn codex_runs_without_tools_or_the_users_own_setup() {
    let home = codex_home(
        &format!(
            r#"{RECORD_CODEX_CALL}
echo '{{"type":"item.completed","item":{{"type":"agent_message","text":"Fixed."}}}}'"#
        ),
        "timeout_secs = 10",
    );

    let out = home.proofread("Fixd.");

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    let args = lines(home.path("args.txt"));
    assert_eq!(args[0], "exec");
    assert_eq!(args.last().unwrap(), "-");
    for flag in [
        "--ephemeral",
        "--ignore-user-config",
        "--ignore-rules",
        "--strict-config",
        "--skip-git-repo-check",
        "--json",
    ] {
        assert!(args.contains(&flag.to_string()), "missing {flag}: {args:?}");
    }
    assert!(has_pair(&args, "--sandbox", "read-only"), "{args:?}");
    assert!(has_pair(&args, "--model", "gpt-x"), "{args:?}");
    for feature in [
        "shell_tool",
        "unified_exec",
        "apps",
        "plugins",
        "multi_agent",
        "image_generation",
        "hooks",
        "goals",
        "tool_suggest",
        "view_image",
        "shell_snapshot",
    ] {
        assert!(has_pair(&args, "--disable", feature), "{feature}: {args:?}");
    }
    for setting in [
        "web_search=\"disabled\"",
        "tools.experimental_request_user_input.enabled=false",
        "agents.enabled=false",
        "skills.include_instructions=false",
        "skills.bundled.enabled=false",
        "project_doc_max_bytes=0",
        "include_environment_context=false",
        "include_permissions_instructions=false",
        "include_collaboration_mode_instructions=false",
        "model_reasoning_effort=\"low\"",
    ] {
        assert!(has_pair(&args, "-c", setting), "{setting}: {args:?}");
    }

    let catalog: serde_json::Value =
        serde_json::from_str(&std::fs::read_to_string(home.path("catalog.json")).unwrap()).unwrap();
    let model = &catalog["models"][0];
    assert_eq!(model["slug"], "gpt-x");
    assert_eq!(model["tool_mode"], "direct");
    assert_eq!(model["shell_type"], "disabled");
    assert_eq!(model["apply_patch_tool_type"], serde_json::Value::Null);
    assert_eq!(model["multi_agent_version"], serde_json::Value::Null);
    assert_eq!(model["experimental_supported_tools"], serde_json::json!([]));
    assert_eq!(model["default_reasoning_summary"], "none");
    let prompt = model["base_instructions"].as_str().unwrap();
    assert!(prompt.contains("proofread"), "prompt: {prompt}");

    let catalog_path = std::fs::read_to_string(home.path("catalog-path.txt")).unwrap();
    assert!(
        !Path::new(&catalog_path).exists(),
        "{catalog_path} was left behind"
    );
}

#[test]
fn codex_stops_at_once_when_it_cannot_go_on_or_reaches_for_a_tool() {
    for (event, reason) in [
        (
            r#"{"type":"error","message":"The model is not supported"}"#,
            "The model is not supported",
        ),
        (
            r#"{"type":"turn.failed","error":{"message":"usage limit reached"}}"#,
            "usage limit reached",
        ),
        (
            r#"{"type":"error","message":"Reconnecting... 2/5 (unexpected status 401 Unauthorized: Missing bearer)"}"#,
            "401 Unauthorized",
        ),
        (
            r#"{"type":"error","message":"Reconnecting... waiting for network (Connection failed)"}"#,
            "waiting for network",
        ),
        (
            r#"{"type":"item.started","item":{"type":"command_execution","command":"ls"}}"#,
            "tried to use a tool: command_execution",
        ),
        (
            r#"{"type":"item.completed","item":{"type":"file_change","status":"completed"}}"#,
            "tried to use a tool: file_change",
        ),
    ] {
        let home = codex_home(
            &format!("cat >/dev/null\necho '{event}'\nexec sleep 8"),
            "timeout_secs = 7",
        );

        let out = home.proofread("some text");

        assert_eq!(out.status.code(), Some(86), "{event}");
        assert_eq!(text(&out.stdout), "");
        assert!(text(&out.stderr).contains(reason), "{}", text(&out.stderr));
    }
}

#[test]
fn codex_looks_for_the_login_where_the_users_config_keeps_it() {
    let setting = "cli_auth_credentials_store=\"keyring\"";
    let config = "model = \"other\"\ncli_auth_credentials_store = \"keyring\"\n";
    let reply = format!(
        r#"{RECORD_CODEX_CALL}
echo '{{"type":"item.completed","item":{{"type":"agent_message","text":"Fixed."}}}}'"#
    );
    for (config_dir, env) in [(".codex", None), ("moved", Some("CODEX_HOME"))] {
        let home = codex_home(&reply, "timeout_secs = 10");
        std::fs::create_dir(home.path(config_dir)).unwrap();
        std::fs::write(home.path(config_dir).join("config.toml"), config).unwrap();
        let moved = home.path(config_dir).display().to_string();
        let env: Vec<(&str, &str)> = env.map(|name| (name, moved.as_str())).into_iter().collect();

        let out = home.proofread_with_env("Fixd.", &env);

        assert!(out.status.success(), "stderr: {}", text(&out.stderr));
        let args = lines(home.path("args.txt"));
        assert!(has_pair(&args, "-c", setting), "{config_dir}: {args:?}");
    }

    let home = codex_home(&reply, "timeout_secs = 10");
    let out = home.proofread("Fixd.");
    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    let args = lines(home.path("args.txt"));
    assert!(!args.iter().any(|arg| arg.contains("cli_auth")), "{args:?}");
}

#[test]
fn codex_may_reconnect_before_it_replies() {
    let home = codex_home(
        r#"cat >/dev/null
echo '{"type":"error","message":"Reconnecting... 1/5 (stream disconnected)"}'
echo '{"type":"item.completed","item":{"type":"agent_message","text":"Fixed."}}'"#,
        "timeout_secs = 10",
    );

    let out = home.proofread("Fixd.");

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    assert_eq!(text(&out.stdout), "Fixed.");
}

fn write_executable(path: PathBuf, script: &str) {
    std::fs::create_dir_all(path.parent().unwrap()).unwrap();
    std::fs::write(&path, script).unwrap();
    std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();
}

fn node_stub_answering(reply: &str) -> String {
    format!("#!/bin/sh\ncat >/dev/null\necho '{reply}'\n")
}

const CLI_NEEDING_NODE_BESIDE_IT: &str = "#!/usr/bin/env node\n";

#[test]
fn a_cli_started_from_the_services_menu_finds_the_node_beside_it() {
    let home = FakeHome::with_config("");
    let bin = home.path("npm/bin");
    write_executable(bin.join("claude"), CLI_NEEDING_NODE_BESIDE_IT);
    write_executable(bin.join("node"), &node_stub_answering("Fixed."));
    home.write_config(&format!(
        "provider = \"claude\"\nprovider_bin = \"{}\"\ntimeout_secs = 10",
        bin.join("claude").display()
    ));

    let out = home.proofread_with_env("fixd", &[("PATH", GUI_APP_PATH)]);

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    assert_eq!(text(&out.stdout), "Fixed.");
}

#[test]
fn a_cli_in_the_newest_nvm_node_is_found_without_provider_bin() {
    let home = FakeHome::with_config("provider = \"claude\"\ntimeout_secs = 10");
    for (version, reply) in [
        ("v9.11.2", "Old."),
        ("v25.2.1", "Fixed."),
        ("v10.0.0", "Old."),
    ] {
        let bin = home.path(&format!(".config/nvm/versions/node/{version}/bin"));
        write_executable(bin.join("claude"), CLI_NEEDING_NODE_BESIDE_IT);
        write_executable(bin.join("node"), &node_stub_answering(reply));
    }

    let out = home.proofread_with_env("fixd", &[("PATH", GUI_APP_PATH)]);

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    assert_eq!(text(&out.stdout), "Fixed.");
}

#[test]
fn openai_compat_posts_chat_completion_without_credentials() {
    let (base_url, server) = serve_one_request(
        "200 OK",
        r#"{"choices":[{"message":{"role":"assistant","content":"This is a sentence."}}]}"#,
    );
    let home = FakeHome::with_openai_server(&base_url);

    let out = home.proofread("this are a sentense");

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    assert_eq!(text(&out.stdout), "This is a sentence.");

    let request = server.join().unwrap();
    assert!(
        request.head.starts_with("POST /v1/chat/completions "),
        "head: {}",
        request.head
    );
    assert!(
        !request.head.to_ascii_lowercase().contains("authorization:"),
        "no credentials may be sent: {}",
        request.head
    );
    let body: serde_json::Value = serde_json::from_str(&request.body).unwrap();
    assert_eq!(body["model"], "local-model");
    assert_eq!(body["messages"][0]["role"], "system");
    assert_eq!(body["messages"][1]["role"], "user");
    let user = body["messages"][1]["content"].as_str().unwrap();
    assert!(user.contains("this are a sentense"), "user message: {user}");
}

#[test]
fn openai_compat_sends_the_api_key_and_never_logs_it() {
    let (base_url, server) = serve_one_request(
        "200 OK",
        r#"{"choices":[{"message":{"role":"assistant","content":"This is a sentence."}}]}"#,
    );
    let home = FakeHome::with_config(&format!(
        "base_url = \"{base_url}\"\napi_key = \" sk-secret \"\n"
    ));

    let out = home.proofread_with_env("this are a sentense", &[("RUST_LOG", "trace")]);

    let stderr = text(&out.stderr);
    assert!(out.status.success(), "stderr: {stderr}");
    let head = server.join().unwrap().head.to_ascii_lowercase();
    assert!(
        head.contains("authorization: bearer sk-secret\r\n"),
        "head: {head}"
    );
    assert!(stderr.contains("proofread start"), "stderr: {stderr}");
    assert!(!stderr.contains("sk-secret"), "stderr: {stderr}");
}

#[test]
fn a_mistake_in_the_config_is_reported_without_showing_the_api_key() {
    for mistake in [
        "api_key = sk-secret",
        "api_key = \"sk-secret",
        "apikey = \"sk-secret\"",
        "api_key = \"sk-secret\" timeout_secs = 5",
    ] {
        let home = FakeHome::with_config(&format!("timeout_secs = 10\n{mistake}\n"));

        let out = home.proofread("some text");

        assert_eq!(failure_pill_shown_for(&out), "Check proofd config");
        let stderr = text(&out.stderr);
        assert!(stderr.contains("line 2: "), "{mistake}: {stderr}");
        assert!(!stderr.contains("sk-secret"), "{mistake}: {stderr}");
    }
}

#[test]
fn an_unusable_api_key_is_a_config_error_that_does_not_show_it() {
    for value in ["4921", "[\"4921\"]", "\"49\\n4921\"", "\"4921 4921\""] {
        let home = FakeHome::with_config(&format!(
            "base_url = \"http://127.0.0.1:1/v1\"\napi_key = {value}\n"
        ));

        let out = home.proofread("some text");

        let stderr = text(&out.stderr);
        assert_eq!(
            failure_pill_shown_for(&out),
            "Check proofd config",
            "{value}: {stderr}"
        );
        assert!(stderr.contains("`api_key` must"), "{value}: {stderr}");
        assert!(!stderr.contains("4921"), "{value}: {stderr}");
    }
}

#[test]
fn openai_compat_asks_again_without_a_temperature_the_model_does_not_support() {
    let refusal = r#"{"error":{"message":"Unsupported value: 'temperature' does not support 0.2 with this model.","param":"temperature"}}"#;
    let (base_url, server) = serve_requests([
        ("400 Bad Request", refusal),
        ("200 OK", &chat_reply("This is a sentence.", "stop")),
    ]);

    let out = FakeHome::with_openai_server(&base_url).proofread("this are a sentense");

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    assert_eq!(text(&out.stdout), "This is a sentence.");
    let [mut first, second] = server
        .join()
        .unwrap()
        .map(|request| serde_json::from_str::<serde_json::Value>(&request.body).unwrap());
    let temperature = first.as_object_mut().unwrap().remove("temperature");
    assert_eq!(temperature, Some(serde_json::json!(0.2)));
    assert_eq!(first, second);
}

#[test]
fn an_api_key_repeated_in_the_servers_error_is_not_shown() {
    let (base_url, server) = serve_one_request("401 Unauthorized", "invalid key: sk-secret");
    let home = FakeHome::with_config(&format!(
        "base_url = \"{base_url}\"\napi_key = \"sk-secret\"\n"
    ));

    let out = home.proofread("some text");
    server.join().unwrap();

    let stderr = text(&out.stderr);
    assert!(stderr.contains("invalid key: "), "stderr: {stderr}");
    assert!(!stderr.contains("sk-secret"), "stderr: {stderr}");
}

#[test]
fn openai_compat_ignores_proxy_settings_so_the_text_stays_on_this_mac() {
    let proxy = TcpListener::bind("127.0.0.1:0").unwrap();
    proxy.set_nonblocking(true).unwrap();
    let proxy_url = format!("http://{}", proxy.local_addr().unwrap());
    let (base_url, server) = serve_one_request(
        "200 OK",
        r#"{"choices":[{"message":{"role":"assistant","content":"This is a sentence."}}]}"#,
    );
    let home = FakeHome::with_openai_server(&base_url.replace("127.0.0.1", "localhost"));

    let out = home.proofread_with_env(
        "this are a sentense",
        &[("HTTP_PROXY", &proxy_url), ("ALL_PROXY", &proxy_url)],
    );

    assert!(
        proxy.accept().is_err(),
        "the selection was sent to the proxy"
    );
    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    server.join().unwrap();
}

fn chat_reply(content: &str, finish_reason: &str) -> String {
    serde_json::json!({
        "choices": [{
            "message": {"role": "assistant", "content": content},
            "finish_reason": finish_reason,
        }]
    })
    .to_string()
}

fn proofread_with_local_server_replying(input: &str, content: &str, finish_reason: &str) -> Output {
    let (base_url, server) = serve_one_request("200 OK", &chat_reply(content, finish_reason));
    let out = FakeHome::with_openai_server(&base_url).proofread(input);
    server.join().unwrap();
    out
}

#[test]
fn a_reply_the_server_cut_off_is_a_failure_not_a_correction() {
    let out =
        proofread_with_local_server_replying("this are a sentense", "This is a sent", "length");

    assert_eq!(text(&out.stdout), "");
    assert!(
        text(&out.stderr).contains("reply was cut off"),
        "stderr: {}",
        text(&out.stderr)
    );
    assert_eq!(failure_pill_shown_for(&out), "Provider error");
}

#[test]
fn a_leading_think_block_never_reaches_the_selection() {
    let reply = "<think>\nThe user wrote two typos.\n</think>\n\nThis is a sentence.";

    let out = proofread_with_local_server_replying("this is a sentense", reply, "stop");

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    assert_eq!(text(&out.stdout), "This is a sentence.");
}

#[test]
fn replies_that_are_not_a_revision_are_failures_with_nothing_printed() {
    let cases = [
        (
            "some text",
            "I'm sorry, but I can't help with that request.",
        ),
        ("helo", "Here is the corrected text:\n\nhello"),
        (
            "The quick brown fox jumps over the lazy dog. The quick brown fox jumps over the lazy dog.",
            "The quick brown",
        ),
        (
            "The migration is done and evrything works.\n\nWe still need to rotate the keys.\n\nDon't deploy yet.",
            "The migration is done and everything works.\n\nWe still need to rotate the keys.",
        ),
        (
            "The migration is done and evrything works, but we still need to rotate the old keys before Friday.",
            "Here is the corrected text:\n\nThe migration is done and everything works, but we still need to rotate the old keys before Friday.",
        ),
    ];

    for (selection, reply) in cases {
        let out = proofread_with_local_server_replying(selection, reply, "stop");

        assert_eq!(text(&out.stdout), "", "reply {reply:?}");
        assert_eq!(failure_pill_shown_for(&out), "Unexpected reply");
    }
}

#[test]
fn openai_compat_http_error_reports_server_message() {
    let (base_url, server) = serve_one_request("500 Internal Server Error", "no model loaded");
    let home = FakeHome::with_openai_server(&base_url);

    let out = home.proofread("some text");
    server.join().unwrap();

    assert_eq!(failure_pill_shown_for(&out), "Provider error");
    assert_eq!(text(&out.stdout), "");
    let stderr = text(&out.stderr);
    assert!(stderr.contains("500"), "stderr: {stderr}");
    assert!(stderr.contains("no model loaded"), "stderr: {stderr}");
}

#[test]
fn openai_compat_error_sent_as_a_success_reports_server_message() {
    let (base_url, server) = serve_one_request(
        "200 OK",
        r#"{"error":"Unexpected endpoint (POST /chat/completions), key sk-secret"}"#,
    );
    let home = FakeHome::with_config(&format!(
        "base_url = \"{base_url}\"\napi_key = \"sk-secret\"\n"
    ));

    let out = home.proofread("some text");
    server.join().unwrap();

    assert_eq!(failure_pill_shown_for(&out), "Provider error");
    let stderr = text(&out.stderr);
    assert!(stderr.contains("Unexpected endpoint"), "stderr: {stderr}");
    assert!(!stderr.contains("sk-secret"), "stderr: {stderr}");
}

#[test]
fn openai_compat_reply_with_a_null_error_is_accepted() {
    let (base_url, server) = serve_one_request(
        "200 OK",
        r#"{"error":null,"choices":[{"message":{"content":"Some text."}}]}"#,
    );
    let home = FakeHome::with_openai_server(&base_url);

    let out = home.proofread("some text");
    server.join().unwrap();

    assert_eq!(text(&out.stdout), "Some text.");
}

#[test]
fn openai_compat_reply_without_content_is_an_error() {
    let (base_url, server) = serve_one_request("200 OK", r#"{"choices":[]}"#);
    let home = FakeHome::with_openai_server(&base_url);

    let out = home.proofread("some text");
    server.join().unwrap();

    assert_eq!(failure_pill_shown_for(&out), "Empty response");
    assert_eq!(text(&out.stdout), "");
}

#[test]
fn selection_and_result_never_reach_service_log_or_world_readable_argv() {
    let marker = "kiwi4921";
    let selection = format!("my pin is {marker}");
    let all_logs = [("RUST_LOG", "trace")];
    let succeeding = FakeHome::with_claude_stub(&format!(
        "printf '%s\\n' \"$@\" > \"$HOME/args.txt\"\ncat >/dev/null\necho 'My PIN is {marker}.'"
    ));
    let failing = FakeHome::with_claude_stub("cat >/dev/null\nexit 1");

    let ok = succeeding.proofread_with_env(&selection, &all_logs);
    let failed = failing.proofread_with_env(&selection, &all_logs);

    assert!(ok.status.success(), "stderr: {}", text(&ok.stderr));
    assert!(!failed.status.success());
    for out in [&ok, &failed] {
        let stderr = text(&out.stderr);
        assert!(!stderr.contains(marker), "text leaked to logs: {stderr}");
    }
    let args = lines(succeeding.path("args.txt"));
    assert!(
        !args.iter().any(|arg| arg.contains(marker)),
        "text leaked to argv: {args:?}"
    );
}

static PILL_REASON: LazyLock<PathBuf> = LazyLock::new(|| {
    let macos = Path::new(env!("CARGO_MANIFEST_DIR")).join("macos");
    let binary = Path::new(env!("CARGO_TARGET_TMPDIR")).join("pill_reason");
    let compiled = Command::new("clang")
        .args(["-fobjc-arc", "-framework", "Foundation"])
        .arg(macos.join("PillReason.m"))
        .arg(macos.join("tests/pill_reason.m"))
        .arg("-o")
        .arg(&binary)
        .output()
        .unwrap();
    assert!(
        compiled.status.success(),
        "clang failed:\n{}",
        text(&compiled.stderr)
    );
    binary
});

fn failure_pill_shown_for(out: &Output) -> String {
    let status = out.status.code().expect("proofd exits by itself");
    let reason = Command::new(&*PILL_REASON)
        .arg(status.to_string())
        .output()
        .unwrap();
    text(&reason.stdout)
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
    let (http_error_url, http_error_server) =
        serve_one_request("500 Internal Server Error", "boom");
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
            FakeHome::with_openai_server(&http_error_url),
            "some text",
            "Provider error",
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
        assert!(!out.status.success());
        assert_eq!(
            failure_pill_shown_for(&out),
            expected,
            "stderr: {}",
            text(&out.stderr)
        );
    }
    http_error_server.join().unwrap();
}

fn home_with_claude_on_path_and_config_dir(set_up: impl Fn(&FakeHome)) -> (FakeHome, String) {
    let home = FakeHome {
        dir: tempfile::tempdir().unwrap(),
    };
    write_executable(
        home.path("bin/claude"),
        "#!/bin/sh\ntouch \"$HOME/called\"\ncat >/dev/null\necho hello\n",
    );
    std::fs::create_dir_all(home.path("xdg")).unwrap();
    set_up(&home);
    let path = format!("{}:{GUI_APP_PATH}", home.path("bin").display());
    (home, path)
}

fn assert_unreadable_config_never_falls_back_to_claude(set_up: impl Fn(&FakeHome)) {
    let (home, path) = home_with_claude_on_path_and_config_dir(set_up);

    let out = home.proofread_with_env("helo", &[("PATH", &path)]);

    assert!(!home.path("called").exists(), "claude got the text");
    assert!(
        text(&out.stderr).starts_with("proofd: failed to read config at "),
        "stderr: {}",
        text(&out.stderr)
    );
    assert_eq!(failure_pill_shown_for(&out), "Check proofd config");
}

#[test]
fn a_broken_link_to_the_config_never_falls_back_to_claude() {
    assert_unreadable_config_never_falls_back_to_claude(|home| {
        std::fs::create_dir(home.path("xdg/proofd")).unwrap();
        symlink(home.path("gone"), home.path("xdg/proofd/config.toml")).unwrap();
    });
}

#[test]
fn a_broken_link_to_the_config_folder_never_falls_back_to_claude() {
    assert_unreadable_config_never_falls_back_to_claude(|home| {
        symlink(home.path("gone"), home.path("xdg/proofd")).unwrap();
    });
}

#[test]
fn a_locked_config_folder_never_falls_back_to_claude() {
    assert_unreadable_config_never_falls_back_to_claude(|home| {
        let folder = home.path("xdg/proofd");
        std::fs::create_dir(&folder).unwrap();
        std::fs::set_permissions(&folder, std::fs::Permissions::from_mode(0o000)).unwrap();
    });
}

#[test]
fn a_missing_config_still_uses_the_defaults() {
    let (home, path) = home_with_claude_on_path_and_config_dir(|_| {});

    let out = home.proofread_with_env(&"a".repeat(8_001), &[("PATH", &path)]);

    assert_eq!(failure_pill_shown_for(&out), "Selection too long");
}

#[test]
fn the_provider_runs_in_an_empty_folder() {
    let home = FakeHome::with_claude_stub(
        "pwd > \"$HOME/cwd.txt\"\nls -A > \"$HOME/files.txt\"\ncat >/dev/null\necho Fixed.",
    );

    home.proofread("fixd");

    let cwd = lines(home.path("cwd.txt")).remove(0);
    assert!(cwd.ends_with("proofd/cli-sandbox"), "cwd: {cwd}");
    assert_eq!(lines(home.path("files.txt")), Vec::<String>::new());
}

#[test]
fn without_its_empty_folder_the_provider_does_not_run() {
    for provider in ["claude", "opencode", "codex"] {
        let home = FakeHome::with_cli_stub(provider, "m", "touch \"$HOME/called\"", "");
        std::fs::create_dir(home.path("Library")).unwrap();
        std::fs::write(home.path("Library/Caches"), "a file, not a folder").unwrap();

        let out = home.proofread("some text");

        assert!(!out.status.success(), "{provider}");
        assert!(!home.path("called").exists(), "{provider} ran");
        assert!(
            text(&out.stderr).contains("Library/Caches/proofd/cli-sandbox"),
            "stderr: {}",
            text(&out.stderr)
        );
    }
}

// SIGTERM only: a test run started in the background ignores SIGINT, and so does its proofd.
#[test]
fn a_signal_stops_proofd_while_it_waits_for_input() {
    let home = FakeHome::with_claude_stub("exit 1");
    let mut proofd = Command::new(env!("CARGO_BIN_EXE_proofd"))
        .env("HOME", home.dir.path())
        .env("XDG_CONFIG_HOME", home.path("xdg"))
        .stdin(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    let _guard = KillProcessOnDrop(proofd.id().to_string());
    std::thread::sleep(Duration::from_millis(300));

    send_signal("-TERM", &proofd.id().to_string());

    let stopped = (0..40).any(|_| {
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

#[test]
fn help_links_to_the_settings_in_the_guide() {
    let out = Command::new(env!("CARGO_BIN_EXE_proofd"))
        .arg("--help")
        .output()
        .unwrap();

    let help = text(&out.stdout);
    assert!(
        help.contains("/docs/guide.md#change-the-settings"),
        "help: {help}"
    );
    assert!(include_str!("../docs/guide.md").contains("\n## Change the settings\n"));
}

#[test]
fn a_custom_prompt_replaces_the_built_in_instructions() {
    let home = FakeHome::with_claude_stub(
        "printf '%s\\n' \"$@\" > \"$HOME/args.txt\"\ncat >/dev/null\necho Fixed.",
    );
    std::fs::write(home.path("xdg/proofd/proofread.md"), "Fix spelling only.").unwrap();

    home.proofread("fixd");

    let args = std::fs::read_to_string(home.path("args.txt")).unwrap();
    assert!(args.contains("Fix spelling only."), "args: {args}");
    assert!(!args.contains("You are a careful proofreader"), "{args}");
    assert!(args.contains("Return ONLY the corrected text."), "{args}");
}

#[test]
fn provider_bin_may_start_with_a_tilde() {
    let home = FakeHome::with_config("provider = \"claude\"\nprovider_bin = \"~/tools/claude\"");
    write_executable(
        home.path("tools/claude"),
        "#!/bin/sh\ncat >/dev/null\necho Fixed.\n",
    );

    let out = home.proofread("fixd");

    assert_eq!(text(&out.stdout), "Fixed.", "stderr: {}", text(&out.stderr));
}
