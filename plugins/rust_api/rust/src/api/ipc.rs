use crate::frb_generated::StreamSink;
use flutter_rust_bridge::for_generated::SseCodec;
use flutter_rust_bridge::frb;
use interprocess::local_socket::prelude::*;
use interprocess::local_socket::{GenericFilePath, ListenerNonblockingMode, ListenerOptions};
use std::io::{self, Read, Write};
use std::path::Path;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::mpsc::{self, Sender};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

#[cfg(unix)]
use std::os::fd::{AsFd, AsRawFd, OwnedFd};

const MAX_IPC_FRAME_BYTES: usize = 32 * 1024 * 1024;

macro_rules! ipc_debug {
    ($($arg:tt)*) => {
        #[cfg(debug_assertions)]
        eprintln!($($arg)*);
    };
}

static RUNNING: AtomicBool = AtomicBool::new(false);
static CONNECTED: AtomicBool = AtomicBool::new(false);
static LAST_ERROR: Mutex<Option<String>> = Mutex::new(None);
static GENERATION: AtomicU64 = AtomicU64::new(0);
#[cfg(unix)]
static SHUTDOWN_FD: Mutex<Option<OwnedFd>> = Mutex::new(None);
#[cfg(windows)]
static READER_THREAD_HANDLE: Mutex<Option<usize>> = Mutex::new(None);

#[cfg(windows)]
mod win_ipc {
    use interprocess::os::windows::security_descriptor::SecurityDescriptor;
    use std::ffi::c_void;
    use std::io;
    use std::ptr;
    use widestring::U16CString;

    const TOKEN_QUERY: u32 = 0x0008;
    const TOKEN_USER_CLASS: i32 = 1;
    const DUPLICATE_SAME_ACCESS: u32 = 0x00000002;

    #[repr(C)]
    struct SidAndAttributes {
        sid: *mut c_void,
        attributes: u32,
    }

    #[link(name = "kernel32")]
    extern "system" {
        fn GetCurrentProcess() -> *mut c_void;
        fn GetCurrentThread() -> *mut c_void;
        fn DuplicateHandle(
            h_source_process_handle: *mut c_void,
            h_source_handle: *mut c_void,
            h_target_process_handle: *mut c_void,
            lp_target_handle: *mut *mut c_void,
            dw_desired_access: u32,
            b_inherit_handle: i32,
            dw_options: u32,
        ) -> i32;
        fn CancelSynchronousIo(h_thread: *mut c_void) -> i32;
        fn CloseHandle(h_object: *mut c_void) -> i32;
        fn LocalFree(h_mem: *mut c_void) -> *mut c_void;
    }

    #[link(name = "advapi32")]
    extern "system" {
        fn OpenProcessToken(
            process_handle: *mut c_void,
            desired_access: u32,
            token_handle: *mut *mut c_void,
        ) -> i32;
        fn GetTokenInformation(
            token_handle: *mut c_void,
            token_information_class: i32,
            token_information: *mut c_void,
            token_information_length: u32,
            return_length: *mut u32,
        ) -> i32;
        fn ConvertSidToStringSidW(sid: *mut c_void, string_sid: *mut *mut u16) -> i32;
    }

    fn current_user_sid_string() -> Option<String> {
        let mut token: *mut c_void = ptr::null_mut();
        if unsafe { OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut token) } == 0
            || token.is_null()
        {
            return None;
        }
        let mut needed: u32 = 0;
        unsafe {
            let _ = GetTokenInformation(token, TOKEN_USER_CLASS, ptr::null_mut(), 0, &mut needed);
        }
        if needed == 0 {
            unsafe {
                let _ = CloseHandle(token);
            }
            return None;
        }
        let mut buf = vec![0u8; needed as usize];
        let ok = unsafe {
            GetTokenInformation(
                token,
                TOKEN_USER_CLASS,
                buf.as_mut_ptr().cast(),
                needed,
                &mut needed,
            )
        };
        unsafe {
            let _ = CloseHandle(token);
        }
        if ok == 0 {
            return None;
        }
        let sid_attr = unsafe { &*(buf.as_ptr() as *const SidAndAttributes) };
        let mut wide_ptr: *mut u16 = ptr::null_mut();
        if unsafe { ConvertSidToStringSidW(sid_attr.sid, &mut wide_ptr) } == 0
            || wide_ptr.is_null()
        {
            return None;
        }
        let mut len = 0usize;
        unsafe {
            while *wide_ptr.add(len) != 0 {
                len += 1;
            }
        }
        let slice = unsafe { std::slice::from_raw_parts(wide_ptr, len) };
        let out = String::from_utf16_lossy(slice);
        unsafe {
            let _ = LocalFree(wide_ptr.cast());
        }
        Some(out)
    }

    pub fn build_pipe_security_descriptor() -> io::Result<SecurityDescriptor> {
        // Restrict pipe access strictly to NT AUTHORITY\SYSTEM (SY), Builtin\Admins (BA),
        // and the exact current interactive user SID (blocks Everyone/Anonymous/other users).
        let sddl = match current_user_sid_string() {
            Some(user_sid) => format!("D:P(A;;GA;;;SY)(A;;GA;;;BA)(A;;GA;;;{})", user_sid),
            None => "D:P(A;;GA;;;SY)(A;;GA;;;BA)(A;;GA;;;OW)".to_string(),
        };
        let wide = U16CString::from_str(&sddl)
            .map_err(|e| io::Error::new(io::ErrorKind::InvalidInput, e.to_string()))?;
        SecurityDescriptor::deserialize(wide.as_ucstr())
    }

    pub fn duplicate_current_thread_handle() -> Option<usize> {
        let mut dup: *mut c_void = ptr::null_mut();
        let proc_h = unsafe { GetCurrentProcess() };
        let thread_h = unsafe { GetCurrentThread() };
        let ok = unsafe {
            DuplicateHandle(
                proc_h,
                thread_h,
                proc_h,
                &mut dup,
                0,
                0,
                DUPLICATE_SAME_ACCESS,
            )
        };
        if ok == 0 || dup.is_null() {
            None
        } else {
            Some(dup as usize)
        }
    }

    pub fn cancel_and_close_thread_handle(raw: usize) {
        if raw != 0 {
            let h = raw as *mut c_void;
            unsafe {
                let _ = CancelSynchronousIo(h);
                let _ = CloseHandle(h);
            }
        }
    }
}

struct ServerState {
    tx: Option<Sender<Vec<u8>>>,
    handle: Option<thread::JoinHandle<()>>,
}

static STATE: Mutex<ServerState> = Mutex::new(ServerState {
    tx: None,
    handle: None,
});

const TYPE_READY: u8 = 0x00;
const TYPE_CONNECTED: u8 = 0x01;
const TYPE_DISCONNECTED: u8 = 0x02;
const TYPE_DATA: u8 = 0x03;
const TYPE_ERROR: u8 = 0x04;

fn make_frame(ty: u8, payload: &[u8]) -> Vec<u8> {
    let mut v = Vec::with_capacity(1 + payload.len());
    v.push(ty);
    v.extend_from_slice(payload);
    v
}

fn cleanup_socket(path: &str) {
    #[cfg(unix)]
    {
        if Path::new(path).exists() {
            let _ = std::fs::remove_file(path);
        }
    }
    #[cfg(windows)]
    {
        let _ = path;
    }
}

#[frb]
pub fn restart_ipc_server(
    name: String,
    sink: StreamSink<Vec<u8>, SseCodec>,
) -> Result<(), String> {
    let new_gen = GENERATION.fetch_add(1, Ordering::SeqCst) + 1;
    ipc_debug!("[IPC] restart_ipc_server: gen={new_gen}, name={name}");

    RUNNING.store(false, Ordering::SeqCst);
    CONNECTED.store(false, Ordering::SeqCst);
    shutdown_old_fd();

    let old_handle = STATE
        .lock()
        .map(|mut guard| {
            guard.tx = None;
            guard.handle.take()
        })
        .unwrap_or(None);
    if let Some(handle) = old_handle {
        ipc_debug!("[IPC] restart_ipc_server: joining old thread...");
        let _ = handle.join();
        ipc_debug!("[IPC] restart_ipc_server: old thread joined");
    }

    cleanup_socket(&name);

    RUNNING.store(true, Ordering::SeqCst);
    ipc_debug!("[IPC] restart_ipc_server: RUNNING=true, spawning io_loop");

    let handle = thread::Builder::new()
        .name("ipc-server".into())
        .spawn(move || io_loop(name, sink, new_gen))
        .map_err(|e| {
            RUNNING.store(false, Ordering::SeqCst);
            ipc_debug!("[IPC] restart_ipc_server: spawn failed: {e}");
            format!("Failed to spawn thread: {e}")
        })?;

    if let Ok(mut guard) = STATE.lock() {
        guard.handle = Some(handle);
    }
    ipc_debug!("[IPC] restart_ipc_server: done, thread spawned");

    Ok(())
}

#[cfg(unix)]
fn shutdown_old_fd() {
    if let Ok(mut guard) = SHUTDOWN_FD.lock() {
        if let Some(owned) = guard.take() {
            let raw = owned.as_raw_fd();
            ipc_debug!("[IPC] shutdown_old_fd: shutting down fd={raw}");
            if unsafe { libc::shutdown(raw, libc::SHUT_RDWR) } != 0 {
                ipc_debug!(
                    "[IPC] shutdown_old_fd: shutdown failed: {}",
                    io::Error::last_os_error()
                );
            }
        }
    }
}

#[cfg(windows)]
fn shutdown_old_fd() {
    if let Ok(mut guard) = READER_THREAD_HANDLE.lock() {
        if let Some(raw) = guard.take() {
            win_ipc::cancel_and_close_thread_handle(raw);
        }
    }
}

#[cfg(not(any(unix, windows)))]
fn shutdown_old_fd() {}

#[frb]
pub fn stop_ipc_server() -> Result<(), String> {
    ipc_debug!(
        "[IPC] stop_ipc_server: RUNNING={}",
        RUNNING.load(Ordering::SeqCst)
    );
    if !RUNNING.load(Ordering::SeqCst) {
        return Err("IPC server is not running".into());
    }

    GENERATION.fetch_add(1, Ordering::SeqCst);
    RUNNING.store(false, Ordering::SeqCst);
    CONNECTED.store(false, Ordering::SeqCst);
    shutdown_old_fd();
    if let Ok(mut guard) = STATE.lock() {
        guard.tx = None;
        if let Some(handle) = guard.handle.take() {
            ipc_debug!("[IPC] stop_ipc_server: joining old thread...");
            let _ = handle.join();
            ipc_debug!("[IPC] stop_ipc_server: old thread joined");
        }
    }
    Ok(())
}

#[frb]
pub fn ipc_server_status() -> bool {
    RUNNING.load(Ordering::SeqCst)
}

#[frb]
pub fn is_ipc_connected() -> bool {
    CONNECTED.load(Ordering::SeqCst)
}

#[frb]
pub fn send_ipc_message(data: Vec<u8>) -> Result<(), String> {
    if !CONNECTED.load(Ordering::SeqCst) {
        return Err("IPC client is not connected".into());
    }
    if let Ok(mut guard) = LAST_ERROR.lock() {
        if let Some(err) = guard.take() {
            ipc_debug!("[IPC] send_ipc_message: returning cached error: {err}");
            return Err(err);
        }
    }
    let guard = STATE.lock().map_err(|e| format!("Lock poisoned: {e}"))?;
    let tx = guard.tx.as_ref().ok_or("IPC server is not running")?;
    tx.send(data)
        .map_err(|e| format!("Failed to send: {e}"))
}

fn write_frame(mut writer: impl Write, data: &[u8]) -> io::Result<()> {
    let len = data.len() as u32;
    writer.write_all(&len.to_le_bytes())?;
    writer.write_all(data)?;
    writer.flush()
}

fn read_frame(mut reader: impl Read) -> io::Result<Vec<u8>> {
    let mut len_buf = [0u8; 4];
    reader.read_exact(&mut len_buf)?;
    let len = u32::from_le_bytes(len_buf) as usize;
    if len == 0 || len > MAX_IPC_FRAME_BYTES {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            format!("invalid IPC frame length: {}", len),
        ));
    }
    let mut payload = vec![0u8; len];
    reader.read_exact(&mut payload)?;
    Ok(payload)
}

fn is_current_gen(gen: u64) -> bool {
    GENERATION.load(Ordering::SeqCst) == gen
}

fn emit_if_current(sink: &StreamSink<Vec<u8>, SseCodec>, gen: u64, frame: Vec<u8>) -> bool {
    if !is_current_gen(gen) || !RUNNING.load(Ordering::SeqCst) {
        return false;
    }
    sink.add(frame).is_ok()
}

fn tune_unix_stream_buffers(stream: &LocalSocketStream) {
    #[cfg(unix)]
    {
        let LocalSocketStream::UdSocket(ref s) = stream;
        let raw_fd = s.as_fd().as_raw_fd();
        for sz in [512 * 1024i32, 256 * 1024i32, 128 * 1024i32] {
            let rc = unsafe {
                libc::setsockopt(
                    raw_fd,
                    libc::SOL_SOCKET,
                    libc::SO_SNDBUF,
                    (&sz as *const libc::c_int).cast(),
                    std::mem::size_of::<libc::c_int>() as libc::socklen_t,
                )
            };
            if rc == 0 {
                break;
            }
        }
        for sz in [512 * 1024i32, 256 * 1024i32, 128 * 1024i32] {
            let rc = unsafe {
                libc::setsockopt(
                    raw_fd,
                    libc::SOL_SOCKET,
                    libc::SO_RCVBUF,
                    (&sz as *const libc::c_int).cast(),
                    std::mem::size_of::<libc::c_int>() as libc::socklen_t,
                )
            };
            if rc == 0 {
                break;
            }
        }
    }
    #[cfg(not(unix))]
    {
        let _ = stream;
    }
}

fn save_shutdown_fd(stream: &LocalSocketStream) {
    #[cfg(unix)]
    {
        let LocalSocketStream::UdSocket(ref s) = stream;
        if let Ok(cloned) = s.as_fd().try_clone_to_owned() {
            if let Ok(mut guard) = SHUTDOWN_FD.lock() {
                *guard = Some(cloned);
            }
        }
    }
    #[cfg(windows)]
    {
        let _ = stream;
        if let Ok(mut guard) = READER_THREAD_HANDLE.lock() {
            if let Some(prev) = guard.take() {
                win_ipc::cancel_and_close_thread_handle(prev);
            }
            *guard = win_ipc::duplicate_current_thread_handle();
        }
    }
    #[cfg(not(any(unix, windows)))]
    {
        let _ = stream;
    }
}

fn clear_shutdown_fd() {
    #[cfg(unix)]
    {
        if let Ok(mut guard) = SHUTDOWN_FD.lock() {
            *guard = None;
        }
    }
    #[cfg(windows)]
    {
        if let Ok(mut guard) = READER_THREAD_HANDLE.lock() {
            if let Some(raw) = guard.take() {
                win_ipc::cancel_and_close_thread_handle(raw);
            }
        }
    }
}

fn io_loop(name: String, sink: StreamSink<Vec<u8>, SseCodec>, gen: u64) {
    ipc_debug!("[IPC] io_loop[{gen}]: started");

    let fs_name = match name.clone().to_fs_name::<GenericFilePath>() {
        Ok(n) => n,
        Err(e) => {
            ipc_debug!("[IPC] io_loop[{gen}]: name error: {e}");
            let _ = sink.add(make_frame(TYPE_ERROR, format!("name error: {e}").as_bytes()));
            if is_current_gen(gen) {
                RUNNING.store(false, Ordering::SeqCst);
            }
            return;
        }
    };

    #[cfg(unix)]
    if let Some(parent) = Path::new(&name).parent() {
        use std::os::unix::fs::DirBuilderExt;
        let _ = std::fs::DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(parent);
    }

    let listener_opts = {
        let base = ListenerOptions::new().name(fs_name);
        #[cfg(windows)]
        {
            use interprocess::os::windows::local_socket::ListenerOptionsExt;
            match win_ipc::build_pipe_security_descriptor() {
                Ok(sd) => base.security_descriptor(sd),
                Err(e) => {
                    let _ = sink.add(make_frame(
                        TYPE_ERROR,
                        format!("pipe security descriptor error: {e}").as_bytes(),
                    ));
                    if is_current_gen(gen) {
                        RUNNING.store(false, Ordering::SeqCst);
                    }
                    return;
                }
            }
        }
        #[cfg(not(windows))]
        {
            base
        }
    };

    let listener = match listener_opts.create_sync() {
        Ok(l) => l,
        Err(e) => {
            ipc_debug!("[IPC] io_loop[{gen}]: bind error: {e}");
            let _ = sink.add(make_frame(TYPE_ERROR, format!("bind error: {e}").as_bytes()));
            if is_current_gen(gen) {
                RUNNING.store(false, Ordering::SeqCst);
            }
            return;
        }
    };

    #[cfg(unix)]
    if let Ok(c_path) = std::ffi::CString::new(name.as_bytes()) {
        unsafe {
            let _ = libc::chmod(c_path.as_ptr(), 0o600);
        }
    }

    if let Err(e) = listener.set_nonblocking(ListenerNonblockingMode::Accept) {
        ipc_debug!("[IPC] io_loop[{gen}]: set_nonblocking error: {e}");
        let _ = sink.add(make_frame(
            TYPE_ERROR,
            format!("set_nonblocking error: {e}").as_bytes(),
        ));
        if is_current_gen(gen) {
            RUNNING.store(false, Ordering::SeqCst);
        }
        return;
    }

    ipc_debug!("[IPC] io_loop[{gen}]: listener bound, sending TYPE_READY");
    let _ = emit_if_current(&sink, gen, make_frame(TYPE_READY, &[]));

    while RUNNING.load(Ordering::SeqCst) && is_current_gen(gen) {
        let stream = match listener.accept() {
            Ok(s) => {
                ipc_debug!("[IPC] io_loop[{gen}]: client accepted");
                s
            }
            Err(e) if e.kind() == io::ErrorKind::WouldBlock => {
                thread::sleep(Duration::from_millis(100));
                continue;
            }
            Err(e) => {
                ipc_debug!("[IPC] io_loop[{gen}]: accept error: {e}");
                let _ = emit_if_current(
                    &sink,
                    gen,
                    make_frame(TYPE_ERROR, format!("accept error: {e}").as_bytes()),
                );
                break;
            }
        };

        if let Err(e) = stream.set_nonblocking(false) {
            ipc_debug!("[IPC] io_loop[{gen}]: set_nonblocking(false) error: {e}");
            let _ = emit_if_current(
                &sink,
                gen,
                make_frame(TYPE_ERROR, format!("stream nonblocking error: {e}").as_bytes()),
            );
            continue;
        }

        tune_unix_stream_buffers(&stream);
        save_shutdown_fd(&stream);

        let (tx, rx) = mpsc::channel::<Vec<u8>>();
        if let Ok(mut guard) = STATE.lock() {
            guard.tx = Some(tx);
        }

        ipc_debug!("[IPC] io_loop[{gen}]: client connected, sending TYPE_CONNECTED");
        CONNECTED.store(true, Ordering::SeqCst);
        if !emit_if_current(&sink, gen, make_frame(TYPE_CONNECTED, &[])) {
            ipc_debug!("[IPC] io_loop[{gen}]: sink closed on TYPE_CONNECTED");
            if is_current_gen(gen) {
                CONNECTED.store(false, Ordering::SeqCst);
            }
            clear_shutdown_fd();
            break;
        }

        let (recv_half, send_half) = stream.split();
        let running = Arc::new(AtomicBool::new(true));
        let wr = Arc::clone(&running);

        let (err_tx, err_rx) = mpsc::channel::<String>();

        let writer = thread::spawn(move || {
            let mut sender = send_half;
            while wr.load(Ordering::SeqCst) {
                match rx.recv() {
                    Ok(data) => {
                        if let Err(e) = write_frame(&mut sender, &data) {
                            let _ = err_tx.send(format!("write error: {e}"));
                            break;
                        }
                    }
                    Err(mpsc::RecvError) => break,
                }
            }
            wr.store(false, Ordering::SeqCst);
        });

        let mut receiver = recv_half;
        loop {
            match read_frame(&mut receiver) {
                Ok(data) => {
                    if !emit_if_current(&sink, gen, make_frame(TYPE_DATA, &data)) {
                        ipc_debug!("[IPC] io_loop[{gen}]: sink closed on TYPE_DATA");
                        break;
                    }
                }
                Err(e) => {
                    ipc_debug!("[IPC] io_loop[{gen}]: read error: {e}");
                    let _ = emit_if_current(
                        &sink,
                        gen,
                        make_frame(TYPE_ERROR, format!("read error: {e}").as_bytes()),
                    );
                    break;
                }
            }
        }

        running.store(false, Ordering::SeqCst);

        clear_shutdown_fd();

        if is_current_gen(gen) {
            if let Ok(mut guard) = STATE.lock() {
                guard.tx = None;
            }
        }
        writer.join().ok();

        if let Ok(msg) = err_rx.try_recv() {
            ipc_debug!("[IPC] io_loop[{gen}]: writer error: {msg}");
            if is_current_gen(gen) {
                if let Ok(mut guard) = LAST_ERROR.lock() {
                    *guard = Some(msg.clone());
                }
            }
            let _ = emit_if_current(&sink, gen, make_frame(TYPE_ERROR, msg.as_bytes()));
        }

        ipc_debug!("[IPC] io_loop[{gen}]: disconnected, sending TYPE_DISCONNECTED");
        if is_current_gen(gen) {
            CONNECTED.store(false, Ordering::SeqCst);
        }
        if !emit_if_current(&sink, gen, make_frame(TYPE_DISCONNECTED, &[])) {
            ipc_debug!("[IPC] io_loop[{gen}]: sink closed on TYPE_DISCONNECTED");
            break;
        }
    }

    ipc_debug!(
        "[IPC] io_loop[{gen}]: exiting (RUNNING={})",
        RUNNING.load(Ordering::SeqCst)
    );
    if is_current_gen(gen) {
        ipc_debug!("[IPC] io_loop[{gen}]: is current gen, cleaning up");
        RUNNING.store(false, Ordering::SeqCst);
        if let Ok(mut guard) = STATE.lock() {
            guard.tx = None;
            guard.handle = None;
        }
        cleanup_socket(&name);
    } else {
        ipc_debug!(
            "[IPC] io_loop[{gen}]: stale gen (current={}), skipping cleanup",
            GENERATION.load(Ordering::SeqCst)
        );
    }
}
