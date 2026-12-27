mod claude;
mod cli_process;
mod cli_resolver;
mod codex;
mod openai_compat;
mod opencode;
mod opencode_sessions;
mod opencode_version;

use crate::config::ProviderConfig;
use claude::ClaudeCli;
use codex::CodexCli;
use openai_compat::OpenAICompat;
use opencode::OpencodeCli;
use std::time::Duration;
use thiserror::Error;

pub use opencode_sessions::{FORGET_SESSIONS_FLAG, forget_sessions};

#[derive(Debug, Error)]
pub enum ProviderError {
    #[error("provider timed out after {0:?}")]
    Timeout(Duration),
    #[error("provider failed: {0}")]
    Failed(String),
    #[error("cannot start provider: {0}")]
    CannotStart(String),
    #[error("cannot reach provider: {0}")]
    Unreachable(String),
}

pub trait Provider: Send + Sync {
    fn complete(
        &self,
        system: &str,
        user: &str,
    ) -> impl Future<Output = Result<String, ProviderError>> + Send;
}

#[derive(Debug)]
pub enum AnyProvider {
    Claude(ClaudeCli),
    Opencode(OpencodeCli),
    Codex(CodexCli),
    OpenAICompat(OpenAICompat),
}

impl AnyProvider {
    pub fn from_config(config: ProviderConfig) -> Self {
        match config {
            ProviderConfig::Claude { model, bin } => Self::Claude(ClaudeCli { model, bin }),
            ProviderConfig::Opencode { model, bin } => Self::Opencode(OpencodeCli { model, bin }),
            ProviderConfig::Codex { model, bin } => Self::Codex(CodexCli { model, bin }),
            ProviderConfig::OpenAICompat {
                model,
                base_url,
                api_key,
            } => Self::OpenAICompat(OpenAICompat {
                model,
                base_url,
                api_key,
                client: reqwest::Client::builder()
                    .no_proxy()
                    .build()
                    .expect("an HTTP client without proxies"),
            }),
        }
    }
}

impl Provider for AnyProvider {
    async fn complete(&self, system: &str, user: &str) -> Result<String, ProviderError> {
        match self {
            Self::Claude(claude) => claude.complete(system, user).await,
            Self::Opencode(opencode) => opencode.complete(system, user).await,
            Self::Codex(codex) => codex.complete(system, user).await,
            Self::OpenAICompat(server) => server.complete(system, user).await,
        }
    }
}
