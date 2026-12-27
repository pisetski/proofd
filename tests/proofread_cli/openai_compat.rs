use crate::server::{serve_one_request, serve_requests};
use crate::support::{FakeHome, failure_pill_shown_for, text};
use std::net::TcpListener;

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
fn openai_compat_sends_the_api_key_and_logs_neither_it_nor_the_text() {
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
    for secret in ["sk-secret", "this are a sentense", "This is a sentence."] {
        assert!(!stderr.contains(secret), "stderr: {stderr}");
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

#[test]
fn a_reply_the_server_cut_off_is_a_failure_not_a_correction() {
    let (base_url, server) = serve_one_request("200 OK", &chat_reply("This is a sent", "length"));

    let out = FakeHome::with_openai_server(&base_url).proofread("this are a sentense");
    server.join().unwrap();

    assert_eq!(text(&out.stdout), "");
    assert!(
        text(&out.stderr).contains("reply was cut off"),
        "stderr: {}",
        text(&out.stderr)
    );
    assert_eq!(failure_pill_shown_for(&out), "Provider error");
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
