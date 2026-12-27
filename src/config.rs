use crate::paths;
use serde::Deserialize;
use std::ops::RangeInclusive;
use std::path::{Path, PathBuf};
use std::time::Duration;
use thiserror::Error;

const CONFIG_FILE: &str = "config.toml";
const DEFAULT_TIMEOUT_SECS: u64 = 25;
pub(crate) const MAX_TIMEOUT_SECS: u64 = 600;
const TIMEOUT_SECS_LIMITS: RangeInclusive<u64> = 1..=MAX_TIMEOUT_SECS;
const DEFAULT_MAX_INPUT_CHARS: usize = 8_000;
// Checking a reply takes time quadratic in its length: seconds at the upper limit.
const MAX_INPUT_CHARS_LIMITS: RangeInclusive<usize> = 1..=50_000;
const DEFAULT_LOCAL_SERVER: &str = "http://localhost:1234/v1";
const DEFAULT_LOCAL_MODEL: &str = "qwen/qwen3-4b-2507";
const DEFAULT_CLAUDE_MODEL: &str = "sonnet";
const DEFAULT_OPENCODE_MODEL: &str = "opencode/glm-5.3-flash#low";
const DEFAULT_CODEX_MODEL: &str = "gpt-6-luna";

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Config {
    pub provider: ProviderConfig,
    pub timeout: Duration,
    pub max_input_chars: usize,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ProviderConfig {
    Claude {
        model: String,
        bin: Option<String>,
    },
    Opencode {
        model: String,
        bin: Option<String>,
    },
    Codex {
        model: String,
        bin: Option<String>,
    },
    OpenAICompat {
        model: String,
        base_url: String,
        api_key: Option<String>,
    },
}

impl std::fmt::Display for ProviderConfig {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let (name, model) = match self {
            Self::Claude { model, .. } => ("claude", model),
            Self::Opencode { model, .. } => ("opencode", model),
            Self::Codex { model, .. } => ("codex", model),
            Self::OpenAICompat { model, .. } => ("openai-compat", model),
        };
        write!(f, "{name} model={model}")
    }
}

impl Default for Config {
    fn default() -> Self {
        Self {
            provider: ProviderConfig::OpenAICompat {
                model: DEFAULT_LOCAL_MODEL.to_string(),
                base_url: DEFAULT_LOCAL_SERVER.to_string(),
                api_key: None,
            },
            timeout: Duration::from_secs(DEFAULT_TIMEOUT_SECS),
            max_input_chars: DEFAULT_MAX_INPUT_CHARS,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, Deserialize)]
enum ProviderKind {
    #[serde(rename = "claude")]
    Claude,
    #[serde(rename = "opencode")]
    Opencode,
    #[serde(rename = "codex")]
    Codex,
    #[default]
    #[serde(rename = "openai-compat")]
    OpenAICompat,
}

#[derive(Debug, Deserialize)]
#[serde(default, deny_unknown_fields)]
struct ConfigFile {
    provider: ProviderKind,
    model: Option<String>,
    base_url: Option<String>,
    api_key: Option<toml::Value>,
    provider_bin: Option<String>,
    timeout_secs: u64,
    max_input_chars: usize,
}

impl Default for ConfigFile {
    fn default() -> Self {
        Self {
            provider: ProviderKind::default(),
            model: None,
            base_url: None,
            api_key: None,
            provider_bin: None,
            timeout_secs: DEFAULT_TIMEOUT_SECS,
            max_input_chars: DEFAULT_MAX_INPUT_CHARS,
        }
    }
}

impl TryFrom<ConfigFile> for Config {
    type Error = String;

    fn try_from(file: ConfigFile) -> Result<Self, String> {
        require_within("timeout_secs", &file.timeout_secs, &TIMEOUT_SECS_LIMITS)?;
        require_within(
            "max_input_chars",
            &file.max_input_chars,
            &MAX_INPUT_CHARS_LIMITS,
        )?;
        Ok(Self {
            timeout: Duration::from_secs(file.timeout_secs),
            max_input_chars: file.max_input_chars,
            provider: file.try_into()?,
        })
    }
}

impl TryFrom<ConfigFile> for ProviderConfig {
    type Error = String;

    fn try_from(file: ConfigFile) -> Result<Self, String> {
        let model = file.model.as_deref().and_then(non_blank);
        match file.provider {
            ProviderKind::Claude => Ok(Self::Claude {
                model: model.unwrap_or_else(|| DEFAULT_CLAUDE_MODEL.to_string()),
                bin: cli_path(&file)?,
            }),
            ProviderKind::Opencode => Ok(Self::Opencode {
                model: model.unwrap_or_else(|| DEFAULT_OPENCODE_MODEL.to_string()),
                bin: cli_path(&file)?,
            }),
            ProviderKind::Codex => Ok(Self::Codex {
                model: model.unwrap_or_else(|| DEFAULT_CODEX_MODEL.to_string()),
                bin: cli_path(&file)?,
            }),
            ProviderKind::OpenAICompat => {
                if file.provider_bin.is_some() {
                    return Err(
                        "`provider_bin` does not apply to provider = \"openai-compat\"".to_string(),
                    );
                }
                let base_url = file
                    .base_url
                    .as_deref()
                    .and_then(non_blank)
                    .unwrap_or_else(|| DEFAULT_LOCAL_SERVER.to_string());
                Ok(Self::OpenAICompat {
                    model: model.unwrap_or_else(|| DEFAULT_LOCAL_MODEL.to_string()),
                    base_url: base_url.trim_end_matches('/').to_string(),
                    api_key: file
                        .api_key
                        .as_ref()
                        .map(usable_api_key)
                        .transpose()?
                        .flatten(),
                })
            }
        }
    }
}

fn require_within<T: PartialOrd + std::fmt::Display>(
    key: &str,
    value: &T,
    limits: &RangeInclusive<T>,
) -> Result<(), String> {
    if limits.contains(value) {
        return Ok(());
    }
    Err(format!(
        "`{key}` must be from {} to {}",
        limits.start(),
        limits.end()
    ))
}

// Ignoring `base_url` would send text meant for a local server to a cloud model.
fn cli_path(file: &ConfigFile) -> Result<Option<String>, String> {
    for (key, is_set) in [
        ("base_url", file.base_url.is_some()),
        ("api_key", file.api_key.is_some()),
    ] {
        if is_set {
            return Err(format!("`{key}` needs provider = \"openai-compat\""));
        }
    }
    let bin = file.provider_bin.as_deref();
    bin.map(|bin| non_blank(bin).ok_or("`provider_bin` must not be empty".to_string()))
        .transpose()
}

// A String field would make the TOML parser's error show the value.
fn usable_api_key(value: &toml::Value) -> Result<Option<String>, String> {
    let key = value
        .as_str()
        .map(str::trim)
        .filter(|key| key.chars().all(|c| c.is_ascii_graphic()))
        .ok_or("`api_key` must be in quotes and have no spaces or line breaks")?;
    Ok(non_blank(key))
}

fn non_blank(value: &str) -> Option<String> {
    let value = value.trim();
    (!value.is_empty()).then(|| value.to_string())
}

#[derive(Debug, Error)]
pub enum ConfigError {
    #[error("invalid config at {path}: {msg}")]
    Invalid { path: String, msg: String },
    #[error("failed to read config at {path}: {source}")]
    Io {
        path: String,
        #[source]
        source: std::io::Error,
    },
}

pub fn config_path() -> Option<PathBuf> {
    paths::existing_or_preferred_path(CONFIG_FILE)
}

pub fn load(path: Option<&Path>) -> Result<Config, ConfigError> {
    let Some(path) = path.filter(|path| paths::is_present(path)) else {
        return Ok(Config::default());
    };
    let contents = std::fs::read_to_string(path).map_err(|source| ConfigError::Io {
        path: path.display().to_string(),
        source,
    })?;
    parse_toml(&contents, &path.display().to_string())
}

fn parse_toml(contents: &str, path_for_errors: &str) -> Result<Config, ConfigError> {
    let invalid = |msg: String| ConfigError::Invalid {
        path: path_for_errors.to_string(),
        msg,
    };
    let file: ConfigFile =
        toml::from_str(contents).map_err(|e| invalid(without_quoting(&e, contents)))?;
    file.try_into().map_err(invalid)
}

// The error's own text quotes the line, which may hold the API key, and errors end up in a log.
fn without_quoting(error: &toml::de::Error, contents: &str) -> String {
    let message = error.message();
    let Some(span) = error.span() else {
        return message.to_string();
    };
    let before = &contents.as_bytes()[..span.start];
    let line = 1 + before.iter().filter(|&&byte| byte == b'\n').count();
    format!("line {line}: {message}")
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write as _;

    fn claude(model: &str, bin: Option<&str>) -> ProviderConfig {
        ProviderConfig::Claude {
            model: model.to_string(),
            bin: bin.map(String::from),
        }
    }

    fn opencode(model: &str, bin: Option<&str>) -> ProviderConfig {
        ProviderConfig::Opencode {
            model: model.to_string(),
            bin: bin.map(String::from),
        }
    }

    fn codex(model: &str, bin: Option<&str>) -> ProviderConfig {
        ProviderConfig::Codex {
            model: model.to_string(),
            bin: bin.map(String::from),
        }
    }

    fn openai_compat(model: &str, base_url: &str) -> ProviderConfig {
        ProviderConfig::OpenAICompat {
            model: model.to_string(),
            base_url: base_url.to_string(),
            api_key: None,
        }
    }

    fn lm_studio() -> ProviderConfig {
        openai_compat("qwen/qwen3-4b-2507", "http://localhost:1234/v1")
    }

    #[test]
    fn missing_file_returns_defaults() {
        let dir = tempfile::tempdir().unwrap();
        let missing = dir.path().join("config.toml");
        let cfg = load(Some(&missing)).unwrap();
        assert_eq!(cfg.provider, lm_studio());
        assert_eq!(cfg.timeout, Duration::from_secs(25));
        assert_eq!(cfg.max_input_chars, 8_000);
    }

    #[test]
    fn valid_config_parses() {
        let toml = r#"
provider = "openai-compat"
model = "llama3"
base_url = "http://localhost:11434/v1/"
timeout_secs = 20
max_input_chars = 2000
"#;
        let cfg = parse_toml(toml, "test").unwrap();
        assert_eq!(
            cfg,
            Config {
                provider: ProviderConfig::OpenAICompat {
                    model: "llama3".to_string(),
                    base_url: "http://localhost:11434/v1".to_string(),
                    api_key: None,
                },
                timeout: Duration::from_secs(20),
                max_input_chars: 2000,
            }
        );
    }

    #[test]
    fn invalid_config_errors_clearly() {
        let bad = "provider = [unclosed\n";
        let err = parse_toml(bad, "/tmp/fake.toml").unwrap_err();
        let msg = err.to_string();
        assert!(msg.contains("/tmp/fake.toml"), "got: {msg}");
        assert!(msg.contains("invalid config"), "got: {msg}");
    }

    #[test]
    fn invalid_values_rejected() {
        let err = parse_toml("timeout_secs = 0", "p").unwrap_err().to_string();
        assert!(err.contains("timeout_secs"), "got: {err}");
    }

    #[test]
    fn values_outside_their_limits_are_rejected() {
        for (toml, key) in [
            ("timeout_secs = 601", "timeout_secs"),
            ("max_input_chars = 0", "max_input_chars"),
            ("max_input_chars = 50001", "max_input_chars"),
            (
                "provider = \"claude\"\nprovider_bin = \" \"",
                "provider_bin",
            ),
        ] {
            let err = parse_toml(toml, "p").expect_err(toml).to_string();
            assert!(err.contains(key), "{toml}: {err}");
        }
        for toml in ["timeout_secs = 600", "max_input_chars = 50000"] {
            parse_toml(toml, "p").expect(toml);
        }
    }

    #[test]
    fn a_key_of_another_provider_is_rejected_instead_of_ignored() {
        for (toml, message) in [
            (
                "provider = \"claude\"\nbase_url = \"http://localhost:1234/v1\"",
                "`base_url` needs provider = \"openai-compat\"",
            ),
            (
                "provider = \"codex\"\nbase_url = \"http://localhost:1234/v1\"",
                "`base_url` needs provider = \"openai-compat\"",
            ),
            (
                "provider = \"openai-compat\"\nmodel = \"m\"\nbase_url = \"http://localhost/v1\"\nprovider_bin = \"claude\"",
                "`provider_bin` does not apply to provider = \"openai-compat\"",
            ),
            (
                "provider = \"claude\"\napi_key = \"sk-secret\"",
                "`api_key` needs provider = \"openai-compat\"",
            ),
        ] {
            let err = parse_toml(toml, "p").expect_err(toml).to_string();
            assert!(err.contains(message), "{toml}: {err}");
        }
    }

    #[test]
    fn misspelled_key_is_rejected_instead_of_ignored() {
        let err = parse_toml("modle = \"sonnet\"", "p")
            .unwrap_err()
            .to_string();
        assert!(err.contains("unknown field `modle`"), "got: {err}");
    }

    #[test]
    fn model_and_server_default_to_the_providers_own() {
        for (toml, provider) in [
            ("", lm_studio()),
            ("provider = \"openai-compat\"", lm_studio()),
            ("model = \" \"\nbase_url = \" \"", lm_studio()),
            ("api_key = \" \"", lm_studio()),
            (
                "model = \"llama3\"",
                openai_compat("llama3", "http://localhost:1234/v1"),
            ),
            (
                "base_url = \"http://localhost:11434/v1\"",
                openai_compat("qwen/qwen3-4b-2507", "http://localhost:11434/v1"),
            ),
            ("provider = \"claude\"", claude("sonnet", None)),
            (
                "provider = \"opencode\"\nmodel = \" \"",
                opencode("opencode/glm-5.3-flash#low", None),
            ),
            ("provider = \"codex\"", codex("gpt-6-luna", None)),
        ] {
            assert_eq!(parse_toml(toml, "p").expect(toml).provider, provider);
        }
    }

    #[test]
    fn load_invalid_file_errors() {
        let mut f = tempfile::NamedTempFile::new().unwrap();
        writeln!(f, "timeout_secs = 0").unwrap();
        let err = load(Some(f.path())).unwrap_err().to_string();
        assert!(err.contains("invalid config"), "got: {err}");
    }

    #[test]
    fn provider_bin_optional_defaults_to_none() {
        let cfg = parse_toml("provider = \"opencode\"\nmodel = \"x/y\"", "p").unwrap();
        assert_eq!(cfg.provider, opencode("x/y", None));
        let cfg = parse_toml(
            "provider = \"claude\"\nprovider_bin = \"/opt/homebrew/bin/claude\"",
            "p",
        )
        .unwrap();
        assert_eq!(
            cfg.provider,
            claude("sonnet", Some("/opt/homebrew/bin/claude"))
        );
    }
}
