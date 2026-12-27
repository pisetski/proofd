use crate::support::{FakeHome, GUI_APP_PATH, lines, reply_of, text, write_executable};
use std::path::Path;

pub fn node_stub_answering(reply: &str) -> String {
    format!("#!/bin/sh\ncat >/dev/null\necho '{reply}'\n")
}

pub const CLI_NEEDING_NODE_BESIDE_IT: &str = "#!/usr/bin/env node\n";

#[test]
fn a_cli_started_from_the_services_menu_finds_the_node_beside_it() {
    let home = FakeHome::with_config("");
    let bin = home.path("npm/bin");
    write_executable(bin.join("claude"), CLI_NEEDING_NODE_BESIDE_IT);
    write_executable(bin.join("node"), &node_stub_answering("Fixed."));
    home.write_config(&format!(
        "provider = \"claude\"\nprovider_bin = \"{}\"\ntimeout_secs = 10",
        bin.join("claude").display()
    ));

    let out = home.proofread_with_env("fixd", &[("PATH", GUI_APP_PATH)]);

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    assert_eq!(text(&out.stdout), "Fixed.");
}

#[test]
fn a_cli_on_the_path_is_found_by_its_provider_or_by_the_name_in_provider_bin() {
    for (cli, setting) in [
        ("claude", ""),
        ("my-claude", "provider_bin = \"my-claude\""),
    ] {
        let home = FakeHome::with_config(&format!(
            "provider = \"claude\"\ntimeout_secs = 10\n{setting}"
        ));
        write_executable(
            home.path("tools").join(cli),
            "#!/bin/sh\ncat >/dev/null\necho Fixed.\n",
        );
        let path = format!("{}:{GUI_APP_PATH}", home.path("tools").display());

        let out = home.proofread_with_env("fixd", &[("PATH", &path)]);

        assert_eq!(
            text(&out.stdout),
            "Fixed.",
            "{cli}, stderr: {}",
            text(&out.stderr)
        );
    }
}

#[test]
fn a_provider_bin_missing_from_the_path_is_reported_with_that_path() {
    let home = FakeHome::with_config("provider = \"claude\"\nprovider_bin = \"my-claude\"");

    let out = home.proofread("some text");

    assert_eq!(
        text(&out.stderr),
        format!(
            "proofd: cannot start provider: provider_bin \"my-claude\" not found on PATH ({GUI_APP_PATH})\n"
        )
    );
}

// proofd looks here before the home, so a CLI installed here would answer instead of the stub.
const SYSTEM_INSTALL_DIRS: [&str; 5] = [
    "/opt/homebrew/bin",
    "/usr/local/bin",
    "/opt/local/bin",
    "/usr/bin",
    "/bin",
];

#[test]
fn a_cli_in_the_newest_nvm_node_is_found_without_provider_bin() {
    let provider = ["claude", "codex", "opencode"]
        .into_iter()
        .find(|cli| {
            !SYSTEM_INSTALL_DIRS
                .iter()
                .any(|dir| Path::new(dir).join(cli).exists())
        })
        .expect("a provider CLI that is not installed for all users of this Mac");
    let home = FakeHome::with_config(&format!("provider = \"{provider}\"\ntimeout_secs = 10"));
    let versions = home.path(".config/nvm/versions/node");
    for (version, reply) in [
        ("v9.11.2", "Old."),
        ("v24.9.0", "Fixed."),
        ("v10.0.0", "Old."),
        ("v18.20.4", "Old."),
        ("not-a-version", "Old."),
    ] {
        let bin = versions.join(version).join("bin");
        write_executable(bin.join(provider), CLI_NEEDING_NODE_BESIDE_IT);
        write_executable(
            bin.join("node"),
            &node_stub_answering(&reply_of(provider, reply)),
        );
    }
    std::fs::create_dir(versions.join("v99.0.0")).unwrap();

    let out = home.proofread("fixd");

    assert!(out.status.success(), "stderr: {}", text(&out.stderr));
    assert_eq!(text(&out.stdout), "Fixed.");
}

#[test]
fn a_cli_finds_programs_beside_it_then_on_the_path_then_where_tools_are_installed() {
    let home = FakeHome::with_claude_stub(
        "printf '%s' \"$PATH\" > \"$HOME/path.txt\"\ncat >/dev/null\necho Fixed.",
    );
    let newest_node = ".nvm/versions/node/v25.2.1/bin";
    std::fs::create_dir_all(home.path(newest_node)).unwrap();

    home.proofread("fixd");

    let path = std::fs::read_to_string(home.path("path.txt")).unwrap();
    let beside_it = home.dir.path().display();
    let install_dirs = path
        .strip_prefix(&format!("{beside_it}:{GUI_APP_PATH}:"))
        .unwrap_or_else(|| panic!("PATH: {path}"));
    let install_dirs: Vec<&Path> = install_dirs.split(':').map(Path::new).collect();
    for expected in [
        ".local/bin",
        ".npm-global/bin",
        ".volta/bin",
        ".local/share/mise/shims",
        ".asdf/shims",
        newest_node,
    ] {
        assert!(
            install_dirs.contains(&home.path(expected).as_path()),
            "missing {expected}: {path}"
        );
    }
    assert!(
        install_dirs.contains(&Path::new("/opt/homebrew/bin")),
        "{path}"
    );
}

#[test]
fn the_provider_runs_in_an_empty_folder() {
    let home = FakeHome::with_claude_stub(
        "pwd > \"$HOME/cwd.txt\"\nls -A > \"$HOME/files.txt\"\ncat >/dev/null\necho Fixed.",
    );

    home.proofread("fixd");

    let cwd = lines(home.path("cwd.txt")).remove(0);
    assert!(cwd.ends_with("proofd/cli-sandbox"), "cwd: {cwd}");
    assert_eq!(lines(home.path("files.txt")), Vec::<String>::new());
}

#[test]
fn without_its_empty_folder_the_provider_does_not_run() {
    for provider in ["claude", "opencode", "codex"] {
        let home = FakeHome::with_cli_stub(provider, "m", "touch \"$HOME/called\"", "");
        std::fs::create_dir(home.path("Library")).unwrap();
        std::fs::write(home.path("Library/Caches"), "a file, not a folder").unwrap();

        let out = home.proofread("some text");

        assert!(!out.status.success(), "{provider}");
        assert!(!home.path("called").exists(), "{provider} ran");
        assert!(
            text(&out.stderr).contains("Library/Caches/proofd/cli-sandbox"),
            "stderr: {}",
            text(&out.stderr)
        );
    }
}

#[test]
fn provider_bin_may_start_with_a_tilde() {
    let home = FakeHome::with_config("provider = \"claude\"\nprovider_bin = \"~/tools/claude\"");
    write_executable(
        home.path("tools/claude"),
        "#!/bin/sh\ncat >/dev/null\necho Fixed.\n",
    );

    let out = home.proofread("fixd");

    assert_eq!(text(&out.stdout), "Fixed.", "stderr: {}", text(&out.stderr));
}
