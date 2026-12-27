use crate::support::{FakeHome, failure_pill_shown_for, text};
use std::os::unix::fs::{PermissionsExt, symlink};
use std::path::PathBuf;
use std::process::Command;

#[test]
fn config_error_is_reported_once_in_plain_words() {
    let out = FakeHome::with_config("timeout_secs = 0").proofread("some text");

    assert_eq!(failure_pill_shown_for(&out), "Check proofd config");
    let stderr = text(&out.stderr);
    assert!(
        stderr.starts_with("proofd: invalid config at "),
        "stderr: {stderr}"
    );
    assert_eq!(stderr.lines().count(), 1, "stderr: {stderr}");
}

#[test]
fn a_mistake_in_the_config_is_reported_without_showing_the_api_key() {
    for mistake in [
        "api_key = sk-secret",
        "api_key = \"sk-secret",
        "apikey = \"sk-secret\"",
        "api_key = \"sk-secret\" timeout_secs = 5",
    ] {
        let home = FakeHome::with_config(&format!("timeout_secs = 10\n{mistake}\n"));

        let out = home.proofread("some text");

        assert_eq!(failure_pill_shown_for(&out), "Check proofd config");
        let stderr = text(&out.stderr);
        assert!(stderr.contains("line 2: "), "{mistake}: {stderr}");
        assert!(!stderr.contains("sk-secret"), "{mistake}: {stderr}");
    }
}

#[test]
fn an_unusable_api_key_is_a_config_error_that_does_not_show_it() {
    for value in ["4921", "[\"4921\"]", "\"49\\n4921\"", "\"4921 4921\""] {
        let home = FakeHome::with_config(&format!(
            "base_url = \"http://127.0.0.1:1/v1\"\napi_key = {value}\n"
        ));

        let out = home.proofread("some text");

        let stderr = text(&out.stderr);
        assert_eq!(
            failure_pill_shown_for(&out),
            "Check proofd config",
            "{value}: {stderr}"
        );
        assert!(stderr.contains("`api_key` must"), "{value}: {stderr}");
        assert!(!stderr.contains("4921"), "{value}: {stderr}");
    }
}

fn home_without_a_config_folder() -> FakeHome {
    let home = FakeHome {
        dir: tempfile::tempdir().unwrap(),
    };
    std::fs::create_dir(home.path("xdg")).unwrap();
    home
}

fn assert_the_config_is_unreadable(home: &FakeHome) {
    let out = home.proofread("helo");

    assert!(
        text(&out.stderr).starts_with("proofd: failed to read config at "),
        "stderr: {}",
        text(&out.stderr)
    );
    assert_eq!(failure_pill_shown_for(&out), "Check proofd config");
}

#[test]
fn a_broken_link_to_the_config_never_gives_way_to_the_defaults() {
    let home = home_without_a_config_folder();
    std::fs::create_dir(home.path("xdg/proofd")).unwrap();
    symlink(home.path("gone"), home.path("xdg/proofd/config.toml")).unwrap();

    assert_the_config_is_unreadable(&home);
}

#[test]
fn a_broken_link_to_the_config_folder_never_gives_way_to_the_defaults() {
    let home = home_without_a_config_folder();
    symlink(home.path("gone"), home.path("xdg/proofd")).unwrap();

    assert_the_config_is_unreadable(&home);
}

struct LockedFolder(PathBuf);

impl LockedFolder {
    fn create(path: PathBuf) -> Self {
        std::fs::create_dir(&path).unwrap();
        std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o000)).unwrap();
        Self(path)
    }
}

impl Drop for LockedFolder {
    fn drop(&mut self) {
        let _ = std::fs::set_permissions(&self.0, std::fs::Permissions::from_mode(0o755));
    }
}

#[test]
fn a_locked_config_folder_never_gives_way_to_the_defaults() {
    let home = home_without_a_config_folder();
    let _locked = LockedFolder::create(home.path("xdg/proofd"));

    assert_the_config_is_unreadable(&home);
}

#[test]
fn a_missing_config_still_uses_the_defaults() {
    let out = home_without_a_config_folder().proofread(&"a".repeat(8_001));

    assert_eq!(failure_pill_shown_for(&out), "Selection too long");
}

#[test]
fn the_config_is_found_in_each_folder_and_the_first_one_wins() {
    let folders = ["xdg", ".config", "Library/Application Support"];
    let home = home_without_a_config_folder();
    for folder in folders.iter().rev() {
        let config = home.path(folder).join("proofd/config.toml");
        std::fs::create_dir_all(config.parent().unwrap()).unwrap();
        std::fs::write(&config, "timeout_secs = 0").unwrap();

        let out = home.proofread("some text");

        let stderr = text(&out.stderr);
        assert!(
            stderr.starts_with(&format!("proofd: invalid config at {}: ", config.display())),
            "{folder}: {stderr}"
        );
    }
}

#[test]
fn the_services_menu_finds_the_config_without_xdg_config_home() {
    let home = home_without_a_config_folder();
    let config = home.path(".config/proofd/config.toml");
    std::fs::create_dir_all(config.parent().unwrap()).unwrap();
    std::fs::write(&config, "max_input_chars = 3").unwrap();

    let out = home
        .proofd()
        .env_remove("XDG_CONFIG_HOME")
        .stdin(std::fs::File::open(&config).unwrap())
        .output()
        .unwrap();

    assert_eq!(failure_pill_shown_for(&out), "Selection too long");
}

#[test]
fn help_links_to_the_settings_in_the_guide() {
    let out = Command::new(env!("CARGO_BIN_EXE_proofd"))
        .arg("--help")
        .output()
        .unwrap();

    let help = text(&out.stdout);
    assert!(
        help.contains("/docs/guide.md#change-the-settings"),
        "help: {help}"
    );
    assert!(include_str!("../../docs/guide.md").contains("\n## Change the settings\n"));
}

#[test]
fn help_shows_the_files_in_use_and_which_are_missing() {
    let home = FakeHome::with_config("");
    let config = home.path("xdg/proofd/config.toml");
    let prompt = home.path("xdg/proofd/proofread.md");

    let help = text(&home.proofd().arg("--help").output().unwrap().stdout);

    let help: Vec<&str> = help.lines().collect();
    let config = format!("config: {}", config.display());
    let prompt = format!("prompt: {} (not found, using defaults)", prompt.display());
    assert!(help.contains(&config.as_str()), "{help:?}");
    assert!(help.contains(&prompt.as_str()), "{help:?}");
}

#[test]
fn a_custom_prompt_replaces_the_built_in_instructions() {
    let home = FakeHome::with_claude_stub(
        "printf '%s\\n' \"$@\" > \"$HOME/args.txt\"\ncat >/dev/null\necho Fixed.",
    );
    std::fs::write(home.path("xdg/proofd/proofread.md"), "Fix spelling only.").unwrap();

    home.proofread("fixd");

    let args = std::fs::read_to_string(home.path("args.txt")).unwrap();
    assert!(args.contains("Fix spelling only."), "args: {args}");
    assert!(!args.contains("You are a careful proofreader"), "{args}");
    assert!(args.contains("Return ONLY the corrected text."), "{args}");
}

#[test]
fn a_blank_custom_prompt_gives_way_to_the_built_in_instructions() {
    let home = FakeHome::with_claude_stub(
        "printf '%s\\n' \"$@\" > \"$HOME/args.txt\"\ncat >/dev/null\necho Fixed.",
    );
    std::fs::write(home.path("xdg/proofd/proofread.md"), " \n").unwrap();

    home.proofread("fixd");

    let args = std::fs::read_to_string(home.path("args.txt")).unwrap();
    assert!(args.contains("You are a careful proofreader"), "{args}");
}
