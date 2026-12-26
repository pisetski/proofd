#![cfg(target_os = "macos")]

use std::os::unix::fs::{PermissionsExt, symlink};
use std::path::PathBuf;
use std::process::Command;
use tempfile::TempDir;

const INSTALLER: &str = include_str!("../contrib/install.sh");
const ANSWER_EACH_PROMPT: &str = r#"
set timeout 10
set answers [lrange $argv 1 end]
spawn -noecho /bin/bash -c [lindex $argv 0]
expect {
    "Choice \\\[1\\\]: " {
        if {[llength $answers] == 0} { exit 98 }
        send "[lindex $answers 0]\r"
        set answers [lrange $answers 1 end]
        exp_continue
    }
    timeout { exit 99 }
    eof
}
exit [lindex [wait] 3]
"#;
const WITHOUT_A_TERMINAL: &str = "use POSIX; POSIX::setsid() > 0 or die; exec @ARGV";
const MENU: &str = "Which model should proofd use?";

fn set_up_model_only() -> String {
    let definitions = INSTALLER
        .trim_end()
        .strip_suffix("main \"$@\"")
        .expect("install.sh ends by running main");
    format!("{definitions}\nset_up_model")
}

struct Installer {
    home: TempDir,
}

impl Installer {
    fn new() -> Self {
        let installer = Self {
            home: tempfile::tempdir().unwrap(),
        };
        installer.add_command("uname", "echo arm64");
        installer
    }

    fn add_command(&self, name: &str, script: &str) {
        let path = self.path(&format!("bin/{name}"));
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(&path, format!("#!/bin/sh\n{script}\n")).unwrap();
        std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();
    }

    fn path(&self, rel: &str) -> PathBuf {
        self.home.path().join(rel)
    }

    fn no_choice_message(&self) -> String {
        format!(
            "No model chosen, so proofd will use a local server. To change it, edit {}.",
            self.path(".config/proofd/config.toml").display()
        )
    }

    fn config(&self) -> Option<String> {
        std::fs::read_to_string(self.path(".config/proofd/config.toml")).ok()
    }

    fn set_up_model_answering(&self, answers: &[&str]) -> String {
        let script = self.path("answer.exp");
        std::fs::write(&script, ANSWER_EACH_PROMPT).unwrap();
        self.run(
            Command::new("/usr/bin/expect")
                .arg(script)
                .arg(set_up_model_only())
                .args(answers),
        )
    }

    fn set_up_model_without_a_terminal(&self) -> String {
        self.run(
            Command::new("/usr/bin/perl")
                .args(["-e", WITHOUT_A_TERMINAL, "/bin/bash", "-c"])
                .arg(set_up_model_only()),
        )
    }

    fn run(&self, command: &mut Command) -> String {
        let out = command
            .current_dir(env!("CARGO_MANIFEST_DIR"))
            .env("HOME", self.home.path())
            .env("XDG_CONFIG_HOME", self.path("xdg"))
            .env(
                "PATH",
                format!("{}:/usr/bin:/bin", self.path("bin").display()),
            )
            .output()
            .unwrap();
        let output = String::from_utf8_lossy(&out.stdout).into_owned()
            + &String::from_utf8_lossy(&out.stderr);
        assert!(out.status.success(), "output: {output}");
        output
    }
}

#[test]
fn a_choice_saves_the_default_model_of_that_provider_and_says_it_is_a_recommendation() {
    for (answers, provider, model, message) in [
        (
            &[""][..],
            "openai-compat",
            "qwen/qwen3-4b-2507",
            "Qwen3 4B is recommended. To use any other local model, change it in that file.",
        ),
        (
            &["1"],
            "openai-compat",
            "qwen/qwen3-4b-2507",
            "Qwen3 4B is recommended. To use any other local model, change it in that file.",
        ),
        (
            &["2"],
            "claude",
            "sonnet",
            "Claude Sonnet is recommended. To use any other Claude model, change it in that file.",
        ),
        (
            &["3"],
            "opencode",
            "opencode/glm-5.3-flash#low",
            "GLM-5.3 Flash is recommended. To use any other OpenCode model, change it in that file.",
        ),
        (
            &["9", "claude", "2"],
            "claude",
            "sonnet",
            "Claude Sonnet is recommended. To use any other Claude model, change it in that file.",
        ),
    ] {
        let installer = Installer::new();

        let output = installer.set_up_model_answering(answers);

        assert!(output.contains(MENU), "answers {answers:?}: {output}");
        assert!(output.contains(message), "answers {answers:?}: {output}");
        let config = installer.config().unwrap();
        for line in [
            format!("provider = \"{provider}\""),
            format!("model = \"{model}\""),
        ] {
            assert!(config.lines().any(|l| l == line), "{config}");
        }
        assert!(
            !config.contains("recommended"),
            "an update can't correct a saved recommendation: {config}"
        );
        assert_eq!(
            config.contains("# Models that reason first can be too slow.\n"),
            provider == "openai-compat",
            "{config}"
        );

        let only_provider = installer.path("only-provider.toml");
        std::fs::write(&only_provider, format!("provider = \"{provider}\"")).unwrap();
        assert_eq!(
            proofd_lib::config::load(Some(&installer.path(".config/proofd/config.toml"))).unwrap(),
            proofd_lib::config::load(Some(&only_provider)).unwrap(),
            "the installer and proofd recommend different models"
        );
    }
}

#[test]
fn an_existing_config_is_kept_without_asking() {
    for folder in [".config", "Library/Application Support"] {
        let installer = Installer::new();
        let config = installer.path(folder).join("proofd/config.toml");
        std::fs::create_dir_all(config.parent().unwrap()).unwrap();
        std::fs::write(&config, "model = \"mine\"").unwrap();

        let output = installer.set_up_model_answering(&["2"]);

        assert!(!output.contains(MENU), "{folder}: {output}");
        assert!(
            output.contains(config.to_str().unwrap()),
            "{folder}: {output}"
        );
        assert_eq!(
            std::fs::read_to_string(&config).unwrap(),
            "model = \"mine\""
        );
        assert!(folder == ".config" || installer.config().is_none());
    }
}

#[test]
fn a_config_the_services_menu_cannot_see_does_not_count() {
    let installer = Installer::new();
    let terminal_only = installer.path("xdg/proofd/config.toml");
    std::fs::create_dir_all(terminal_only.parent().unwrap()).unwrap();
    std::fs::write(&terminal_only, "model = \"mine\"").unwrap();

    installer.set_up_model_answering(&["2"]);

    assert!(
        installer
            .config()
            .is_some_and(|config| config.starts_with("provider = \"claude\"\n"))
    );
    assert_eq!(
        std::fs::read_to_string(&terminal_only).unwrap(),
        "model = \"mine\""
    );
}

#[test]
fn a_choice_that_cannot_be_saved_does_not_stop_the_installer() {
    let installer = Installer::new();
    std::fs::create_dir(installer.path(".config")).unwrap();
    symlink(installer.path("gone"), installer.path(".config/proofd")).unwrap();

    let output = installer.set_up_model_answering(&["1"]);

    assert!(!output.contains("Saved your choice"), "{output}");
    assert!(output.contains("provider = \"openai-compat\""), "{output}");
    assert!(
        output.contains("model = \"qwen/qwen3-4b-2507\""),
        "{output}"
    );
}

#[test]
fn a_broken_link_to_the_config_is_kept() {
    let installer = Installer::new();
    std::fs::create_dir_all(installer.path(".config/proofd")).unwrap();
    symlink(
        installer.path("gone"),
        installer.path(".config/proofd/config.toml"),
    )
    .unwrap();

    let output = installer.set_up_model_answering(&["2"]);

    assert!(!output.contains(MENU), "{output}");
    assert!(!installer.path("gone").exists());
}

#[test]
fn without_a_terminal_it_asks_nothing_and_saves_nothing() {
    let installer = Installer::new();

    let output = installer.set_up_model_without_a_terminal();

    assert_eq!(output, installer.no_choice_message() + "\n");
    assert_eq!(installer.config(), None);
}

#[test]
fn ctrl_d_at_the_menu_saves_nothing_and_says_so() {
    let installer = Installer::new();

    let output = installer.set_up_model_answering(&["\u{4}"]);

    assert!(output.contains(MENU), "{output}");
    assert!(output.contains(&installer.no_choice_message()), "{output}");
    assert_eq!(installer.config(), None);
}

#[test]
fn an_intel_mac_is_not_sent_to_lm_studio() {
    let installer = Installer::new();
    installer.add_command("uname", "echo x86_64");

    let output = installer.set_up_model_answering(&[""]);

    assert!(!output.contains("Local, in LM Studio"), "{output}");
    assert!(output.contains("1) Local"), "{output}");
}

#[test]
fn a_missing_cli_is_reported() {
    let missing = "isn't on your PATH";
    let installer = Installer::new();
    let output = installer.set_up_model_answering(&["2"]);
    assert!(output.contains(missing), "{output}");

    let installer = Installer::new();
    installer.add_command("claude", "exit 0");
    let output = installer.set_up_model_answering(&["2"]);
    assert!(!output.contains(missing), "{output}");
}
