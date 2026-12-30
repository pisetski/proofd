use super::cli_process::{CliInvocation, empty_working_dir, no_fatal_lines, run_cli};
use super::cli_resolver::resolve_cli;
use super::{Provider, ProviderError};
use serde_json::{Value, json};
use std::ffi::OsString;
use std::io::Write;
use std::path::{Path, PathBuf};
use tempfile::NamedTempFile;

const NAME: &str = "codex";
// A shell snapshot runs the user's shell startup files and saves the variables they export.
const UNWANTED_FEATURES: [&str; 11] = [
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
];
const LOGIN_STORE_SETTING: &str = "cli_auth_credentials_store";
const ITEMS_WITHOUT_TOOLS: [&str; 3] = ["agent_message", "reasoning", "error"];
// --ignore-user-config would also ignore that the user turned this off.
const NO_ANALYTICS: &str = "analytics.enabled=false";
const ONLY_THE_PROMPT_AND_THE_TEXT: [&str; 10] = [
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
];

#[derive(Debug, Clone)]
pub struct CodexCli {
    pub model: String,
    pub bin: Option<String>,
}

impl Provider for CodexCli {
    async fn complete(&self, system: &str, user: &str) -> Result<String, ProviderError> {
        let program = resolve_cli(self.bin.as_deref(), NAME)?;
        let catalog = save_tool_less_catalog(&self.model, system)?;
        let stdout = run_cli(CliInvocation {
            name: NAME,
            program: &program,
            args: &exec_args(&self.model, catalog.path(), login_store().as_deref()),
            env: &[],
            stdin_text: user,
            cwd: &empty_working_dir()?,
            fatal_stdout_line: failure_in_event,
            fatal_stderr_line: no_fatal_lines,
        })
        .await?;
        Ok(reply_text_from_events(&stdout))
    }
}

fn exec_args(model: &str, catalog: &Path, login_store: Option<&str>) -> Vec<OsString> {
    let mut args: Vec<OsString> = [
        "exec",
        "--ephemeral",
        "--ignore-user-config",
        "--ignore-rules",
        // A codex that no longer knows one of these settings must fail, not run with tools.
        "--strict-config",
        "--skip-git-repo-check",
        "--json",
        "--sandbox",
        "read-only",
        "--model",
        model,
    ]
    .map(OsString::from)
    .into();
    for feature in UNWANTED_FEATURES {
        args.extend(["--disable", feature].map(OsString::from));
    }
    args.extend(["-c", NO_ANALYTICS].map(OsString::from));
    for setting in ONLY_THE_PROMPT_AND_THE_TEXT {
        args.extend(["-c", setting].map(OsString::from));
    }
    if let Some(store) = login_store {
        let store = Value::from(store);
        args.extend(["-c".into(), format!("{LOGIN_STORE_SETTING}={store}").into()]);
    }
    let catalog = Value::from(catalog.to_string_lossy());
    args.extend(["-c".into(), format!("model_catalog_json={catalog}").into()]);
    args.push("-".into());
    args
}

// --ignore-user-config would make codex miss a login kept in the keychain.
fn login_store() -> Option<String> {
    let codex_home = std::env::var_os("CODEX_HOME")
        .filter(|home| !home.is_empty())
        .map(PathBuf::from)
        .or_else(|| Some(dirs::home_dir()?.join(".codex")))?;
    let config = std::fs::read_to_string(codex_home.join("config.toml")).ok()?;
    let config: toml::Table = config.parse().ok()?;
    Some(config.get(LOGIN_STORE_SETTING)?.as_str()?.to_string())
}

fn save_tool_less_catalog(model: &str, system: &str) -> Result<NamedTempFile, ProviderError> {
    let save = || {
        let mut file = NamedTempFile::new()?;
        file.write_all(tool_less_catalog(model, system).to_string().as_bytes())?;
        Ok(file)
    };
    save().map_err(|e: std::io::Error| {
        ProviderError::CannotStart(format!("cannot save the model settings for {NAME}: {e}"))
    })
}

// The text is untrusted: text saying "run this command" must have no tool to run it with.
// Codex's own catalog gives its models tools that no feature flag turns off, like apply_patch.
fn tool_less_catalog(model: &str, system: &str) -> Value {
    json!({ "models": [{
        "slug": model,
        "base_instructions": system,
        "tool_mode": "direct",
        "shell_type": "disabled",
        "apply_patch_tool_type": null,
        "multi_agent_version": null,
        "experimental_supported_tools": [],
        "supports_search_tool": false,
        "supports_parallel_tool_calls": false,
        "input_modalities": ["text"],
        "use_responses_lite": false,
        "display_name": model,
        "description": null,
        "default_reasoning_level": "low",
        "supported_reasoning_levels": [{ "effort": "low", "description": "low" }],
        "supports_reasoning_summaries": false,
        "default_reasoning_summary": "none",
        "support_verbosity": false,
        "default_verbosity": null,
        "truncation_policy": { "mode": "tokens", "limit": 10_000 },
        "context_window": 272_000,
        "visibility": "list",
        "supported_in_api": true,
        "priority": 1,
        "availability_nux": null,
        "upgrade": null,
    }]})
}

fn failure_in_event(json_event: &str) -> Option<String> {
    let event: Value = serde_json::from_str(json_event).ok()?;
    let message = match event["type"].as_str()? {
        "error" => event["message"].as_str()?,
        "turn.failed" => event["error"]["message"].as_str()?,
        "item.started" | "item.completed" => return tool_use_in(&event["item"]),
        _ => return None,
    };
    // Codex keeps retrying these past the time the app allows.
    let is_hopeless =
        message.contains("401 Unauthorized") || message.contains("waiting for network");
    let may_recover = message.starts_with("Reconnecting") && !is_hopeless;
    (!may_recover).then(|| message.to_string())
}

// --strict-config doesn't check the catalog, so a later codex could ignore it and offer tools.
fn tool_use_in(item: &Value) -> Option<String> {
    let kind = item["type"].as_str()?;
    (!ITEMS_WITHOUT_TOOLS.contains(&kind)).then(|| format!("tried to use a tool: {kind}"))
}

fn reply_text_from_events(json_events: &str) -> String {
    json_events
        .lines()
        .filter_map(|line| serde_json::from_str::<Value>(line).ok())
        .map(|event| event["item"].clone())
        .filter(|item| item["type"] == "agent_message")
        .filter_map(|item| item["text"].as_str().map(String::from))
        .next_back()
        .unwrap_or_default()
}
