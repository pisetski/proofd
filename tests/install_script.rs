#![cfg(target_os = "macos")]

use std::os::unix::fs::{PermissionsExt, symlink};
use std::path::{Path, PathBuf};
use std::process::{Command, Output};
use tempfile::TempDir;

const SELECTION_SERVICE: &str =
    "io.github.pisetski.proofd - Proofread Selection - proofreadService";
const CLIPBOARD_SERVICE: &str =
    "io.github.pisetski.proofd - Proofread Clipboard - proofreadClipboardService";
const INSTALLER: &str = include_str!("../contrib/install.sh");
const ANSWER_EACH_PROMPT: &str = r#"
set timeout 10
set answers [lrange $argv 1 end]
spawn -noecho /bin/bash -c [lindex $argv 0]
expect {
    "Choice: " {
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
const NO_CHOICE: &str = "No model chosen, so proofd will use a local one. To change it, edit ~/.config/proofd/config.toml.";
const WITHOUT_A_TERMINAL: &str = "use POSIX; POSIX::setsid() > 0 or die; exec @ARGV";
const RELEASE_URL: &str =
    "https://github.com/pisetski/proofd/releases/latest/download/proofd-arm64.tar.gz";
const LSREGISTER: &str =
    "Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister";
const PROOFD_IN_APP: &str = "Contents/MacOS/proofd";
const PLIST_IN_APP: &str = "Contents/Info.plist";
const NEW_PLIST: &str = include_str!("../macos/Info.plist");
const LOGIN_AGENT_IN_APP: &str = "Contents/Resources/login-agent.plist";
const NEW_LOGIN_AGENT: &str = include_str!("../macos/login-agent.plist");
const LOGIN_AGENT: &str = "Library/LaunchAgents/io.github.pisetski.proofd.plist";
const NEW_PROOFD: &str = "#!/bin/sh\necho new proofd\n";
const MENU: &str = "Which model should proofd use?";
const LOCAL_MODEL: &str = "unsloth/Qwen3-4B-Instruct-2507-GGUF:Q4_K_M";
const LOCAL_MODEL_GUIDE: &str =
    "https://github.com/pisetski/proofd/blob/main/docs/guide.md#set-up-a-local-model";

fn set_up_model_only() -> String {
    let definitions = INSTALLER
        .trim_end()
        .strip_suffix("main \"$@\"")
        .expect("install.sh ends by running main");
    format!("{definitions}\nset_up_model")
}

// These tools change the settings of whoever runs the tests, wherever HOME points.
fn with_system_tools_in(folder: &Path) -> String {
    let script = INSTALLER.replace("/System/Library", &folder.display().to_string());
    assert!(!script.contains("/System/"), "a real system tool would run");
    script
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
        installer.add_command("curl", "exit 7");
        installer
    }

    fn add_command(&self, name: &str, script: &str) {
        self.add_executable(&format!("bin/{name}"), &format!("#!/bin/sh\n{script}\n"));
    }

    fn add_executable(&self, rel: &str, contents: &str) {
        let path = self.path(rel);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(&path, contents).unwrap();
        std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();
    }

    fn path(&self, rel: &str) -> PathBuf {
        self.home.path().join(rel)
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

    fn with_release(app_files: &[(&str, &str)]) -> Self {
        let installer = Self::new();
        for (path, contents) in app_files {
            installer.add_executable(&format!("release/proofd.app/{path}"), contents);
        }
        let packed = Command::new("/usr/bin/tar")
            .arg("-czf")
            .arg(installer.path("release.tar.gz"))
            .arg("-C")
            .arg(installer.path("release"))
            .arg("proofd.app")
            .status()
            .unwrap();
        assert!(packed.success());
        installer.add_command(
            "curl",
            &format!(r#"case "$*" in "-fsSL {RELEASE_URL} -o "*) cp "$HOME/release.tar.gz" "$4" ;; *) exit 7 ;; esac"#),
        );
        installer.add_command("pkill", "exit 1");
        installer.add_command("launchctl", r#"echo "$*" >> "$HOME/launchctl-calls""#);
        installer.add_command(
            "defaults",
            r#"[ "$1" = write ] || exit 1
mkdir -p "$HOME/service-settings"
printf '%s' "$6" > "$HOME/service-settings/$5""#,
        );
        installer.add_executable(
            &format!("system/{LSREGISTER}"),
            "#!/bin/sh\n[ \"$1\" = -f ] && [ -d \"$2\" ] && echo \"$2\" > \"$HOME/registered-app\"\n",
        );
        installer.add_executable(
            "system/CoreServices/pbs",
            "#!/bin/sh\n[ \"$1\" = -update ] && touch \"$HOME/services-updated\"\n",
        );
        installer
    }

    fn already_has_settings_for(&self, services: &[&str]) {
        let entries: String = services
            .iter()
            .map(|service| format!("echo '\"{service}\" = {{}}'\n"))
            .collect();
        let write = std::fs::read_to_string(self.path("bin/defaults")).unwrap();
        self.add_command(
            "defaults",
            &format!("if [ \"$1\" = read ]; then\n{entries}exit\nfi\n{write}"),
        );
    }

    fn service_settings(&self, service: &str) -> Option<plist::Dictionary> {
        let settings = std::fs::read_to_string(self.path("service-settings").join(service)).ok()?;
        let xml = format!("<plist version=\"1.0\">{settings}</plist>");
        plist::Value::from_reader_xml(xml.as_bytes())
            .unwrap()
            .into_dictionary()
    }

    fn install(&self) -> Output {
        self.output_of(
            Command::new("/usr/bin/perl")
                .args(["-e", WITHOUT_A_TERMINAL, "/bin/bash", "-c"])
                .arg(with_system_tools_in(&self.path("system"))),
        )
    }

    fn run(&self, command: &mut Command) -> String {
        let out = self.output_of(command);
        let output = String::from_utf8_lossy(&out.stdout).into_owned()
            + &String::from_utf8_lossy(&out.stderr);
        assert!(out.status.success(), "output: {output}");
        output
    }

    fn output_of(&self, command: &mut Command) -> Output {
        command
            .current_dir(env!("CARGO_MANIFEST_DIR"))
            .env("HOME", self.home.path())
            .env("XDG_CONFIG_HOME", self.path("xdg"))
            .env(
                "PATH",
                format!("{}:/usr/bin:/bin", self.path("bin").display()),
            )
            .output()
            .unwrap()
    }
}

#[test]
fn a_choice_saves_the_default_model_of_that_provider_and_says_it_is_a_recommendation() {
    for (answers, provider, model, message) in [
        (
            &[""][..],
            "openai-compat",
            LOCAL_MODEL,
            "Using Qwen3 4B, the recommended local model. To change it, edit ~/.config/proofd/config.toml.",
        ),
        (
            &["1"],
            "openai-compat",
            LOCAL_MODEL,
            "Using Qwen3 4B, the recommended local model. To change it, edit ~/.config/proofd/config.toml.",
        ),
        (
            &["2"],
            "claude",
            "sonnet",
            "Using Claude Sonnet, the recommended Claude model. To change it, edit ~/.config/proofd/config.toml.",
        ),
        (
            &["3"],
            "codex",
            "gpt-6-luna",
            "Using GPT-6-Luna, the recommended Codex model. To change it, edit ~/.config/proofd/config.toml.",
        ),
        (
            &["4"],
            "opencode",
            "opencode/glm-5.3-flash#low",
            "Using GLM-5.3 Flash, the recommended OpenCode model. To change it, edit ~/.config/proofd/config.toml.",
        ),
        (
            &["9", "claude", "2"],
            "claude",
            "sonnet",
            "Using Claude Sonnet, the recommended Claude model. To change it, edit ~/.config/proofd/config.toml.",
        ),
    ] {
        let installer = Installer::new();

        let output = installer.set_up_model_answering(answers);

        assert!(output.contains(MENU), "answers {answers:?}: {output}");
        assert!(
            output.contains("1. Local, in llama.cpp (default)"),
            "{output}"
        );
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
            output.contains(&format!("~/{folder}/proofd/config.toml")),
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

    assert!(!output.contains("Using Qwen3 4B"), "{output}");
    assert!(output.contains("provider = \"openai-compat\""), "{output}");
    assert!(
        output.contains(&format!("model = \"{LOCAL_MODEL}\"")),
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

    assert!(output.starts_with(NO_CHOICE), "{output}");
    assert!(output.contains(LOCAL_MODEL_GUIDE), "{output}");
    assert!(!output.contains(MENU), "{output}");
    assert_eq!(installer.config(), None);
}

#[test]
fn ctrl_d_at_the_menu_saves_nothing_and_says_so() {
    let installer = Installer::new();

    let output = installer.set_up_model_answering(&["\u{4}"]);

    assert!(output.contains(MENU), "{output}");
    assert!(output.contains(NO_CHOICE), "{output}");
    assert_eq!(installer.config(), None);
}

#[test]
fn a_local_model_that_is_not_served_yet_gets_a_link_to_the_guide() {
    let other_model = r#"echo '{"data":[{"id":"some/other-model"}]}'"#;
    for curl in ["exit 7", other_model] {
        let installer = Installer::new();
        installer.add_command("curl", curl);

        let output = installer.set_up_model_answering(&["1"]);

        assert!(output.contains(LOCAL_MODEL_GUIDE), "{curl}: {output}");
    }
    let guide = include_str!("../docs/guide.md");
    assert!(guide.contains("\n## Set up a local model\n"));
    assert!(guide.contains(&format!(
        "\nllama-server -hf {LOCAL_MODEL} -c 8192 --port 9931 --cors-origins localhost\n"
    )));
}

#[test]
fn a_model_that_needs_no_local_setup_gets_no_link() {
    let served = format!(
        r#"case "$*" in *http://localhost:9931/v1/models*) echo '{{"data":[{{"id":"{LOCAL_MODEL}"}}]}}' ;; esac"#
    );
    for (answer, curl) in [
        ("1", served.as_str()),
        ("2", "exit 7"),
        ("3", "exit 7"),
        ("4", "exit 7"),
    ] {
        let installer = Installer::new();
        installer.add_command("curl", curl);

        let output = installer.set_up_model_answering(&[answer]);

        assert!(output.contains("Using "), "{answer}: {output}");
        assert!(!output.contains("guide.md"), "{answer}: {output}");
    }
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

#[test]
fn a_fresh_install_adds_the_app_its_command_and_the_service() {
    let installer = Installer::with_release(&[(PROOFD_IN_APP, NEW_PROOFD)]);

    let out = installer.install();

    assert!(out.status.success(), "{out:?}");
    let cli = Command::new(installer.path(".local/bin/proofd"))
        .output()
        .unwrap();
    assert_eq!(String::from_utf8_lossy(&cli.stdout), "new proofd\n");
    let app = installer.path("Applications/proofd.app");
    assert_eq!(
        std::fs::read_to_string(installer.path("registered-app")).unwrap(),
        format!("{}\n", app.display())
    );
    assert!(installer.path("services-updated").exists());
}

#[test]
fn a_fresh_install_turns_on_each_service_in_every_menu_with_its_shortcut() {
    let installer = Installer::with_release(&[(PLIST_IN_APP, NEW_PLIST)]);

    let out = installer.install();

    for (service, shortcut) in [(SELECTION_SERVICE, "^$,"), (CLIPBOARD_SERVICE, "^$.")] {
        let settings = installer.service_settings(service).expect(service);
        let menus = settings["presentation_modes"].as_dictionary().unwrap();
        for (switches, key) in [
            (&settings, "enabled_context_menu"),
            (&settings, "enabled_services_menu"),
            (menus, "ContextMenu"),
            (menus, "ServicesMenu"),
        ] {
            assert_eq!(switches[key].as_boolean(), Some(true), "{key}");
        }
        assert_eq!(settings["key_equivalent"].as_string(), Some(shortcut));
    }
    let output = String::from_utf8_lossy(&out.stdout);
    assert!(output.contains("Control-Shift-Comma"), "{output}");
    assert!(output.contains("Control-Shift-Period"), "{output}");
}

#[test]
fn an_update_replaces_the_whole_app_and_keeps_the_service_settings() {
    let installer = Installer::with_release(&[(PROOFD_IN_APP, NEW_PROOFD)]);
    installer.already_has_settings_for(&[SELECTION_SERVICE, CLIPBOARD_SERVICE]);
    let left_from_old_version = "Applications/proofd.app/Contents/old-file";
    installer.add_executable(left_from_old_version, "");

    let out = installer.install();

    assert!(out.status.success(), "{out:?}");
    assert!(!installer.path(left_from_old_version).exists());
    assert!(
        installer
            .path("Applications/proofd.app")
            .join(PROOFD_IN_APP)
            .exists()
    );
    assert!(installer.service_settings(SELECTION_SERVICE).is_none());
    assert!(installer.service_settings(CLIPBOARD_SERVICE).is_none());
}

#[test]
fn an_update_turns_on_a_service_the_old_version_lacked() {
    let installer = Installer::with_release(&[(PLIST_IN_APP, NEW_PLIST)]);
    installer.already_has_settings_for(&[SELECTION_SERVICE]);

    let out = installer.install();

    assert!(installer.service_settings(SELECTION_SERVICE).is_none());
    assert!(installer.service_settings(CLIPBOARD_SERVICE).is_some());
    let output = String::from_utf8_lossy(&out.stdout);
    assert!(output.contains("Restart open apps first"), "{output}");
    assert!(!output.contains("Control-Shift-Comma"), "{output}");
    assert!(output.contains("Control-Shift-Period"), "{output}");
}

#[test]
fn a_service_the_release_lacks_is_left_out() {
    let old_plist = NEW_PLIST.replace("Proofread Clipboard", "Something Else");
    let installer = Installer::with_release(&[(PLIST_IN_APP, &old_plist)]);

    let out = installer.install();

    assert!(out.status.success(), "{out:?}");
    assert!(installer.service_settings(SELECTION_SERVICE).is_some());
    assert!(installer.service_settings(CLIPBOARD_SERVICE).is_none());
    let output = String::from_utf8_lossy(&out.stdout);
    assert!(!output.contains("Control-Shift-Period"), "{output}");
}

#[test]
fn the_host_starts_now_and_at_each_login() {
    let installer = Installer::with_release(&[(LOGIN_AGENT_IN_APP, NEW_LOGIN_AGENT)]);

    let out = installer.install();

    assert!(out.status.success(), "{out:?}");
    let agent = plist::Value::from_file(installer.path(LOGIN_AGENT))
        .unwrap()
        .into_dictionary()
        .unwrap();
    let host = installer.path("Applications/proofd.app/Contents/MacOS/proofd-service-host");
    let arguments = agent["ProgramArguments"].as_array().unwrap();
    assert_eq!(arguments.len(), 1);
    assert_eq!(arguments[0].as_string(), host.to_str());
    assert_eq!(agent["RunAtLoad"].as_boolean(), Some(true));
    let calls = std::fs::read_to_string(installer.path("launchctl-calls")).unwrap();
    let calls: Vec<&str> = calls.lines().collect();
    let label = agent["Label"].as_string().unwrap();
    assert!(
        calls[0].starts_with("bootout gui/") && calls[0].ends_with(&format!("/{label}")),
        "{calls:?}"
    );
    assert!(
        calls[1].starts_with("bootstrap gui/") && calls[1].ends_with(LOGIN_AGENT),
        "{calls:?}"
    );
    let output = String::from_utf8_lossy(&out.stdout);
    assert!(output.contains("press C twice"), "{output}");

    let again = installer.install();

    let output = String::from_utf8_lossy(&again.stdout);
    assert!(!output.contains("press C twice"), "{output}");
}

#[test]
fn an_agent_that_cannot_start_does_not_stop_the_installer() {
    let installer = Installer::with_release(&[(LOGIN_AGENT_IN_APP, NEW_LOGIN_AGENT)]);
    installer.add_command("launchctl", "exit 5");

    let out = installer.install();

    assert!(out.status.success(), "{out:?}");
    assert!(
        String::from_utf8_lossy(&out.stdout).contains("Login Items"),
        "{out:?}"
    );
}

#[test]
fn a_login_folder_that_cannot_be_written_does_not_stop_the_installer() {
    let installer = Installer::with_release(&[(LOGIN_AGENT_IN_APP, NEW_LOGIN_AGENT)]);
    let folder = installer.path("Library/LaunchAgents");
    std::fs::create_dir_all(&folder).unwrap();
    std::fs::set_permissions(&folder, std::fs::Permissions::from_mode(0o555)).unwrap();

    let out = installer.install();

    std::fs::set_permissions(&folder, std::fs::Permissions::from_mode(0o755)).unwrap();
    assert!(out.status.success(), "{out:?}");
    let output = String::from_utf8_lossy(&out.stdout);
    assert!(
        output.contains("couldn't start in the background"),
        "{output}"
    );
    assert!(output.contains(NO_CHOICE), "{output}");
    assert!(!output.contains("press C twice"), "{output}");
}

#[test]
fn a_release_without_a_login_agent_adds_none() {
    let installer = Installer::with_release(&[(PLIST_IN_APP, NEW_PLIST)]);

    let out = installer.install();

    assert!(out.status.success(), "{out:?}");
    assert!(!installer.path(LOGIN_AGENT).exists());
    assert!(!installer.path("launchctl-calls").exists());
    let output = String::from_utf8_lossy(&out.stdout);
    assert!(!output.contains("press C twice"), "{output}");
}

#[test]
fn a_failed_download_keeps_the_installed_app() {
    for curl in ["exit 22", r#"head -c 60 "$HOME/release.tar.gz" > "$4""#] {
        let installer = Installer::with_release(&[(PROOFD_IN_APP, NEW_PROOFD)]);
        let installed = format!("Applications/proofd.app/{PROOFD_IN_APP}");
        installer.add_executable(&installed, "old");
        installer.add_command("curl", curl);

        let out = installer.install();

        assert!(!out.status.success(), "{curl}: {out:?}");
        assert_eq!(
            std::fs::read_to_string(installer.path(&installed)).unwrap(),
            "old",
            "{curl}"
        );
    }
}
