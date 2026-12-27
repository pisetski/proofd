use super::{Provider, ProviderError};
use std::time::Instant;

const LOW_TEMPERATURE_FOR_MINIMAL_EDITS: f64 = 0.2;

#[derive(Debug, Clone)]
pub struct OpenAICompat {
    pub model: String,
    pub base_url: String,
    pub api_key: Option<String>,
    pub client: reqwest::Client,
}

impl OpenAICompat {
    async fn post(&self, body: &serde_json::Value) -> Result<reqwest::Response, ProviderError> {
        let url = format!("{}/chat/completions", self.base_url);
        let mut request = self.client.post(&url).json(body);
        if let Some(api_key) = &self.api_key {
            request = request.bearer_auth(api_key);
        }
        let resp = request
            .send()
            .await
            .map_err(|e| ProviderError::Unreachable(format!("openai-compat request: {e}")))?;
        let status = resp.status();
        if status.is_success() {
            return Ok(resp);
        }
        let mut reason = resp.text().await.unwrap_or_default();
        if let Some(api_key) = &self.api_key {
            reason = reason.replace(api_key, "<api_key>");
        }
        Err(ProviderError::Failed(format!(
            "openai-compat {status}: {}",
            reason.trim()
        )))
    }
}

impl Provider for OpenAICompat {
    async fn complete(&self, system: &str, user: &str) -> Result<String, ProviderError> {
        let total = Instant::now();
        let mut body = serde_json::json!({
            "model": self.model,
            "messages": [
                {"role": "system", "content": system},
                {"role": "user", "content": user},
            ],
        });
        let without_temperature = body.clone();
        body["temperature"] = LOW_TEMPERATURE_FOR_MINIMAL_EDITS.into();
        let send = Instant::now();
        let resp = match self.post(&body).await {
            // OpenAI's reasoning models refuse any temperature but their own.
            Err(ProviderError::Failed(reason)) if reason.contains("temperature") => {
                self.post(&without_temperature).await?
            }
            first_try => first_try?,
        };
        let send_ms = send.elapsed().as_millis();
        let decode = Instant::now();
        let value: serde_json::Value = resp
            .json()
            .await
            .map_err(|e| ProviderError::Unreachable(format!("openai-compat decode: {e}")))?;
        tracing::debug!(
            "openai-compat timings send={send_ms}ms decode={}ms total={}ms model={}",
            decode.elapsed().as_millis(),
            total.elapsed().as_millis(),
            self.model,
        );
        if value
            .pointer("/choices/0/finish_reason")
            .and_then(|r| r.as_str())
            == Some("length")
        {
            return Err(ProviderError::Failed(
                "openai-compat: the reply was cut off at the server's token limit".to_string(),
            ));
        }
        let content = value
            .pointer("/choices/0/message/content")
            .and_then(|c| c.as_str())
            .unwrap_or_default();
        Ok(content.to_string())
    }
}
