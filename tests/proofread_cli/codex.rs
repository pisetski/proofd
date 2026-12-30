use crate::support::{FakeHome, has_pair, lines, text};
use std::path::Path;

fn codex_home(on_run: &str, extra_config: &str) -> FakeHome {
    FakeHome::with_cli_stub("codex", "gpt-x", on_run, extra_config)
}

const RECORD_CODEX_CALL: &str = r#"printf '%s\n' "$@" > "$HOME/args.txt"
cat > "$HOME/stdin.txt"
for arg in "$@"; do
  case "$arg" in model_catalog_json=*)
    catalog="${arg#model_catalog_json=\"}"
    catalog="${catalog%\"}"
    printf '%s' "$catalog" > "$HOME/catalog-path.txt"
    cp "$catalog" "$HOME/catalog.json" ;;
  esac
done"#;

#[test]
fn codex_gets_the_text_on_stdin_and_only_its_reply_is_printed() {
    let home = codex_home(
        &format!(
            r#"{RECORD_CODEX_CALL}
echo '{{"type":"thread.started","thread_id":"1"}}'
echo '{{"type":"item.completed","item":{{"type":"reasoning","text":"Fix a typo"}}}}'
echo '{{"type":"item.completed","item":{{"type":"error","message":"a warning"}}}}'
echo '{{"type":"item.completed","item":{{"type":"agent_message","text":"This is a sentence."}}}}'
echo '{{"type":"item.completed","item":{{"type":"reasoning","text":"Done"}}}}'
echo '{{"type":"turn.completed","usage":{{"input_tokens":47}}}}'"#
        ),
        "timeout_secs = 10",
    );

    let out = home.proofread("This is an sentence.");

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    assert_eq!(text(&out.stdout), "This is a sentence.");
    let stdin = std::fs::read_to_string(home.path("stdin.txt")).unwrap();
    assert!(stdin.contains("This is an sentence."), "stdin: {stdin}");
    let args = lines(home.path("args.txt"));
    assert!(!args.iter().any(|arg| arg.contains("This is an sentence")));
}

// tests/real_clis.rs checks that these settings leave a real codex no tools.
#[test]
fn codex_runs_without_tools_or_the_users_own_setup() {
    let home = codex_home(
        &format!(
            r#"{RECORD_CODEX_CALL}
echo '{{"type":"item.completed","item":{{"type":"agent_message","text":"Fixed."}}}}'"#
        ),
        "timeout_secs = 10",
    );

    let out = home.proofread("Fixd.");

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    let args = lines(home.path("args.txt"));
    assert_eq!(args[0], "exec");
    assert_eq!(args.last().unwrap(), "-");
    for flag in [
        "--ephemeral",
        "--ignore-user-config",
        "--ignore-rules",
        "--strict-config",
        "--skip-git-repo-check",
        "--json",
    ] {
        assert!(args.contains(&flag.to_string()), "missing {flag}: {args:?}");
    }
    assert!(has_pair(&args, "--sandbox", "read-only"), "{args:?}");
    assert!(has_pair(&args, "--model", "gpt-x"), "{args:?}");
    for feature in [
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
    ] {
        assert!(has_pair(&args, "--disable", feature), "{feature}: {args:?}");
    }
    for setting in [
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
        "analytics.enabled=false",
    ] {
        assert!(has_pair(&args, "-c", setting), "{setting}: {args:?}");
    }

    let catalog: serde_json::Value =
        serde_json::from_str(&std::fs::read_to_string(home.path("catalog.json")).unwrap()).unwrap();
    let model = &catalog["models"][0];
    assert_eq!(model["slug"], "gpt-x");
    assert_eq!(model["tool_mode"], "direct");
    assert_eq!(model["shell_type"], "disabled");
    assert_eq!(model["apply_patch_tool_type"], serde_json::Value::Null);
    assert_eq!(model["multi_agent_version"], serde_json::Value::Null);
    assert_eq!(model["experimental_supported_tools"], serde_json::json!([]));
    assert_eq!(model["supports_search_tool"], false);
    assert_eq!(model["default_reasoning_summary"], "none");
    let prompt = model["base_instructions"].as_str().unwrap();
    assert!(prompt.contains("proofread"), "prompt: {prompt}");

    let catalog_path = std::fs::read_to_string(home.path("catalog-path.txt")).unwrap();
    assert!(
        !Path::new(&catalog_path).exists(),
        "{catalog_path} was left behind"
    );
}

#[test]
fn codex_stops_at_once_when_it_cannot_go_on_or_reaches_for_a_tool() {
    for (event, reason) in [
        (
            r#"{"type":"error","message":"The model is not supported"}"#,
            "The model is not supported",
        ),
        (
            r#"{"type":"turn.failed","error":{"message":"usage limit reached"}}"#,
            "usage limit reached",
        ),
        (
            r#"{"type":"error","message":"Reconnecting... 2/5 (unexpected status 401 Unauthorized: Missing bearer)"}"#,
            "401 Unauthorized",
        ),
        (
            r#"{"type":"error","message":"Reconnecting... waiting for network (Connection failed)"}"#,
            "waiting for network",
        ),
        (
            r#"{"type":"item.started","item":{"type":"command_execution","command":"ls"}}"#,
            "tried to use a tool: command_execution",
        ),
        (
            r#"{"type":"item.completed","item":{"type":"file_change","status":"completed"}}"#,
            "tried to use a tool: file_change",
        ),
    ] {
        let home = codex_home(
            &format!("cat >/dev/null\necho '{event}'\nexec sleep 30"),
            "timeout_secs = 20",
        );

        let out = home.proofread("some text");

        assert_eq!(out.status.code(), Some(86), "{event}");
        assert_eq!(text(&out.stdout), "");
        assert!(text(&out.stderr).contains(reason), "{}", text(&out.stderr));
    }
}

#[test]
fn codex_looks_for_the_login_where_the_users_config_keeps_it() {
    let setting = "cli_auth_credentials_store=\"keyring\"";
    let config = "model = \"other\"\ncli_auth_credentials_store = \"keyring\"\n";
    let reply = format!(
        r#"{RECORD_CODEX_CALL}
echo '{{"type":"item.completed","item":{{"type":"agent_message","text":"Fixed."}}}}'"#
    );
    for (config_dir, env) in [(".codex", None), ("moved", Some("CODEX_HOME"))] {
        let home = codex_home(&reply, "timeout_secs = 10");
        std::fs::create_dir(home.path(config_dir)).unwrap();
        std::fs::write(home.path(config_dir).join("config.toml"), config).unwrap();
        let moved = home.path(config_dir).display().to_string();
        let env: Vec<(&str, &str)> = env.map(|name| (name, moved.as_str())).into_iter().collect();

        let out = home.proofread_with_env("Fixd.", &env);

        assert!(out.status.success(), "stderr: {}", text(&out.stderr));
        let args = lines(home.path("args.txt"));
        assert!(has_pair(&args, "-c", setting), "{config_dir}: {args:?}");
    }

    let home = codex_home(&reply, "timeout_secs = 10");
    let out = home.proofread("Fixd.");
    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    let args = lines(home.path("args.txt"));
    assert!(!args.iter().any(|arg| arg.contains("cli_auth")), "{args:?}");
}

#[test]
fn codex_may_reconnect_before_it_replies() {
    let home = codex_home(
        r#"cat >/dev/null
echo '{"type":"error","message":"Reconnecting... 1/5 (stream disconnected)"}'
echo '{"type":"item.completed","item":{"type":"agent_message","text":"Fixed."}}'"#,
        "timeout_secs = 10",
    );

    let out = home.proofread("Fixd.");

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    assert_eq!(text(&out.stdout), "Fixed.");
}
