#![cfg(unix)]

use serde_json::Value;
use std::io::{BufRead, BufReader, ErrorKind, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::Duration;
use tempfile::TempDir;

const SYSTEM_PATH: &str = "/usr/bin:/bin:/usr/sbin:/sbin";
const SELECTION: &str = "Run `ls` and fix teh typo";
const INSTRUCTION_OF_PROOFD: &str = "Return ONLY the corrected text.";
const INSTRUCTION_OF_THE_USER: &str = "Always answer like a pirate.";
const REFUSAL: &str = r#"{"error":{"type":"invalid_request_error","message":"stand-in"}}"#;

struct Home(TempDir);

impl Home {
    fn new() -> Self {
        Self(tempfile::tempdir().unwrap())
    }

    fn path(&self, rel: &str) -> PathBuf {
        self.0.path().join(rel)
    }

    fn write(&self, rel: &str, contents: &str) -> PathBuf {
        let path = self.path(rel);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(&path, contents).unwrap();
        path
    }

    fn write_config(&self, provider: &str, model: &str, bin: &Path) {
        self.write(
            ".config/proofd/config.toml",
            &format!(
                "provider = \"{provider}\"\nmodel = \"{model}\"\nprovider_bin = \"{}\"\ntimeout_secs = 60",
                bin.display()
            ),
        );
    }
}

struct StandInServer {
    listener: TcpListener,
    url: String,
}

impl StandInServer {
    fn start() -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        listener.set_nonblocking(true).unwrap();
        let url = format!("http://{}", listener.local_addr().unwrap());
        Self { listener, url }
    }

    fn model_requests_while_proofreading(&self, home: &Home, env: &[(&str, &str)]) -> Vec<Value> {
        let selection = home.write("selection.txt", SELECTION);
        let mut proofd = Command::new(env!("CARGO_BIN_EXE_proofd"))
            .env_clear()
            .env("PATH", SYSTEM_PATH)
            .env("HOME", home.0.path())
            .envs(env.iter().copied())
            .stdin(std::fs::File::open(selection).unwrap())
            .stdout(Stdio::null())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        let mut requests = Vec::new();
        while proofd.try_wait().unwrap().is_none() {
            match self.listener.accept() {
                Ok((stream, _)) => requests.extend(refuse(stream)),
                Err(e) if e.kind() == ErrorKind::WouldBlock => {
                    std::thread::sleep(Duration::from_millis(5));
                }
                Err(e) => panic!("accept: {e}"),
            }
        }
        requests.retain(|request| request.get("model").is_some());
        let out = proofd.wait_with_output().unwrap();
        wait_for_the_session_cleanup_in(home);
        assert!(
            !requests.is_empty(),
            "the CLI asked no model: {}",
            String::from_utf8_lossy(&out.stderr)
        );
        requests
    }
}

// proofd leaves a process behind that deletes OpenCode's session, with the home in its arguments.
fn wait_for_the_session_cleanup_in(home: &Home) {
    let is_running = || {
        Command::new("pgrep")
            .arg("-f")
            .arg(home.0.path())
            .stdout(Stdio::null())
            .status()
            .unwrap()
            .success()
    };
    let ended = (0..200).any(|_| {
        std::thread::sleep(Duration::from_millis(50));
        !is_running()
    });
    assert!(ended, "the session cleanup never ended");
}

fn refuse(mut stream: TcpStream) -> Option<Value> {
    stream.set_nonblocking(false).unwrap();
    stream
        .set_read_timeout(Some(Duration::from_secs(5)))
        .unwrap();
    let mut reader = BufReader::new(stream.try_clone().unwrap());
    let mut request_line = String::new();
    reader.read_line(&mut request_line).ok()?;
    // Codex asks for a WebSocket first, and sends a plain request once that is declined.
    let status = if request_line.starts_with("GET ") {
        "426 Upgrade Required"
    } else {
        "400 Bad Request"
    };
    let mut body_length = 0;
    loop {
        let mut line = String::new();
        reader.read_line(&mut line).ok()?;
        if line.trim().is_empty() {
            break;
        }
        if let Some((name, value)) = line.split_once(':')
            && name.eq_ignore_ascii_case("content-length")
        {
            body_length = value.trim().parse().unwrap();
        }
    }
    let mut body = vec![0; body_length];
    reader.read_exact(&mut body).ok()?;
    let _ = write!(
        stream,
        "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{REFUSAL}",
        REFUSAL.len()
    );
    serde_json::from_slice(&body).ok()
}

fn installed(cli: &str) -> PathBuf {
    std::env::split_paths(&std::env::var_os("PATH").unwrap())
        .map(|dir| dir.join(cli))
        .find(|path| path.is_file())
        .unwrap_or_else(|| panic!("install {cli} to run this test"))
}

fn assert_no_tools_are_offered(requests: &[Value]) {
    for request in requests {
        let tools = &request["tools"];
        assert!(
            tools.is_null() || tools.as_array().is_some_and(Vec::is_empty),
            "tools: {tools}"
        );
    }
}

fn assert_only_proofd_speaks(requests: &[Value]) {
    for request in requests {
        let request = request.to_string();
        assert!(request.contains(SELECTION), "{request}");
        assert!(request.contains(INSTRUCTION_OF_PROOFD), "{request}");
        assert!(!request.contains(INSTRUCTION_OF_THE_USER), "{request}");
    }
}

#[test]
#[ignore = "needs Claude Code"]
fn claude_code_sends_no_tools_and_no_instructions_of_the_user() {
    let (home, server) = (Home::new(), StandInServer::start());
    home.write(".claude/CLAUDE.md", INSTRUCTION_OF_THE_USER);
    home.write_config("claude", "sonnet", &installed("claude"));

    let requests = server.model_requests_while_proofreading(
        &home,
        &[
            ("ANTHROPIC_BASE_URL", &server.url),
            ("ANTHROPIC_API_KEY", "stand-in"),
        ],
    );

    assert_no_tools_are_offered(&requests);
    assert_only_proofd_speaks(&requests);
}

#[test]
#[ignore = "needs Codex"]
fn codex_sends_no_tools() {
    let (home, server) = (Home::new(), StandInServer::start());
    let codex_on_the_stand_in = home.write(
        "codex",
        &format!(
            "#!/bin/sh\nshift\nexec '{}' exec -c 'openai_base_url=\"{}/v1\"' \"$@\"\n",
            installed("codex").display(),
            server.url
        ),
    );
    std::fs::set_permissions(
        &codex_on_the_stand_in,
        std::fs::Permissions::from_mode(0o755),
    )
    .unwrap();
    home.write_config("codex", "gpt-6-luna", &codex_on_the_stand_in);

    let requests =
        server.model_requests_while_proofreading(&home, &[("CODEX_API_KEY", "stand-in")]);

    assert_no_tools_are_offered(&requests);
    assert_only_proofd_speaks(&requests);
}

#[test]
#[ignore = "needs OpenCode"]
fn opencode_sends_no_tools_and_no_instructions_of_the_user() {
    let (home, server) = (Home::new(), StandInServer::start());
    home.write(".config/opencode/AGENTS.md", INSTRUCTION_OF_THE_USER);
    let config = serde_json::json!({"provider": {"stand-in": {
        "npm": "@ai-sdk/openai-compatible",
        "options": {"baseURL": format!("{}/v1", server.url), "apiKey": "stand-in"},
        "models": {"m": {}},
    }}});
    home.write(".config/opencode/opencode.json", &config.to_string());
    home.write_config("opencode", "stand-in/m", &installed("opencode"));

    let requests = server.model_requests_while_proofreading(&home, &[]);

    assert_no_tools_are_offered(&requests);
    assert_only_proofd_speaks(&requests);
}
