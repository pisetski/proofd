use super::ProviderError;
use super::cli_resolver::path_for_child;
use std::ffi::OsString;
use std::io::ErrorKind;
use std::os::unix::process::ExitStatusExt;
use std::path::{Path, PathBuf};
use std::process::{ExitStatus, Stdio};
use std::time::Instant;
use tokio::io::{AsyncBufReadExt, AsyncRead, AsyncReadExt, AsyncWriteExt, BufReader};
use tokio::process::{ChildStderr, ChildStdin, Command};

pub(super) struct CliInvocation<'a> {
    pub name: &'a str,
    pub program: &'a Path,
    pub args: &'a [OsString],
    pub env: &'a [(&'a str, &'a str)],
    pub stdin_text: &'a str,
    pub cwd: &'a Path,
    pub fatal_stderr_line: fn(&str) -> Option<String>,
}

pub(super) fn no_fatal_stderr_lines(_line: &str) -> Option<String> {
    None
}

pub(super) async fn run_cli(cli: CliInvocation<'_>) -> Result<String, ProviderError> {
    let name = cli.name;
    let started = Instant::now();
    let mut command = Command::new(cli.program);
    command
        .args(cli.args)
        .env("PATH", path_for_child(cli.program))
        .envs(cli.env.iter().copied())
        .current_dir(cli.cwd)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .kill_on_drop(true);
    let mut child = command.spawn().map_err(|e| {
        ProviderError::CannotStart(format!("spawn {name} ({}): {e}", cli.program.display()))
    })?;
    let stdin = child.stdin.take().expect("stdin is piped");
    let stdout = child.stdout.take().expect("stdout is piped");
    let stderr = child.stderr.take().expect("stderr is piped");

    let (_, stdout, stderr, status) = tokio::try_join!(
        write_then_close_tolerating_early_exit(name, stdin, cli.stdin_text),
        read_to_end(name, "stdout", stdout),
        collect_stderr_failing_on_fatal_line(name, stderr, cli.fatal_stderr_line),
        async {
            child
                .wait()
                .await
                .map_err(|e| io_failure(&format!("wait {name}"), e))
        },
    )?;
    tracing::debug!("{name} took {}ms", started.elapsed().as_millis());
    if !status.success() {
        return Err(ProviderError::Failed(exit_failure(name, status, &stderr)));
    }
    Ok(String::from_utf8_lossy(&stdout).into_owned())
}

fn io_failure(action: &str, error: std::io::Error) -> ProviderError {
    ProviderError::Failed(format!("{action}: {error}"))
}

async fn write_then_close_tolerating_early_exit(
    name: &str,
    mut stdin: ChildStdin,
    text: &str,
) -> Result<(), ProviderError> {
    let written = stdin.write_all(text.as_bytes()).await;
    drop(stdin);
    match written {
        Err(e) if e.kind() != ErrorKind::BrokenPipe => {
            Err(io_failure(&format!("write {name} stdin"), e))
        }
        _ => Ok(()),
    }
}

async fn read_to_end(
    name: &str,
    stream_name: &str,
    mut stream: impl AsyncRead + Unpin,
) -> Result<Vec<u8>, ProviderError> {
    let mut bytes = Vec::new();
    stream
        .read_to_end(&mut bytes)
        .await
        .map_err(|e| io_failure(&format!("read {name} {stream_name}"), e))?;
    Ok(bytes)
}

async fn collect_stderr_failing_on_fatal_line(
    name: &str,
    stderr: ChildStderr,
    fatal_stderr_line: fn(&str) -> Option<String>,
) -> Result<String, ProviderError> {
    let mut reader = BufReader::new(stderr);
    let mut collected = String::new();
    let mut line = Vec::new();
    loop {
        line.clear();
        let read = reader
            .read_until(b'\n', &mut line)
            .await
            .map_err(|e| io_failure(&format!("read {name} stderr"), e))?;
        if read == 0 {
            return Ok(collected);
        }
        let text = String::from_utf8_lossy(&line);
        if let Some(reason) = fatal_stderr_line(&text) {
            return Err(ProviderError::Failed(format!("{name}: {reason}")));
        }
        collected.push_str(&text);
    }
}

fn exit_failure(name: &str, status: ExitStatus, stderr: &str) -> String {
    let how = match status.code() {
        Some(code) => format!("exited with code {code}"),
        None => format!(
            "was killed by signal {}",
            status.signal().unwrap_or_default()
        ),
    };
    match stderr.trim() {
        "" => format!("{name} {how}"),
        detail => format!("{name} {how}: {detail}"),
    }
}

pub(super) fn empty_working_dir() -> Result<PathBuf, ProviderError> {
    let cache = dirs::cache_dir().unwrap_or_else(std::env::temp_dir);
    let dir = cache.join("proofd").join("cli-sandbox");
    std::fs::create_dir_all(&dir).map_err(|e| {
        ProviderError::CannotStart(format!("no empty folder for it at {}: {e}", dir.display()))
    })?;
    Ok(dir)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn exit_failure_names_the_code_and_omits_empty_stderr() {
        let exit_1 = ExitStatus::from_raw(1 << 8);
        assert_eq!(
            exit_failure("claude", exit_1, " \n"),
            "claude exited with code 1"
        );
        assert_eq!(
            exit_failure("claude", exit_1, "key expired\n"),
            "claude exited with code 1: key expired"
        );
        let killed = ExitStatus::from_raw(9);
        assert_eq!(
            exit_failure("opencode", killed, ""),
            "opencode was killed by signal 9"
        );
    }
}
