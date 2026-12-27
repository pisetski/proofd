use proofd_lib::config::{self, ConfigError};
use proofd_lib::proofread::{ProofreadError, proofread_text};
use proofd_lib::providers::{AnyProvider, FORGET_SESSIONS_FLAG, ProviderError, forget_sessions};
use proofd_lib::{paths, prompt};
use std::ffi::OsString;
use std::io::{IsTerminal, Read, Write};
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::time::Instant;
use thiserror::Error;
use tokio::signal::unix::{SignalKind, signal};
use tracing::info;
use tracing_subscriber::EnvFilter;

const USAGE: &str = "usage: proofd   (reads text on stdin, writes revised text to stdout)";
const SETTINGS_GUIDE: &str =
    "https://github.com/pisetski/proofd/blob/main/docs/guide.md#change-the-settings";
const DEFAULT_LOG_FILTER: &str = "warn";

#[derive(Debug, Error)]
enum Failure {
    #[error(transparent)]
    Config(#[from] ConfigError),
    #[error(transparent)]
    Proofread(#[from] ProofreadError),
    #[error("stopped by {0}")]
    Stopped(&'static str),
    #[error("{0}")]
    ForgetSessions(String),
    #[error(transparent)]
    Io(#[from] std::io::Error),
}

impl Failure {
    // macos/PillReason.m turns these into the reason the badge shows.
    fn exit_status(&self) -> u8 {
        match self {
            Self::Proofread(ProofreadError::NoText) => 80,
            Self::Proofread(ProofreadError::TooLarge(..)) => 81,
            Self::Config(_) => 82,
            Self::Proofread(ProofreadError::Provider(error)) => match error {
                ProviderError::Timeout(_) => 83,
                ProviderError::CannotStart(_) => 84,
                ProviderError::Unreachable(_) => 85,
                ProviderError::Failed(_) => 86,
            },
            Self::Proofread(ProofreadError::EmptyOutput) => 87,
            Self::Proofread(ProofreadError::NotARevision) => 88,
            Self::Proofread(ProofreadError::ChangedCodeOrAddress) => 89,
            Self::Stopped(_) | Self::ForgetSessions(_) | Self::Io(_) => 1,
        }
    }
}

#[tokio::main(flavor = "current_thread")]
async fn main() -> ExitCode {
    log_to_stderr();

    let args: Vec<OsString> = std::env::args_os().skip(1).collect();
    let flag = args.first().map(|arg| arg.to_string_lossy());
    let outcome = match flag.as_deref() {
        None if !std::io::stdin().is_terminal() => proofread_stdin().await,
        Some(FORGET_SESSIONS_FLAG) => forget_opencode_sessions(&args[1..]),
        Some("-h" | "--help") => {
            print_help();
            Ok(())
        }
        Some("-V" | "--version") => {
            println!("proofd {}", env!("CARGO_PKG_VERSION"));
            Ok(())
        }
        _ => {
            eprintln!("{USAGE}");
            return ExitCode::from(2);
        }
    };
    match outcome {
        Ok(()) => ExitCode::SUCCESS,
        Err(failure) => {
            eprintln!("proofd: {failure}");
            ExitCode::from(failure.exit_status())
        }
    }
}

fn log_to_stderr() {
    let filter =
        EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new(DEFAULT_LOG_FILTER));
    tracing_subscriber::fmt()
        .with_env_filter(filter)
        .with_writer(std::io::stderr)
        .with_ansi(std::io::stderr().is_terminal())
        .init();
}

fn print_help() {
    let describe = |path: Option<PathBuf>| match path {
        Some(path) if paths::is_present(&path) => path.display().to_string(),
        Some(path) => format!("{} (not found, using defaults)", path.display()),
        None => "<no config directory>".to_string(),
    };
    println!("{USAGE}");
    println!();
    println!("config: {}", describe(config::config_path()));
    println!("prompt: {}", describe(prompt::prompt_path()));
    println!("Both are optional; see {SETTINGS_GUIDE}");
}

async fn proofread_stdin() -> Result<(), Failure> {
    let config_path = config::config_path();
    let config = config::load(config_path.as_deref())?;

    // Read before the signal handlers replace the default ones, which end a proofd that is waiting.
    let mut selection = String::new();
    std::io::stdin().read_to_string(&mut selection)?;
    let mut terminate = signal(SignalKind::terminate())?;
    let mut interrupt = signal(SignalKind::interrupt())?;

    info!(
        "proofread start (provider={} config={} input={} chars)",
        config.provider,
        config_path
            .as_ref()
            .map_or_else(|| "<none>".to_string(), |path| path.display().to_string()),
        selection.chars().count()
    );
    let provider = AnyProvider::from_config(config.provider.clone());
    let started = Instant::now();
    let revision = tokio::select! {
        revision = proofread_text(&selection, &config, &provider) => revision?,
        _ = terminate.recv() => return Err(Failure::Stopped("SIGTERM")),
        _ = interrupt.recv() => return Err(Failure::Stopped("SIGINT")),
    };
    info!(
        "proofread ok ({} chars) in {}ms",
        revision.chars().count(),
        started.elapsed().as_millis()
    );

    let mut stdout = std::io::stdout();
    stdout.write_all(revision.as_bytes())?;
    stdout.flush()?;
    Ok(())
}

fn forget_opencode_sessions(args: &[OsString]) -> Result<(), Failure> {
    let usage = || {
        Failure::ForgetSessions(format!(
            "usage: proofd {FORGET_SESSIONS_FLAG} <opencode> <dir> <title> <stale-before-ms>"
        ))
    };
    let [opencode, sandbox, title, stale_before_ms] = args else {
        return Err(usage());
    };
    let title = title.to_str().ok_or_else(usage)?;
    let stale_before_ms = stale_before_ms
        .to_str()
        .and_then(|ms| ms.parse().ok())
        .ok_or_else(usage)?;
    forget_sessions(
        Path::new(opencode),
        Path::new(sandbox),
        title,
        stale_before_ms,
    )
    .map_err(Failure::ForgetSessions)
}
