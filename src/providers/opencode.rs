use super::cli_process::{CliInvocation, empty_working_dir, run_cli};
use super::cli_resolver::resolve_cli;
use super::opencode_sessions::{ForgetSessionsOnDrop, unique_session_title};
use super::opencode_version::OpencodeVersion;
use super::{Provider, ProviderError};
use std::ffi::OsString;
use std::path::Path;

const NAME: &str = "opencode";
const LOCKED_DOWN_AGENT: &str = "proofd";
// opencode 1 retries a rejected request (e.g. a spent quota) silently; only its error log shows it.
const PRINT_ERROR_LOGS_TO_STDERR: [&str; 3] = ["--print-logs", "--log-level", "ERROR"];
// Replaces the --pure flag of opencode 1. The last one would add the user's AGENTS.md to the prompt.
const ONLY_BUILT_IN_PLUGINS: [&str; 3] = ["-*", "opencode.*", "-opencode.config.instruction"];

#[derive(Debug, Clone)]
pub struct OpencodeCli {
    pub model: String,
    pub bin: Option<String>,
}

impl Provider for OpencodeCli {
    async fn complete(&self, system: &str, user: &str) -> Result<String, ProviderError> {
        let program = resolve_cli(self.bin.as_deref(), NAME)?;
        let sandbox = empty_working_dir()?;
        let version = ask_version(&program, &sandbox).await;
        let title = unique_session_title();
        let _forget_sessions = ForgetSessionsOnDrop::new(&program, &sandbox, &title);
        let config = tool_less_agent_config(version, system);
        let stdout = run_cli(CliInvocation {
            name: NAME,
            program: &program,
            args: &run_args(version, &self.model, &title, &sandbox),
            env: &isolated_env(&config),
            stdin_text: user,
            cwd: &sandbox,
            fatal_stdout_line: failure_in_event,
            fatal_stderr_line: rejected_request_reason,
        })
        .await?;
        Ok(reply_text_from_events(&stdout))
    }
}

async fn ask_version(program: &Path, cwd: &Path) -> OpencodeVersion {
    let command = OpencodeVersion::command_to_ask(program, cwd);
    let answer = tokio::process::Command::from(command)
        .kill_on_drop(true)
        .output()
        .await;
    OpencodeVersion::from_answer(answer)
}

fn run_args(version: OpencodeVersion, model: &str, title: &str, sandbox: &Path) -> Vec<OsString> {
    let mut args: Vec<OsString> = [
        "run",
        "--agent",
        LOCKED_DOWN_AGENT,
        "--format",
        "json",
        "--title",
        title,
    ]
    .map(OsString::from)
    .into();
    match version {
        OpencodeVersion::One => {
            let (model, variant) = match model.split_once('#') {
                Some((model, variant)) => (model, Some(variant)),
                None => (model, None),
            };
            args.extend(["--model", model].map(OsString::from));
            if let Some(variant) = variant {
                args.extend(["--variant", variant].map(OsString::from));
            }
            args.extend(PRINT_ERROR_LOGS_TO_STDERR.map(OsString::from));
            args.extend(["--pure".into(), "--dir".into(), sandbox.into()]);
        }
        OpencodeVersion::TwoOrLater => {
            args.extend(["--model", model, "--standalone"].map(OsString::from));
        }
    }
    args
}

// The selection is untrusted: text saying "run this command" must have no tool to run it with.
fn tool_less_agent_config(version: OpencodeVersion, system: &str) -> String {
    let mut config = serde_json::json!({
        "agent": {
            LOCKED_DOWN_AGENT: {
                "mode": "primary",
                "prompt": system,
                "permission": { "*": "deny" },
            },
            "title": { "disable": true },
        },
        "share": "disabled",
        "autoupdate": false,
    });
    if version == OpencodeVersion::TwoOrLater {
        config["plugins"] = serde_json::json!(ONLY_BUILT_IN_PLUGINS);
    }
    config.to_string()
}

fn isolated_env(config: &str) -> [(&str, &str); 6] {
    [
        ("OPENCODE_CONFIG_CONTENT", config),
        ("OPENCODE_DISABLE_PROJECT_CONFIG", "1"),
        ("OPENCODE_DISABLE_CLAUDE_CODE", "1"),
        ("OPENCODE_DISABLE_EXTERNAL_SKILLS", "1"),
        ("OPENCODE_DISABLE_SHARE", "1"),
        ("OPENCODE_DISABLE_AUTOUPDATE", "1"),
    ]
}

fn rejected_request_reason(error_log_line: &str) -> Option<String> {
    if !error_log_line.contains(r#"message="stream error""#) {
        return None;
    }
    let reason = match error_log_line.split_once(r#"error.error=""#) {
        Some((_, quoted)) => quoted.trim_end().trim_end_matches('"'),
        None => error_log_line.trim(),
    };
    Some(reason.to_string())
}

// After a retry, opencode 2 prints the whole reply again behind the part it already printed.
fn failure_in_event(json_event: &str) -> Option<String> {
    let event: serde_json::Value = serde_json::from_str(json_event).ok()?;
    if event["type"] != "error" && event["type"] != "retry" {
        return None;
    }
    event["error"]["message"].as_str().map(String::from)
}

fn reply_text_from_events(json_events: &str) -> String {
    json_events
        .lines()
        .filter_map(|line| serde_json::from_str::<serde_json::Value>(line).ok())
        .filter(|event| event["type"] == "text")
        .filter_map(|event| event["part"]["text"].as_str().map(String::from))
        .collect()
}
