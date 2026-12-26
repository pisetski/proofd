use super::cli_resolver::path_for_child;
use super::opencode_version::OpencodeVersion;
use crate::config::MAX_TIMEOUT_SECS;
use serde::Deserialize;
use std::fs::{File, OpenOptions};
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

pub const FORGET_SESSIONS_FLAG: &str = "--forget-opencode-sessions";
const SERVICE_LOG_IN_HOME: &str = "Library/Logs/proofd-service.log";

pub(super) struct ForgetSessionsOnDrop {
    opencode: PathBuf,
    sandbox: PathBuf,
    title: String,
}

pub(super) fn unique_session_title() -> String {
    format!("proofd {}-{}", std::process::id(), now_ms())
}

impl ForgetSessionsOnDrop {
    pub(super) fn new(opencode: &Path, sandbox: &Path, title: &str) -> Self {
        Self {
            opencode: opencode.to_path_buf(),
            sandbox: sandbox.to_path_buf(),
            title: title.to_string(),
        }
    }
}

impl Drop for ForgetSessionsOnDrop {
    fn drop(&mut self) {
        if let Err(e) = spawn_detached_forget(&self.opencode, &self.sandbox, &self.title) {
            tracing::warn!("cannot delete opencode sessions: {e}");
        }
    }
}

fn spawn_detached_forget(opencode: &Path, sandbox: &Path, title: &str) -> std::io::Result<()> {
    let oldest_that_may_still_run = now_ms() - u128::from(MAX_TIMEOUT_SECS) * 1000;
    Command::new(std::env::current_exe()?)
        .arg(FORGET_SESSIONS_FLAG)
        .arg(opencode)
        .arg(sandbox)
        .arg(title)
        .arg(oldest_that_may_still_run.to_string())
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(service_log_to_append_to().map_or_else(Stdio::null, Stdio::from))
        .process_group(0)
        .spawn()
        .map(drop)
}

fn service_log_to_append_to() -> Option<File> {
    let path = dirs::home_dir()?.join(SERVICE_LOG_IN_HOME);
    std::fs::create_dir_all(path.parent()?).ok()?;
    OpenOptions::new().create(true).append(true).open(path).ok()
}

fn now_ms() -> u128 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or_default()
}

pub fn forget_sessions(
    opencode: &Path,
    sandbox: &Path,
    title: &str,
    stale_before_ms: u128,
) -> Result<(), String> {
    let version =
        OpencodeVersion::from_answer(OpencodeVersion::command_to_ask(opencode, sandbox).output());
    let server_flag = match version {
        OpencodeVersion::One => None,
        OpencodeVersion::TwoOrLater => Some("--standalone"),
    };
    let list = Command::new(opencode)
        .args(["session", "list", "--format", "json"])
        .args(server_flag)
        .env("PATH", path_for_child(opencode))
        .current_dir(sandbox)
        .output()
        .map_err(|e| format!("list opencode sessions: {e}"))?;
    if !list.status.success() {
        return Err(format!(
            "list opencode sessions: {}",
            String::from_utf8_lossy(&list.stderr).trim()
        ));
    }
    let session_list = String::from_utf8_lossy(&list.stdout);
    let failures: Vec<String> =
        own_and_stale_sessions(&session_list, sandbox, title, stale_before_ms)?
            .iter()
            .filter_map(|id| delete_session(opencode, sandbox, id, server_flag).err())
            .collect();
    if failures.is_empty() {
        return Ok(());
    }
    Err(failures.join("; "))
}

fn delete_session(
    opencode: &Path,
    sandbox: &Path,
    id: &str,
    server_flag: Option<&str>,
) -> Result<(), String> {
    let deleted = Command::new(opencode)
        .args(["session", "delete", id])
        .args(server_flag)
        .env("PATH", path_for_child(opencode))
        .current_dir(sandbox)
        .output()
        .map_err(|e| format!("delete opencode session {id}: {e}"))?;
    if deleted.status.success() {
        return Ok(());
    }
    Err(format!(
        "delete opencode session {id} ({}): {}",
        deleted.status,
        String::from_utf8_lossy(&deleted.stderr).trim()
    ))
}

#[derive(Debug, Deserialize)]
struct Session {
    id: String,
    title: Option<String>,
    directory: PathBuf,
    created: u128,
}

// Other fresh sessions in the sandbox belong to a proofd that is still running.
fn own_and_stale_sessions(
    list_json: &str,
    sandbox: &Path,
    title: &str,
    stale_before_ms: u128,
) -> Result<Vec<String>, String> {
    let sessions = serde_json::from_str::<Vec<Session>>(list_json)
        .map_err(|_| "list opencode sessions: output not recognized (did its format change?)")?;
    Ok(sessions
        .into_iter()
        .filter(|session| same_dir(&session.directory, sandbox))
        .filter(|session| {
            session.title.as_deref() == Some(title) || session.created < stale_before_ms
        })
        .map(|session| session.id)
        .collect())
}

fn same_dir(a: &Path, b: &Path) -> bool {
    a == b || matches!((a.canonicalize(), b.canonicalize()), (Ok(a), Ok(b)) if a == b)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn forgets_only_its_own_and_stale_sandbox_sessions() {
        let list = r#"[
            {"id":"ses_stale","directory":"/sandbox","created":100,"updated":100,"title":"proofd 1"},
            {"id":"ses_running","directory":"/sandbox","created":300,"updated":300,"title":"proofd 2"},
            {"id":"ses_own","directory":"/sandbox","created":300,"updated":300,"title":"proofd 3"},
            {"id":"ses_running_untitled","directory":"/sandbox","created":300,"updated":300},
            {"id":"ses_stale_untitled","directory":"/sandbox","created":100,"updated":100},
            {"id":"ses_user","directory":"/Users/me/project","created":100,"updated":100,"title":"proofd 3"}
        ]"#;
        assert_eq!(
            own_and_stale_sessions(list, Path::new("/sandbox"), "proofd 3", 200),
            Ok(["ses_stale", "ses_own", "ses_stale_untitled"]
                .map(String::from)
                .into())
        );
    }
}
