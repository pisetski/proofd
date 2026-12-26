use std::io::ErrorKind;
use std::path::{Path, PathBuf};

const APP_DIR: &str = "proofd";

pub fn candidate_paths(filename: &str) -> Vec<PathBuf> {
    let xdg_config_home = std::env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .filter(|dir| !dir.as_os_str().is_empty());
    let dot_config = dirs::home_dir().map(|home| home.join(".config"));
    let platform_config = dirs::config_dir();

    let mut unique: Vec<PathBuf> = Vec::new();
    for dir in [xdg_config_home, dot_config, platform_config]
        .into_iter()
        .flatten()
    {
        let path = dir.join(APP_DIR).join(filename);
        if !unique.contains(&path) {
            unique.push(path);
        }
    }
    unique
}

pub fn existing_or_preferred_path(filename: &str) -> Option<PathBuf> {
    let candidates = candidate_paths(filename);
    candidates
        .iter()
        .find(|path| is_present(path))
        .or_else(|| candidates.first())
        .cloned()
}

// A broken link or a locked folder counts as present, so reading the file fails
// instead of quietly giving way to the defaults.
pub fn is_present(path: &Path) -> bool {
    !is_absent(path.symlink_metadata()) || path.parent().is_some_and(is_broken_link)
}

fn is_broken_link(path: &Path) -> bool {
    path.is_symlink() && is_absent(path.metadata())
}

fn is_absent(metadata: std::io::Result<std::fs::Metadata>) -> bool {
    metadata.is_err_and(|e| matches!(e.kind(), ErrorKind::NotFound | ErrorKind::NotADirectory))
}
