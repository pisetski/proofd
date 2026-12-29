#![cfg(target_os = "macos")]

use plist::{Dictionary, Value};
use std::path::{Path, PathBuf};
use std::process::{Command, Output};
use std::sync::LazyLock;

static APP: LazyLock<PathBuf> = LazyLock::new(|| {
    let out_dir = Path::new(env!("CARGO_TARGET_TMPDIR")).join("bundle");
    let built = Command::new("bash")
        .arg(repo_file("macos/build.sh"))
        .arg(&out_dir)
        .env("PROOFD_BIN", env!("CARGO_BIN_EXE_proofd"))
        .output()
        .unwrap();
    assert_succeeded(&built);
    out_dir.join("proofd.app")
});

fn repo_file(path: &str) -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join(path)
}

fn assert_succeeded(out: &Output) {
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
}

fn info_plist() -> Dictionary {
    Value::from_file(APP.join("Contents/Info.plist"))
        .unwrap()
        .into_dictionary()
        .expect("Info.plist root must be a dict")
}

fn string<'a>(dict: &'a Dictionary, key: &str) -> &'a str {
    dict.get(key)
        .and_then(Value::as_string)
        .unwrap_or_else(|| panic!("missing string key {key}"))
}

fn services() -> Vec<Dictionary> {
    let info = info_plist();
    let services = info.get("NSServices").and_then(Value::as_array).unwrap();
    services
        .iter()
        .map(|service| service.as_dictionary().unwrap().clone())
        .collect()
}

fn proofread_service() -> Dictionary {
    services().remove(0)
}

#[test]
fn the_app_is_signed_and_starts_a_host_that_is_in_it() {
    let info = info_plist();
    let host = APP
        .join("Contents/MacOS")
        .join(string(&info, "CFBundleExecutable"));

    assert!(host.is_file(), "missing {}", host.display());
    assert_eq!(string(&info, "CFBundlePackageType"), "APPL");
    let verified = Command::new("codesign")
        .args(["--verify", "--deep", "--strict"])
        .arg(&*APP)
        .output()
        .unwrap();
    assert_succeeded(&verified);
}

#[test]
fn the_host_starts_on_macos_13_which_has_no_symbols_framework() {
    let out = Command::new("otool")
        .arg("-l")
        .arg(APP.join("Contents/MacOS/proofd-service-host"))
        .output()
        .unwrap();
    assert_succeeded(&out);
    let load_commands = String::from_utf8_lossy(&out.stdout);

    assert!(
        load_commands
            .lines()
            .any(|line| line.trim() == "minos 13.0"),
        "{load_commands}"
    );
    assert!(
        !load_commands.contains("/Symbols.framework/"),
        "{load_commands}"
    );
}

#[test]
fn the_app_contains_a_working_proofd_of_its_own_version() {
    let out = Command::new(APP.join("Contents/MacOS/proofd"))
        .arg("--version")
        .output()
        .unwrap();

    assert_eq!(
        String::from_utf8_lossy(&out.stdout),
        format!(
            "proofd {}\n",
            string(&info_plist(), "CFBundleShortVersionString")
        ),
        "bump macos/Info.plist along with Cargo.toml"
    );
}

#[test]
fn service_sends_and_returns_plain_and_rich_text() {
    let service = proofread_service();
    for key in ["NSSendTypes", "NSReturnTypes"] {
        let types = service.get(key).and_then(Value::as_array).expect(key);
        for wanted in ["NSStringPboardType", "NSRTFPboardType"] {
            assert!(
                types.iter().any(|t| t.as_string() == Some(wanted)),
                "{key} must include {wanted}, got {types:?}"
            );
        }
    }
}

#[test]
fn the_clipboard_service_works_without_a_selection() {
    let service = services().remove(1);

    assert!(!service.contains_key("NSSendTypes"));
    assert!(!service.contains_key("NSReturnTypes"));
    assert!(service.contains_key("NSRequiredContext"));
    assert_eq!(service["NSPortName"], proofread_service()["NSPortName"]);
}

#[test]
fn the_app_contains_the_agent_that_starts_it_at_login() {
    let agent = Value::from_file(APP.join("Contents/Resources/login-agent.plist"))
        .unwrap()
        .into_dictionary()
        .unwrap();
    let info = info_plist();

    assert_eq!(string(&agent, "Label"), string(&info, "CFBundleIdentifier"));
    let host = agent["ProgramArguments"].as_array().unwrap()[0].as_string();
    let expected = format!(
        "APP_PATH/Contents/MacOS/{}",
        string(&info, "CFBundleExecutable")
    );
    assert_eq!(host, Some(expected.as_str()));
    let keep_alive = agent["KeepAlive"].as_dictionary().expect("KeepAlive");
    assert_eq!(keep_alive["Crashed"].as_boolean(), Some(true));
}

#[test]
fn installer_turns_on_the_services_by_the_names_macos_gives_them() {
    let installer = std::fs::read_to_string(repo_file("contrib/install.sh")).unwrap();
    let definitions = installer
        .trim_end()
        .strip_suffix("main \"$@\"")
        .expect("install.sh ends by running main");

    let out = Command::new("bash")
        .arg("-c")
        .arg(format!(
            "{definitions}\nprintf '%s\\n' \"$SELECTION_SERVICE\" \"$CLIPBOARD_SERVICE\""
        ))
        .output()
        .unwrap();

    assert_succeeded(&out);
    let bundle = info_plist();
    let names: String = services()
        .iter()
        .map(|service| {
            let menu_item = service["NSMenuItem"].as_dictionary().unwrap();
            format!(
                "{} - {} - {}\n",
                string(&bundle, "CFBundleIdentifier"),
                string(menu_item, "default"),
                string(service, "NSMessage"),
            )
        })
        .collect();
    assert_eq!(String::from_utf8_lossy(&out.stdout), names);
}
