use std::io::{ErrorKind, Write};
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Output, Stdio};
use std::sync::LazyLock;
use std::time::Duration;
use tempfile::TempDir;

pub struct FakeHome {
    pub dir: TempDir,
}

impl FakeHome {
    pub fn with_claude_stub(script: &str) -> Self {
        Self::with_claude_stub_and_config(script, "timeout_secs = 10")
    }

    pub fn with_claude_stub_and_config(script: &str, extra_config: &str) -> Self {
        Self::with_cli_stub("claude", "haiku", script, extra_config)
    }

    pub fn with_cli_stub(provider: &str, model: &str, script: &str, extra_config: &str) -> Self {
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

    pub fn with_openai_server(base_url: &str) -> Self {
        Self::with_config(&format!(
            "provider = \"openai-compat\"\nmodel = \"local-model\"\nbase_url = \"{base_url}\"\ntimeout_secs = 10"
        ))
    }

    pub fn with_config(config: &str) -> Self {
        let home = Self {
            dir: tempfile::tempdir().unwrap(),
        };
        std::fs::create_dir_all(home.path("xdg/proofd")).unwrap();
        home.write_config(config);
        home
    }

    pub fn write_config(&self, config: &str) {
        std::fs::write(self.path("xdg/proofd/config.toml"), config).unwrap();
    }

    pub fn path(&self, rel: &str) -> PathBuf {
        self.dir.path().join(rel)
    }

    pub fn proofread(&self, input: &str) -> Output {
        self.proofread_with_env(input, &[])
    }

    pub fn proofread_with_env(&self, input: &str, env: &[(&str, &str)]) -> Output {
        self.spawn_proofread(input, env).wait_with_output().unwrap()
    }

    pub fn proofd(&self) -> Command {
        let mut proofd = Command::new(env!("CARGO_BIN_EXE_proofd"));
        proofd
            .env_clear()
            .env("PATH", GUI_APP_PATH)
            .env("HOME", self.dir.path())
            .env("XDG_CONFIG_HOME", self.path("xdg"))
            .current_dir(self.dir.path());
        proofd
    }

    pub fn spawn_proofread(&self, input: &str, env: &[(&str, &str)]) -> Child {
        let mut child = self
            .proofd()
            .envs(env.iter().copied())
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

pub fn text(bytes: &[u8]) -> String {
    String::from_utf8_lossy(bytes).into_owned()
}

pub fn lines(path: PathBuf) -> Vec<String> {
    std::fs::read_to_string(path)
        .unwrap()
        .lines()
        .map(String::from)
        .collect()
}

pub fn has_pair(args: &[String], flag: &str, value: &str) -> bool {
    args.windows(2)
        .any(|pair| pair[0] == flag && pair[1] == value)
}

pub fn eventually(condition: impl Fn() -> bool) -> bool {
    (0..400).any(|_| {
        std::thread::sleep(Duration::from_millis(50));
        condition()
    })
}

pub fn send_signal(signal: &str, pid: &str) -> bool {
    Command::new("kill")
        .args([signal, pid])
        .stderr(Stdio::null())
        .status()
        .unwrap()
        .success()
}

pub struct KillProcessOnDrop(pub String);

impl Drop for KillProcessOnDrop {
    fn drop(&mut self) {
        send_signal("-KILL", &self.0);
    }
}

pub const GUI_APP_PATH: &str = "/usr/bin:/bin:/usr/sbin:/sbin";

pub fn write_executable(path: PathBuf, script: &str) {
    std::fs::create_dir_all(path.parent().unwrap()).unwrap();
    std::fs::write(&path, script).unwrap();
    std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();
}

pub static PILL_REASON: LazyLock<PathBuf> = LazyLock::new(|| {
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

pub fn failure_pill_shown_for(out: &Output) -> String {
    let status = out.status.code().expect("proofd exits by itself");
    let reason = Command::new(&*PILL_REASON)
        .arg(status.to_string())
        .output()
        .unwrap();
    text(&reason.stdout)
}

pub fn reply_of(provider: &str, text: &str) -> String {
    match provider {
        "codex" => serde_json::json!({
            "type": "item.completed",
            "item": {"type": "agent_message", "text": text},
        })
        .to_string(),
        "opencode" => serde_json::json!({"type": "text", "part": {"text": text}}).to_string(),
        _ => text.to_string(),
    }
}
