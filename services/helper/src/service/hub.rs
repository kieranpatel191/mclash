use once_cell::sync::Lazy;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::VecDeque;
use std::fs::{File, OpenOptions};
use std::io::{BufRead, Error, ErrorKind, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::{io, thread};
use warp::http::StatusCode;
use warp::Filter;

#[cfg(target_os = "windows")]
use std::os::windows::fs::OpenOptionsExt;
#[cfg(target_os = "windows")]
use std::os::windows::io::AsRawHandle;
#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

const LISTEN_PORT: u16 = 47895;
const EXPECTED_PIPE_PREFIX: &str = r"\\.\pipe\MclashCore_";
const AUTH_HEADER_NAME: &str = "x-mclash-helper-auth";
#[cfg(target_os = "windows")]
const FILE_SHARE_READ_ONLY: u32 = 0x00000001;
#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x08000000;

#[derive(Debug, Deserialize, Serialize, Clone)]
pub struct StartParams {
    pub path: String,
    pub arg: String,
}

#[derive(Debug, Deserialize, Serialize, Clone, Default)]
pub struct GuardSyncParams {
    #[serde(default)]
    pub executables: Vec<String>,
    #[serde(default)]
    pub force: bool,
}

const ALLOWED_GUARD_EXECUTABLES: &[&str] = &[
    "antigravity.exe",
    "agy.exe",
    "language_server_windows_x64.exe",
    "language_server_windows_arm64.exe",
    "language_server.exe",
    "claude.exe",
    "codex.exe",
    "chatgpt.exe",
    "cursor.exe",
    "windsurf.exe",
];

const PUBLIC_IPV4_GUARD_RANGES: &[&str] = &[
    "1.0.0.0-9.255.255.255",
    "11.0.0.0-100.63.255.255",
    "100.128.0.0-126.255.255.255",
    "128.0.0.0-169.253.255.255",
    "169.255.0.0-172.15.255.255",
    "172.32.0.0-192.167.255.255",
    "192.169.0.0-198.17.255.255",
    "198.20.0.0-223.255.255.255",
];

#[cfg(target_os = "windows")]
mod win_sec {
    use std::ffi::c_void;
    use std::io;
    use std::os::windows::ffi::OsStrExt;
    use std::path::Path;
    use std::ptr;

    #[repr(C)]
    struct SecurityAttributes {
        n_length: u32,
        lp_security_descriptor: *mut c_void,
        b_inherit_handle: i32,
    }

    #[repr(C)]
    #[derive(Copy, Clone)]
    struct IoCounters {
        read_operation_count: u64,
        write_operation_count: u64,
        other_operation_count: u64,
        read_transfer_count: u64,
        write_transfer_count: u64,
        other_transfer_count: u64,
    }

    #[repr(C)]
    #[derive(Copy, Clone)]
    struct JobObjectBasicLimitInformation {
        per_process_user_time_limit: i64,
        per_job_user_time_limit: i64,
        limit_flags: u32,
        minimum_working_set_size: usize,
        maximum_working_set_size: usize,
        active_process_limit: u32,
        affinity: usize,
        priority_class: u32,
        scheduling_class: u32,
    }

    #[repr(C)]
    #[derive(Copy, Clone)]
    struct JobObjectExtendedLimitInformation {
        basic_limit_information: JobObjectBasicLimitInformation,
        io_info: IoCounters,
        process_memory_limit: usize,
        job_memory_limit: usize,
        peak_process_memory_used: usize,
        peak_job_memory_used: usize,
    }

    const SDDL_REVISION_1: u32 = 1;
    const BCRYPT_USE_SYSTEM_PREFERRED_RNG: u32 = 0x00000002;
    const OWNER_SECURITY_INFORMATION: u32 = 0x00000001;
    const GROUP_SECURITY_INFORMATION: u32 = 0x00000002;
    const DACL_SECURITY_INFORMATION: u32 = 0x00000004;
    const PROTECTED_DACL_SECURITY_INFORMATION: u32 = 0x80000000;
    const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x00000400;
    const INVALID_FILE_ATTRIBUTES: u32 = 0xFFFFFFFF;
    pub const FILE_FLAG_OPEN_REPARSE_POINT: u32 = 0x00200000;
    const JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS: i32 = 9;
    const JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE: u32 = 0x00002000;

    #[link(name = "bcrypt")]
    extern "system" {
        fn BCryptGenRandom(
            h_algorithm: *mut c_void,
            pb_buffer: *mut u8,
            cb_buffer: u32,
            dw_flags: u32,
        ) -> i32;
    }

    #[link(name = "advapi32")]
    extern "system" {
        fn ConvertStringSecurityDescriptorToSecurityDescriptorW(
            string_security_descriptor: *const u16,
            string_sd_revision: u32,
            security_descriptor: *mut *mut c_void,
            security_descriptor_size: *mut u32,
        ) -> i32;
        fn SetFileSecurityW(
            lp_file_name: *const u16,
            security_information: u32,
            p_security_descriptor: *mut c_void,
        ) -> i32;
    }

    #[link(name = "kernel32")]
    extern "system" {
        fn LocalFree(h_mem: *mut c_void) -> *mut c_void;
        fn GetFileAttributesW(lp_file_name: *const u16) -> u32;
        fn CreateDirectoryW(
            lp_path_name: *const u16,
            lp_security_attributes: *const SecurityAttributes,
        ) -> i32;
        fn CreateJobObjectW(
            lp_job_attributes: *const SecurityAttributes,
            lp_name: *const u16,
        ) -> *mut c_void;
        fn SetInformationJobObject(
            h_job: *mut c_void,
            job_object_information_class: i32,
            lp_job_object_information: *const c_void,
            cb_job_object_information_length: u32,
        ) -> i32;
        fn AssignProcessToJobObject(h_job: *mut c_void, h_process: *mut c_void) -> i32;
    }

    fn to_wide(s: &str) -> Vec<u16> {
        std::ffi::OsStr::new(s)
            .encode_wide()
            .chain(std::iter::once(0))
            .collect()
    }

    pub fn generate_random_hex_32() -> io::Result<String> {
        let mut buf = [0u8; 32];
        let status = unsafe {
            BCryptGenRandom(
                ptr::null_mut(),
                buf.as_mut_ptr(),
                buf.len() as u32,
                BCRYPT_USE_SYSTEM_PREFERRED_RNG,
            )
        };
        if status != 0 {
            return Err(io::Error::new(
                io::ErrorKind::Other,
                format!("BCryptGenRandom failed: 0x{:08x}", status),
            ));
        }
        Ok(buf.iter().map(|b| format!("{:02x}", b)).collect())
    }

    pub fn has_reparse_point(path: &Path) -> bool {
        let wide = to_wide(&path.to_string_lossy());
        let attrs = unsafe { GetFileAttributesW(wide.as_ptr()) };
        attrs != INVALID_FILE_ATTRIBUTES && (attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0
    }

    pub fn apply_interactive_only_dacl(path: &Path, is_dir: bool) -> io::Result<()> {
        if has_reparse_point(path) {
            return Err(io::Error::new(
                io::ErrorKind::PermissionDenied,
                "refusing to set DACL on reparse point",
            ));
        }
        // Claim SYSTEM Owner/Group + Protected DACL: SY = SYSTEM, BA = Builtin Admins,
        // IU = Interactive logged-on users (read-only). Eliminates CREATOR OWNER WRITE_DAC.
        let sddl = if is_dir {
            "O:SYG:SYD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)(A;OICI;0x1200a9;;;IU)"
        } else {
            "O:SYG:SYD:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;IU)"
        };
        let wide_sddl = to_wide(sddl);
        let mut sd: *mut c_void = ptr::null_mut();
        let ok = unsafe {
            ConvertStringSecurityDescriptorToSecurityDescriptorW(
                wide_sddl.as_ptr(),
                SDDL_REVISION_1,
                &mut sd,
                ptr::null_mut(),
            )
        };
        if ok == 0 || sd.is_null() {
            return Err(io::Error::last_os_error());
        }
        let wide_path = path
            .as_os_str()
            .encode_wide()
            .chain(std::iter::once(0))
            .collect::<Vec<u16>>();
        if is_dir && !path.exists() {
            let sa = SecurityAttributes {
                n_length: std::mem::size_of::<SecurityAttributes>() as u32,
                lp_security_descriptor: sd,
                b_inherit_handle: 0,
            };
            let _ = unsafe { CreateDirectoryW(wide_path.as_ptr(), &sa) };
        }
        let set_ok = unsafe {
            SetFileSecurityW(
                wide_path.as_ptr(),
                OWNER_SECURITY_INFORMATION
                    | GROUP_SECURITY_INFORMATION
                    | DACL_SECURITY_INFORMATION
                    | PROTECTED_DACL_SECURITY_INFORMATION,
                sd,
            )
        };
        unsafe {
            LocalFree(sd);
        }
        if set_ok == 0 {
            return Err(io::Error::last_os_error());
        }
        Ok(())
    }

    pub struct KillOnCloseJob(*mut c_void);
    unsafe impl Send for KillOnCloseJob {}
    unsafe impl Sync for KillOnCloseJob {}

    impl KillOnCloseJob {
        pub fn new() -> Option<Self> {
            let job = unsafe { CreateJobObjectW(ptr::null(), ptr::null()) };
            if job.is_null() {
                return None;
            }
            let mut info: JobObjectExtendedLimitInformation = unsafe { std::mem::zeroed() };
            info.basic_limit_information.limit_flags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
            let ok = unsafe {
                SetInformationJobObject(
                    job,
                    JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS,
                    (&info as *const JobObjectExtendedLimitInformation).cast(),
                    std::mem::size_of::<JobObjectExtendedLimitInformation>() as u32,
                )
            };
            if ok == 0 {
                return None;
            }
            Some(Self(job))
        }

        pub fn assign(&self, process_handle: *mut c_void) {
            unsafe {
                let _ = AssignProcessToJobObject(self.0, process_handle);
            }
        }
    }
}

fn secret_file_path() -> PathBuf {
    #[cfg(target_os = "windows")]
    {
        let program_data =
            std::env::var("PROGRAMDATA").unwrap_or_else(|_| r"C:\ProgramData".to_string());
        PathBuf::from(program_data)
            .join("com.follow.mclash")
            .join("helper.secret")
    }
    #[cfg(not(target_os = "windows"))]
    {
        std::env::temp_dir()
            .join("com.follow.mclash")
            .join("helper.secret")
    }
}

fn init_or_generate_auth_secret() -> String {
    let secret = {
        #[cfg(target_os = "windows")]
        {
            win_sec::generate_random_hex_32().unwrap_or_default()
        }
        #[cfg(not(target_os = "windows"))]
        {
            let mut buf = [0u8; 32];
            if let Ok(mut f) = File::open("/dev/urandom") {
                let _ = f.read_exact(&mut buf);
            }
            buf.iter().map(|b| format!("{:02x}", b)).collect::<String>()
        }
    };
    let path = secret_file_path();
    #[cfg(target_os = "windows")]
    {
        if let Some(parent) = path.parent() {
            let _ = std::fs::create_dir_all(parent);
            if win_sec::has_reparse_point(parent) || win_sec::apply_interactive_only_dacl(parent, true).is_err() {
                return secret;
            }
        }
        // Remove any pre-existing file/hardlink before creating fresh inside the SYSTEM-protected parent dir,
        // so the newly created file immediately inherits the protected SY/BA/IU-read-only DACL at creation time.
        let _ = std::fs::remove_file(&path);
        if win_sec::has_reparse_point(&path) {
            return secret;
        }
        let mut opts = OpenOptions::new();
        opts.create_new(true)
            .write(true)
            .custom_flags(win_sec::FILE_FLAG_OPEN_REPARSE_POINT);
        if let Ok(mut f) = opts.open(&path) {
            if win_sec::apply_interactive_only_dacl(&path, false).is_ok() {
                let _ = f.write_all(secret.as_bytes());
                let _ = f.sync_all();
            } else {
                drop(f);
                let _ = std::fs::remove_file(&path);
            }
        }
    }
    #[cfg(not(target_os = "windows"))]
    {
        if let Some(parent) = path.parent() {
            let _ = std::fs::create_dir_all(parent);
        }
        if let Ok(mut f) = OpenOptions::new()
            .create(true)
            .write(true)
            .truncate(true)
            .open(&path)
        {
            let _ = f.write_all(secret.as_bytes());
            let _ = f.sync_all();
        }
    }
    secret
}

fn constant_time_eq(a: &str, b: &str) -> bool {
    let ab = a.as_bytes();
    let bb = b.as_bytes();
    if ab.len() != bb.len() || ab.is_empty() {
        return false;
    }
    let mut diff = 0u8;
    for (x, y) in ab.iter().zip(bb.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}

fn is_authorized_core_path(requested_path: &str) -> Result<PathBuf, String> {
    let requested = Path::new(requested_path);
    let canon_req = std::fs::canonicalize(requested)
        .map_err(|e| format!("Failed to resolve requested core path: {}", e))?;
    if cfg!(debug_assertions) {
        return Ok(canon_req);
    }
    let self_exe = std::env::current_exe()
        .and_then(std::fs::canonicalize)
        .map_err(|e| format!("Failed to resolve helper executable path: {}", e))?;
    let expected = self_exe
        .parent()
        .ok_or_else(|| "Helper executable has no parent directory".to_string())?
        .join("FlClashCore.exe");
    let canon_expected = std::fs::canonicalize(&expected)
        .map_err(|e| format!("Failed to resolve installed FlClashCore.exe: {}", e))?;
    if canon_req != canon_expected {
        return Err(format!(
            "Rejected untrusted core path: expected co-installed {}",
            canon_expected.display()
        ));
    }
    Ok(canon_req)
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
static PROCESS_OP_LOCK: Lazy<Mutex<()>> = Lazy::new(|| Mutex::new(()));
static AUTH_SECRET: Lazy<String> = Lazy::new(init_or_generate_auth_secret);
#[cfg(target_os = "windows")]
static CORE_JOB: Lazy<Option<win_sec::KillOnCloseJob>> = Lazy::new(win_sec::KillOnCloseJob::new);
#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
static FIREWALL_ALLOWLISTED_CORE: Lazy<Mutex<Option<PathBuf>>> = Lazy::new(|| Mutex::new(None));
#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
static FIREWALL_ARMED_GUARD_EXES: Lazy<Mutex<Option<Vec<String>>>> = Lazy::new(|| Mutex::new(None));

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
fn is_allowed_guard_executable_name(file_name: &str) -> bool {
    let lower = file_name.trim().to_ascii_lowercase();
    ALLOWED_GUARD_EXECUTABLES.contains(&lower.as_str())
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
fn validate_guard_executables(raw_paths: &[String]) -> Vec<String> {
    let mut accepted = Vec::new();
    let mut seen_lower = std::collections::HashSet::new();
    for raw in raw_paths.iter().take(24) {
        let trimmed = raw.trim();
        if trimmed.is_empty()
            || trimmed.contains('"')
            || trimmed.contains(';')
            || trimmed.chars().any(|c| c.is_control())
        {
            continue;
        }
        let candidate = Path::new(trimmed);
        if candidate
            .components()
            .any(|c| matches!(c, std::path::Component::ParentDir))
        {
            continue;
        }
        let meta = match std::fs::symlink_metadata(candidate) {
            Ok(m) => m,
            Err(_) => continue,
        };
        if !meta.is_file() || meta.file_type().is_symlink() {
            continue;
        }
        #[cfg(target_os = "windows")]
        {
            use std::os::windows::fs::MetadataExt;
            const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x0400;
            if (meta.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT) != 0 {
                continue;
            }
        }
        let canonical = match std::fs::canonicalize(candidate) {
            Ok(p) => p,
            Err(_) => continue,
        };
        let Some(name_os) = canonical.file_name() else {
            continue;
        };
        let Some(name_str) = name_os.to_str() else {
            continue;
        };
        if !is_allowed_guard_executable_name(name_str) {
            continue;
        }
        let clean = strip_windows_verbatim_prefix(&canonical.to_string_lossy());
        let dedup_key = clean.to_ascii_lowercase();
        if seen_lower.insert(dedup_key) {
            accepted.push(clean);
        }
    }
    accepted.sort_by_key(|p| p.to_ascii_lowercase());
    accepted
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
fn encode_base64_bytes(bytes: &[u8]) -> String {
    const TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let b0 = chunk[0] as u32;
        let b1 = if chunk.len() > 1 { chunk[1] as u32 } else { 0 };
        let b2 = if chunk.len() > 2 { chunk[2] as u32 } else { 0 };
        let triple = (b0 << 16) | (b1 << 8) | b2;
        out.push(TABLE[((triple >> 18) & 0x3f) as usize] as char);
        out.push(TABLE[((triple >> 12) & 0x3f) as usize] as char);
        if chunk.len() > 1 {
            out.push(TABLE[((triple >> 6) & 0x3f) as usize] as char);
        } else {
            out.push('=');
        }
        if chunk.len() > 2 {
            out.push(TABLE[(triple & 0x3f) as usize] as char);
        } else {
            out.push('=');
        }
    }
    out
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
fn encode_powershell_utf16le_base64(script: &str) -> String {
    let mut bytes = Vec::with_capacity(script.len() * 2);
    for unit in script.encode_utf16() {
        bytes.extend_from_slice(&unit.to_le_bytes());
    }
    encode_base64_bytes(&bytes)
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
fn ps_single_quote(raw: &str) -> String {
    format!("'{}'", raw.replace('\'', "''"))
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
fn build_guard_clear_powershell() -> String {
    "Get-NetFirewallRule -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like 'Mclash AI Fail-Closed Guard*' -or $_.Group -eq 'Mclash AI Fail-Closed Guard' } | Remove-NetFirewallRule -ErrorAction SilentlyContinue | Out-Null\n".to_string()
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
fn build_guard_sync_powershell(verified_executables: &[String]) -> String {
    let mut script = String::from("$ErrorActionPreference = 'Stop'\n");
    script.push_str(&build_guard_clear_powershell());
    let ipv4_literals = PUBLIC_IPV4_GUARD_RANGES
        .iter()
        .map(|r| ps_single_quote(r))
        .collect::<Vec<_>>()
        .join(", ");
    let exe_literals = verified_executables
        .iter()
        .map(|p| ps_single_quote(p))
        .collect::<Vec<_>>()
        .join(", ");
    script.push_str(
        "$ifaces = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name)\n\
         if ($ifaces.Count -eq 0) {\n\
           $ifaces = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch '^(Mclash|Meta|FlClash|Mihomo|SingTun|utun|Tailscale|ZeroTier|WireGuard|Loopback)' -and $_.InterfaceDescription -notmatch 'Wintun|WireGuard|TAP-Windows|Tailscale|ZeroTier|Loopback' } | Select-Object -ExpandProperty Name)\n\
         }\n\
         if ($ifaces.Count -eq 0) { exit 0 }\n",
    );
    script.push_str(&format!("$publicIpv4 = @({})\n", ipv4_literals));
    script.push_str(&format!("$staticExes = @({})\n", exe_literals));
    script.push_str(
        "$liveExes = @(Get-Process -Name 'Antigravity','agy','language_server_windows_x64','language_server_windows_arm64','language_server','claude','codex','ChatGPT','Cursor','Windsurf' -ErrorAction SilentlyContinue | ForEach-Object { $_.Path } | Where-Object { $_ -and (Test-Path -LiteralPath $_) })\n\
         $exes = @($staticExes + $liveExes | Select-Object -Unique)\n\
         if ($exes.Count -eq 0) { exit 0 }\n",
    );
    script.push_str(
        "$idx = 0\n\
         foreach ($exe in $exes) {\n\
           if (-not (Test-Path -LiteralPath $exe)) { continue }\n\
           $idx++\n\
           New-NetFirewallRule -DisplayName \"Mclash AI Fail-Closed Guard #$idx (IPv4)\" -Group 'Mclash AI Fail-Closed Guard' -Direction Outbound -Action Block -Profile Any -Enabled True -Program $exe -InterfaceAlias $ifaces -RemoteAddress $publicIpv4 | Out-Null\n\
           New-NetFirewallRule -DisplayName \"Mclash AI Fail-Closed Guard #$idx (IPv6)\" -Group 'Mclash AI Fail-Closed Guard' -Direction Outbound -Action Block -Profile Any -Enabled True -Program $exe -InterfaceAlias $ifaces -RemoteAddress '2000::/3' | Out-Null\n\
         }\n",
    );
    script
}

#[cfg(target_os = "windows")]
fn run_hidden_powershell_script(script: &str) -> Result<(), String> {
    let sys_root = std::env::var("SystemRoot").unwrap_or_else(|_| r"C:\Windows".to_string());
    let ps_exe = PathBuf::from(sys_root)
        .join("System32")
        .join("WindowsPowerShell")
        .join("v1.0")
        .join("powershell.exe");
    let encoded = encode_powershell_utf16le_base64(script);
    let mut cmd = Command::new(&ps_exe);
    cmd.args([
        "-NoProfile",
        "-NonInteractive",
        "-WindowStyle",
        "Hidden",
        "-EncodedCommand",
        &encoded,
    ])
    .stdin(Stdio::null())
    .stdout(Stdio::null())
    .stderr(Stdio::piped())
    .creation_flags(CREATE_NO_WINDOW);
    match cmd.output() {
        Ok(out) if out.status.success() => Ok(()),
        Ok(out) => {
            let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
            Err(format!(
                "powershell guard exited {:?}: {}",
                out.status.code(),
                err
            ))
        }
        Err(e) => Err(format!("failed to spawn powershell guard: {}", e)),
    }
}

pub fn sync_guard_sync(params: GuardSyncParams) -> String {
    let verified = validate_guard_executables(&params.executables);
    let mut armed = FIREWALL_ARMED_GUARD_EXES
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    if !params.force && armed.as_ref() == Some(&verified) {
        return String::new();
    }
    #[cfg(target_os = "windows")]
    {
        let script = build_guard_sync_powershell(&verified);
        if let Err(err) = run_hidden_powershell_script(&script) {
            log_message(format!("[wfp-guard] sync failed: {}", err));
            return err;
        }
    }
    *armed = Some(verified);
    String::new()
}

pub fn clear_guard_sync() -> String {
    let mut armed = FIREWALL_ARMED_GUARD_EXES
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    #[cfg(target_os = "windows")]
    {
        let script = build_guard_clear_powershell();
        if let Err(err) = run_hidden_powershell_script(&script) {
            log_message(format!("[wfp-guard] clear failed: {}", err));
            return err;
        }
    }
    *armed = None;
    String::new()
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
fn strip_windows_verbatim_prefix(raw: &str) -> String {
    raw.strip_prefix(r"\\?\").unwrap_or(raw).to_string()
}

#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
fn build_firewall_rule_commands(core_path: &Path) -> Vec<Vec<String>> {
    let clean_prog = format!("program={}", strip_windows_verbatim_prefix(&core_path.to_string_lossy()));
    vec![
        vec![
            "advfirewall".to_string(),
            "firewall".to_string(),
            "delete".to_string(),
            "rule".to_string(),
            "name=Mclash Core".to_string(),
        ],
        vec![
            "advfirewall".to_string(),
            "firewall".to_string(),
            "add".to_string(),
            "rule".to_string(),
            "name=Mclash Core".to_string(),
            "dir=in".to_string(),
            "action=allow".to_string(),
            clean_prog.clone(),
            "enable=yes".to_string(),
            "profile=any".to_string(),
        ],
        vec![
            "advfirewall".to_string(),
            "firewall".to_string(),
            "add".to_string(),
            "rule".to_string(),
            "name=Mclash Core".to_string(),
            "dir=out".to_string(),
            "action=allow".to_string(),
            clean_prog,
            "enable=yes".to_string(),
            "profile=any".to_string(),
        ],
    ]
}

#[cfg(target_os = "windows")]
fn ensure_core_firewall_rules(verified_path: &Path) {
    {
        let guard = FIREWALL_ALLOWLISTED_CORE
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        if guard.as_deref() == Some(verified_path) {
            return;
        }
    }
    let sys_root = std::env::var("SystemRoot").unwrap_or_else(|_| r"C:\Windows".to_string());
    let netsh = PathBuf::from(sys_root).join("System32").join("netsh.exe");
    let mut all_ok = true;
    for (idx, args) in build_firewall_rule_commands(verified_path).into_iter().enumerate() {
        let mut fw_cmd = Command::new(&netsh);
        fw_cmd
            .args(&args)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .creation_flags(CREATE_NO_WINDOW);
        match fw_cmd.status() {
            Ok(st) if idx == 0 || st.success() => {}
            Ok(st) => {
                all_ok = false;
                log_message(format!(
                    "[firewall] netsh rule step {} exited with {:?}",
                    idx,
                    st.code()
                ));
            }
            Err(e) => {
                all_ok = false;
                log_message(format!("[firewall] failed to run netsh step {}: {}", idx, e));
            }
        }
    }
    if all_ok {
        let mut guard = FIREWALL_ALLOWLISTED_CORE
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        *guard = Some(verified_path.to_path_buf());
    }
}

fn stop_locked(process: &mut Option<std::process::Child>) {
    if let Some(mut child) = process.take() {
        let _ = child.kill();
        let _ = child.wait();
    }
}

pub fn stop_sync() -> String {
    let _op_guard = PROCESS_OP_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut process = PROCESS.lock().unwrap_or_else(|e| e.into_inner());
    stop_locked(&mut process);
    "".to_string()
}

fn start_sync(start_params: StartParams) -> String {
    if !is_valid_pipe_arg(&start_params.arg) {
        let msg = format!(
            "Rejected invalid IPC pipe argument: expected {}<id>",
            EXPECTED_PIPE_PREFIX
        );
        log_message(msg.clone());
        return msg;
    }

    let verified_path = match is_authorized_core_path(&start_params.path) {
        Ok(p) => p,
        Err(msg) => {
            log_message(msg.clone());
            return msg;
        }
    };
    let verified_path_str = verified_path.to_string_lossy().to_string();

    // Serialize all stop/verify/spawn transitions so concurrent /start calls
    // can never race or orphan a second SYSTEM FlClashCore.exe process.
    let _op_guard = PROCESS_OP_LOCK.lock().unwrap_or_else(|e| e.into_inner());

    let _locked_core_file: Option<File>;
    if !cfg!(debug_assertions) {
        let expected_token = env!("TOKEN");
        if expected_token.trim().is_empty() {
            return "Helper TOKEN was not embedded at compile time.".to_string();
        }
        match open_and_hash_locked(&verified_path_str) {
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

    let mut process = PROCESS.lock().unwrap_or_else(|e| e.into_inner());
    stop_locked(&mut process);

    #[cfg(target_os = "windows")]
    ensure_core_firewall_rules(&verified_path);

    let mut cmd = Command::new(&verified_path);
    cmd.stderr(Stdio::piped()).arg(&start_params.arg);
    #[cfg(target_os = "windows")]
    {
        cmd.creation_flags(CREATE_NO_WINDOW);
    }

    let spawn_res = cmd.spawn();
    // Explicitly hold the read-only share lock across spawn() to defeat TOCTOU swaps.
    drop(_locked_core_file);

    match spawn_res {
        Ok(mut child) => {
            #[cfg(target_os = "windows")]
            if let Some(ref job) = *CORE_JOB {
                job.assign(child.as_raw_handle() as *mut std::ffi::c_void);
            }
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
            *process = Some(child);
            "".to_string()
        }
        Err(e) => {
            log_message(e.to_string());
            e.to_string()
        }
    }
}

fn log_message(message: String) {
    let mut log_buffer = LOGS.lock().unwrap_or_else(|e| e.into_inner());
    if log_buffer.len() == 100 {
        log_buffer.pop_front();
    }
    log_buffer.push_back(format!("{}\n", message));
}

fn get_logs() -> String {
    let log_buffer = LOGS.lock().unwrap_or_else(|e| e.into_inner());
    log_buffer
        .iter()
        .cloned()
        .collect::<Vec<String>>()
        .join("\n")
}

fn is_request_authorized(header_val: Option<String>) -> bool {
    let expected = AUTH_SECRET.as_str();
    if expected.is_empty() {
        return cfg!(debug_assertions);
    }
    match header_val {
        Some(provided) => constant_time_eq(provided.trim(), expected),
        None => false,
    }
}

pub async fn run_service() -> anyhow::Result<()> {
    // Eagerly materialize helper.secret before binding 127.0.0.1:47895.
    let _ = AUTH_SECRET.as_str();

    let auth_header = warp::header::optional::<String>(AUTH_HEADER_NAME);

    let api_ping = warp::get()
        .and(warp::path("ping"))
        .and(warp::path::end())
        .and(auth_header)
        .map(|hdr: Option<String>| {
            if !is_request_authorized(hdr) {
                return warp::reply::with_status("unauthorized".to_string(), StatusCode::UNAUTHORIZED);
            }
            warp::reply::with_status(env!("TOKEN").to_string(), StatusCode::OK)
        });

    let api_start = warp::post()
        .and(warp::path("start"))
        .and(warp::path::end())
        .and(auth_header)
        .and(warp::body::content_length_limit(4096))
        .and(warp::body::json())
        .and_then(|hdr: Option<String>, start_params: StartParams| async move {
            if !is_request_authorized(hdr) {
                return Ok::<_, std::convert::Infallible>(warp::reply::with_status(
                    "unauthorized".to_string(),
                    StatusCode::UNAUTHORIZED,
                ));
            }
            let body = tokio::task::spawn_blocking(move || start_sync(start_params))
                .await
                .unwrap_or_else(|e| format!("helper spawn_blocking error: {}", e));
            Ok(warp::reply::with_status(body, StatusCode::OK))
        });

    let api_stop = warp::post()
        .and(warp::path("stop"))
        .and(warp::path::end())
        .and(auth_header)
        .and_then(|hdr: Option<String>| async move {
            if !is_request_authorized(hdr) {
                return Ok::<_, std::convert::Infallible>(warp::reply::with_status(
                    "unauthorized".to_string(),
                    StatusCode::UNAUTHORIZED,
                ));
            }
            let body = tokio::task::spawn_blocking(stop_sync)
                .await
                .unwrap_or_else(|e| format!("helper stop error: {}", e));
            Ok(warp::reply::with_status(body, StatusCode::OK))
        });

    let api_logs = warp::get()
        .and(warp::path("logs"))
        .and(warp::path::end())
        .and(auth_header)
        .map(|hdr: Option<String>| {
            if !is_request_authorized(hdr) {
                return warp::reply::with_status(
                    warp::reply::with_header("unauthorized".to_string(), "Content-Type", "text/plain"),
                    StatusCode::UNAUTHORIZED,
                );
            }
            warp::reply::with_status(
                warp::reply::with_header(get_logs(), "Content-Type", "text/plain"),
                StatusCode::OK,
            )
        });

    let api_guard_sync = warp::post()
        .and(warp::path("guard"))
        .and(warp::path("sync"))
        .and(warp::path::end())
        .and(auth_header)
        .and(warp::body::content_length_limit(16384))
        .and(warp::body::json())
        .and_then(|hdr: Option<String>, params: GuardSyncParams| async move {
            if !is_request_authorized(hdr) {
                return Ok::<_, std::convert::Infallible>(warp::reply::with_status(
                    "unauthorized".to_string(),
                    StatusCode::UNAUTHORIZED,
                ));
            }
            let body = tokio::task::spawn_blocking(move || sync_guard_sync(params))
                .await
                .unwrap_or_else(|e| format!("helper guard sync error: {}", e));
            Ok(warp::reply::with_status(body, StatusCode::OK))
        });

    let api_guard_clear = warp::post()
        .and(warp::path("guard"))
        .and(warp::path("clear"))
        .and(warp::path::end())
        .and(auth_header)
        .and_then(|hdr: Option<String>| async move {
            if !is_request_authorized(hdr) {
                return Ok::<_, std::convert::Infallible>(warp::reply::with_status(
                    "unauthorized".to_string(),
                    StatusCode::UNAUTHORIZED,
                ));
            }
            let body = tokio::task::spawn_blocking(clear_guard_sync)
                .await
                .unwrap_or_else(|e| format!("helper guard clear error: {}", e));
            Ok(warp::reply::with_status(body, StatusCode::OK))
        });

    warp::serve(
        api_ping
            .or(api_start)
            .or(api_stop)
            .or(api_logs)
            .or(api_guard_sync)
            .or(api_guard_clear),
    )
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

    #[test]
    fn constant_time_secret_comparison_rejects_mismatches() {
        assert!(constant_time_eq("abcdef012345", "abcdef012345"));
        assert!(!constant_time_eq("abcdef012345", "abcdef012346"));
        assert!(!constant_time_eq("abcdef012345", "short"));
        assert!(!constant_time_eq("", ""));
    }

    #[test]
    fn builds_clean_windows_firewall_commands_without_verbatim_prefix() {
        let _ = strip_windows_verbatim_prefix(r"C:\Program Files\Mclash\FlClashCore.exe");
        let cmds = build_firewall_rule_commands(Path::new(
            r"\\?\C:\Program Files\Mclash\FlClashCore.exe",
        ));
        assert_eq!(cmds.len(), 3);
        assert_eq!(
            cmds[1],
            vec![
                "advfirewall",
                "firewall",
                "add",
                "rule",
                "name=Mclash Core",
                "dir=in",
                "action=allow",
                r"program=C:\Program Files\Mclash\FlClashCore.exe",
                "enable=yes",
                "profile=any",
            ]
        );
    }

    #[test]
    fn guard_executable_validator_accepts_only_real_allowlisted_ai_binaries() {
        let dir = std::env::temp_dir().join(format!("mclash_guard_test_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();

        let agy_ls = dir.join("language_server_windows_x64.exe");
        let claude_bin = dir.join("claude.exe");
        let forbidden_sys = dir.join("svchost.exe");
        let forbidden_mclash = dir.join("FlClashCore.exe");
        for f in [&agy_ls, &claude_bin, &forbidden_sys, &forbidden_mclash] {
            std::fs::write(f, b"MZ-stub").unwrap();
        }

        let validated = validate_guard_executables(&[
            agy_ls.to_string_lossy().to_string(),
            claude_bin.to_string_lossy().to_string(),
            forbidden_sys.to_string_lossy().to_string(),
            forbidden_mclash.to_string_lossy().to_string(),
            dir.join("missing_codex.exe").to_string_lossy().to_string(),
            format!("{}; Remove-Item C:\\", agy_ls.to_string_lossy()),
        ]);

        let _ = std::fs::remove_dir_all(&dir);

        assert_eq!(validated.len(), 2);
        assert!(validated.iter().any(|p| p.ends_with("claude.exe")));
        assert!(validated
            .iter()
            .any(|p| p.ends_with("language_server_windows_x64.exe")));
    }

    #[test]
    fn guard_powershell_builder_scopes_physical_nics_and_excludes_tun_and_fake_ip() {
        let script = build_guard_sync_powershell(&[
            r"C:\Users\Alice\AppData\Local\Programs\Antigravity\Antigravity.exe".to_string(),
            r"C:\Users\O'Connor\bin\claude.exe".to_string(),
        ]);
        assert!(script.contains("Mclash AI Fail-Closed Guard #$idx (IPv4)"));
        assert!(script.contains("Mclash AI Fail-Closed Guard #$idx (IPv6)"));
        assert!(script.contains("-InterfaceAlias $ifaces"));
        assert!(script.contains("$liveExes = @(Get-Process -Name"));
        assert!(script.contains("'198.20.0.0-223.255.255.255'"));
        assert!(!script.contains("198.18."));
        assert!(!script.contains("127.0.0."));
        assert!(script.contains("O''Connor"));

        let encoded = encode_powershell_utf16le_base64("Write-Output 'ok'");
        assert!(!encoded.is_empty());
    }
}
