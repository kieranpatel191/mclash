use once_cell::sync::Lazy;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::VecDeque;
use std::fs::{File, OpenOptions};
use std::io::{BufRead, Error, ErrorKind, Read};
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::{io, thread};
use warp::{Filter, Reply};

#[cfg(target_os = "windows")]
use std::os::windows::fs::OpenOptionsExt;
#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

const LISTEN_PORT: u16 = 47895;
const EXPECTED_PIPE_PREFIX: &str = r"\\.\pipe\MclashCore_";
#[cfg(target_os = "windows")]
const FILE_SHARE_READ_ONLY: u32 = 0x00000001;
#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x08000000;

#[derive(Debug, Deserialize, Serialize, Clone)]
pub struct StartParams {
    pub path: String,
    pub arg: String,
}

fn open_and_hash_locked(path: &str) -> Result<(File, String), Error> {
    let mut opts = OpenOptions::new();
    opts.read(true);
    #[cfg(target_os = "windows")]
    {
        // Share read-only (no write/delete sharing) so the verified binary cannot
        // be replaced or modified on disk before CreateProcessW completes.
        opts.share_mode(FILE_SHARE_READ_ONLY);
    }
    let mut file = opts.open(path)?;
    let mut hasher = Sha256::new();
    let mut buffer = [0u8; 8192];

    loop {
        let bytes_read = file.read(&mut buffer)?;
        if bytes_read == 0 {
            break;
        }
        hasher.update(&buffer[..bytes_read]);
    }

    Ok((file, format!("{:x}", hasher.finalize())))
}

fn is_valid_pipe_arg(arg: &str) -> bool {
    if !arg.starts_with(EXPECTED_PIPE_PREFIX) {
        return false;
    }
    let suffix = &arg[EXPECTED_PIPE_PREFIX.len()..];
    !suffix.is_empty()
        && suffix.len() <= 64
        && suffix
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
}

static LOGS: Lazy<Arc<Mutex<VecDeque<String>>>> =
    Lazy::new(|| Arc::new(Mutex::new(VecDeque::with_capacity(100))));
static PROCESS: Lazy<Arc<Mutex<Option<std::process::Child>>>> =
    Lazy::new(|| Arc::new(Mutex::new(None)));

fn start(start_params: StartParams) -> impl Reply {
    if !is_valid_pipe_arg(&start_params.arg) {
        let msg = format!(
            "Rejected invalid IPC pipe argument: expected {}<id>",
            EXPECTED_PIPE_PREFIX
        );
        log_message(msg.clone());
        return msg;
    }

    let _locked_core_file: Option<File>;
    if !cfg!(debug_assertions) {
        let expected_token = env!("TOKEN");
        if expected_token.trim().is_empty() {
            return "Helper TOKEN was not embedded at compile time.".to_string();
        }
        match open_and_hash_locked(&start_params.path) {
            Ok((locked_file, sha256)) => {
                if sha256 != expected_token {
                    return format!(
                        "The SHA256 hash of the program requesting execution is: {}. The helper program only allows execution of applications with the SHA256 hash: {}.",
                        sha256, expected_token
                    );
                }
                _locked_core_file = Some(locked_file);
            }
            Err(e) => {
                let err_msg = Error::new(
                    ErrorKind::PermissionDenied,
                    format!("Failed to open core binary for verification: {}", e),
                )
                .to_string();
                log_message(err_msg.clone());
                return err_msg;
            }
        }
    } else {
        _locked_core_file = None;
    }

    stop();
    let mut process = PROCESS.lock().unwrap();
    let mut cmd = Command::new(&start_params.path);
    cmd.stderr(Stdio::piped()).arg(&start_params.arg);
    #[cfg(target_os = "windows")]
    {
        cmd.creation_flags(CREATE_NO_WINDOW);
    }

    let spawn_res = cmd.spawn();
    // Explicitly hold the read-only share lock across spawn() to defeat TOCTOU swaps.
    drop(_locked_core_file);

    match spawn_res {
        Ok(child) => {
            *process = Some(child);
            if let Some(ref mut child) = *process {
                if let Some(stderr) = child.stderr.take() {
                    let reader = io::BufReader::new(stderr);
                    thread::spawn(move || {
                        for line in reader.lines() {
                            match line {
                                Ok(output) => {
                                    log_message(output);
                                }
                                Err(_) => {
                                    break;
                                }
                            }
                        }
                    });
                }
            }
            "".to_string()
        }
        Err(e) => {
            log_message(e.to_string());
            e.to_string()
        }
    }
}

fn stop() -> impl Reply {
    let mut process = PROCESS.lock().unwrap();
    if let Some(mut child) = process.take() {
        let _ = child.kill();
        let _ = child.wait();
    }
    *process = None;
    "".to_string()
}

fn log_message(message: String) {
    let mut log_buffer = LOGS.lock().unwrap();
    if log_buffer.len() == 100 {
        log_buffer.pop_front();
    }
    log_buffer.push_back(format!("{}\n", message));
}

fn get_logs() -> impl Reply {
    let log_buffer = LOGS.lock().unwrap();
    let value = log_buffer
        .iter()
        .cloned()
        .collect::<Vec<String>>()
        .join("\n");
    warp::reply::with_header(value, "Content-Type", "text/plain")
}

pub async fn run_service() -> anyhow::Result<()> {
    let api_ping = warp::get().and(warp::path("ping")).map(|| env!("TOKEN"));

    let api_start = warp::post()
        .and(warp::path("start"))
        .and(warp::body::content_length_limit(4096))
        .and(warp::body::json())
        .map(|start_params: StartParams| start(start_params));

    let api_stop = warp::post().and(warp::path("stop")).map(|| stop());

    let api_logs = warp::get().and(warp::path("logs")).map(|| get_logs());

    warp::serve(api_ping.or(api_start).or(api_stop).or(api_logs))
        .run(([127, 0, 0, 1], LISTEN_PORT))
        .await;

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_mclash_named_pipe_argument() {
        assert!(is_valid_pipe_arg(r"\\.\pipe\MclashCore_48291"));
        assert!(is_valid_pipe_arg(r"\\.\pipe\MclashCore_test_01-ab"));
        assert!(!is_valid_pipe_arg(r"\\.\pipe\FlClashCore_1234"));
        assert!(!is_valid_pipe_arg(r"\\.\pipe\MclashCore_"));
        assert!(!is_valid_pipe_arg(r"\\.\pipe\MclashCore_123 --config C:\evil.yaml"));
        assert!(!is_valid_pipe_arg("-d C:\\Windows\\System32"));
    }

    #[test]
    fn hashes_existing_file_deterministically() {
        let tmp = std::env::temp_dir().join("mclash_helper_hash_test.bin");
        std::fs::write(&tmp, b"mclash-core-payload").unwrap();
        let (_f, digest) = open_and_hash_locked(tmp.to_str().unwrap()).unwrap();
        assert_eq!(digest.len(), 64);
        let _ = std::fs::remove_file(&tmp);
    }
}
