#![cfg(target_os = "macos")]

use std::path::{Path, PathBuf};
use std::process::Command;

fn macos_dir() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("macos")
}

fn info_plist() -> String {
    std::fs::read_to_string(macos_dir().join("Info.plist")).unwrap()
}

fn info_plist_with_a_short_timeout() -> String {
    let shortened = info_plist().replace("<string>30000</string>", "<string>5000</string>");
    assert_ne!(shortened, info_plist(), "NSTimeout is no longer 30000");
    shortened
}

fn compile_and_run_objc_test(sources: &[&str], test: &str) {
    compile_and_run_objc_test_with(sources, test, &info_plist(), &[]);
}

fn compile_and_run_objc_test_with(sources: &[&str], test: &str, info_plist: &str, args: &[&str]) {
    let macos = macos_dir();
    let dir = tempfile::tempdir().unwrap();
    let binary = dir.path().join(test);

    let compiled = Command::new("clang")
        .args([
            "-fobjc-arc",
            "-framework",
            "AppKit",
            "-framework",
            "QuartzCore",
            "-Wall",
            "-Werror",
        ])
        .args(sources.iter().map(|source| macos.join(source)))
        .arg(macos.join("tests").join(format!("{test}.m")))
        .arg("-o")
        .arg(&binary)
        .output()
        .unwrap();
    assert!(
        compiled.status.success(),
        "clang failed:\n{}",
        String::from_utf8_lossy(&compiled.stderr)
    );

    // NSBundle reads the one beside the binary, once, as the binary starts.
    let info_plist_path = dir.path().join("Info.plist");
    std::fs::write(&info_plist_path, info_plist).unwrap();
    let run = Command::new(&binary)
        .arg(&info_plist_path)
        .args(args)
        .output()
        .unwrap();
    assert!(
        run.status.success(),
        "{}",
        String::from_utf8_lossy(&run.stderr)
    );
}

#[test]
fn restyle_keeps_formatting_through_fixes() {
    compile_and_run_objc_test(&["Restyle.m"], "restyle_test");
}

#[test]
fn a_review_shows_what_changed_in_whole_words() {
    compile_and_run_objc_test(&["Restyle.m", "Review.m"], "review_test");
}

const CARD_SOURCES: [&str; 5] = [
    "MarkedTextView.m",
    "Restyle.m",
    "Review.m",
    "ReviewView.m",
    "Style.m",
];

#[test]
fn a_review_card_counts_the_changes_it_shows() {
    compile_and_run_objc_test(&CARD_SOURCES, "review_view_test");
}

#[test]
fn a_review_card_shows_its_text_from_right_to_left() {
    compile_and_run_objc_test_with(
        &CARD_SOURCES,
        "review_view_test",
        &info_plist(),
        &[
            "-AppleTextDirection",
            "YES",
            "-NSForceRightToLeftWritingDirection",
            "YES",
        ],
    );
}

#[test]
fn only_command_c_pressed_twice_is_a_double_copy() {
    compile_and_run_objc_test(&["DoubleCopy.m"], "double_copy_test");
}

#[test]
fn a_review_card_closes_when_the_user_moves_on() {
    compile_and_run_objc_test(
        &[
            "BusyIndicator.m",
            "MarkedTextView.m",
            "Restyle.m",
            "Review.m",
            "ReviewView.m",
            "Style.m",
        ],
        "busy_indicator_test",
    );
}

#[test]
fn a_revision_is_split_back_into_the_pieces_of_the_message() {
    compile_and_run_objc_test(&["Pieces.m", "Restyle.m"], "pieces_test");
}

#[test]
fn an_html_message_keeps_what_is_not_text() {
    compile_and_run_objc_test(
        &[
            "ChromiumCustomData.m",
            "HtmlMessage.m",
            "Pieces.m",
            "Restyle.m",
        ],
        "html_message_test",
    );
}

#[test]
fn a_slack_message_keeps_what_is_not_text() {
    compile_and_run_objc_test(
        &[
            "ChromiumCustomData.m",
            "Pieces.m",
            "Restyle.m",
            "SlackMessage.m",
        ],
        "slack_message_test",
    );
}

#[test]
fn a_rich_message_keeps_its_styles_lists_and_tables() {
    compile_and_run_objc_test(
        &["NotesText.m", "Restyle.m", "RichMessage.m"],
        "rich_message_test",
    );
}

const SERVICE_SOURCES: [&str; 11] = [
    "ChromiumCustomData.m",
    "HtmlMessage.m",
    "NotesText.m",
    "Pieces.m",
    "PillReason.m",
    "ProofdProcess.m",
    "ProofreadService.m",
    "Restyle.m",
    "Review.m",
    "RichMessage.m",
    "SlackMessage.m",
];

#[test]
fn service_leaves_the_clipboard_alone_unless_it_has_a_fix() {
    compile_and_run_objc_test(&SERVICE_SOURCES, "proofread_service_test");
}

#[test]
fn service_stops_a_proofd_that_takes_too_long() {
    compile_and_run_objc_test_with(
        &SERVICE_SOURCES,
        "proofread_service_test",
        &info_plist_with_a_short_timeout(),
        &["--timeouts"],
    );
}

#[test]
fn the_host_registers_the_service_under_the_port_in_its_info_plist() {
    let sources = [
        &SERVICE_SOURCES[..],
        &[
            "BusyIndicator.m",
            "DoubleCopy.m",
            "MarkedTextView.m",
            "ReviewView.m",
            "ServiceLog.m",
            "Style.m",
        ],
    ]
    .concat();
    compile_and_run_objc_test(&sources, "service_host_test");
}

#[test]
fn service_log_starts_over_when_it_is_full() {
    compile_and_run_objc_test(&["ServiceLog.m"], "service_log_test");
}
