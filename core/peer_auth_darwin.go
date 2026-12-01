//go:build !cgo && darwin

package main

import (
	"bytes"
	"context"
	"encoding/binary"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"
	"unsafe"

	"github.com/metacubex/mihomo/log"
	"golang.org/x/sys/unix"
)

const (
	trustedTeam              = "42M7GZT4B7"
	trustedApp               = "com.follow.mclash"
	trustedAppRequirement    = `=anchor apple generic and identifier "com.follow.mclash" and certificate leaf[subject.OU] = "42M7GZT4B7" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists`
	csValid                  = 0x00000001
	csAdhoc                  = 0x00000002
	csGetTaskAllow           = 0x00000004
	csForcedLV               = 0x00000010
	csRequireLV              = 0x00002000
	csRuntime                = 0x00010000
	csDebugged               = 0x10000000
	procInfoCallPidInfo      = 2
	procPidPathInfo          = 0xb
	procPidPathInfoMaxLength = 1024
)

func csops(pid, operation int, buffer []byte) error {
	_, _, errno := syscall.Syscall6(unix.SYS_CSOPS, uintptr(pid), uintptr(operation),
		uintptr(unsafe.Pointer(&buffer[0])), uintptr(len(buffer)), 0, 0)
	if errno != 0 {
		return errno
	}
	return nil
}

func procPidPath(pid int) (string, error) {
	if pid <= 0 {
		return "", fmt.Errorf("invalid pid %d", pid)
	}
	buf := make([]byte, procPidPathInfoMaxLength)
	_, _, errno := syscall.Syscall6(
		unix.SYS_PROC_INFO,
		procInfoCallPidInfo,
		uintptr(pid),
		procPidPathInfo,
		0,
		uintptr(unsafe.Pointer(&buf[0])),
		uintptr(len(buf)),
	)
	if errno != 0 {
		return "", fmt.Errorf("proc_pidpath(%d) failed: %w", pid, errno)
	}
	path := unix.ByteSliceToString(buf)
	if path == "" {
		return "", fmt.Errorf("proc_pidpath(%d) returned empty path", pid)
	}
	return path, nil
}

func codeIdentity(pid, operation int) (string, error) {
	buffer := make([]byte, 1024)
	if err := csops(pid, operation, buffer); err != nil {
		return "", err
	}
	size := int(binary.BigEndian.Uint32(buffer[4:8]))
	if size <= 8 || size > len(buffer) || buffer[size-1] != 0 {
		return "", fmt.Errorf("invalid code identity blob")
	}
	return string(buffer[8 : size-1]), nil
}

// isHostAmfiRelaxed reports whether the macOS kernel itself booted with
// relaxed AMFI / SIP enforcement (e.g. OpenCore Hackintosh with
// amfi_get_out_of_my_way=1 or custom csr-active-config) by inspecting XNU's
// own code-signing status flags on this running helper binary.
// On stock macOS (SIP + AMFI active), our Developer-ID-signed helper always
// carries CS_VALID|CS_RUNTIME and CS_FORCED_LV|CS_REQUIRE_LV without CS_DEBUGGED,
// so isHostAmfiRelaxed() returns false and the disk-based fallback stays locked shut.
func isHostAmfiRelaxed() bool {
	selfStatus := make([]byte, 4)
	if err := csops(os.Getpid(), 0, selfStatus); err != nil {
		return true
	}
	selfFlags := binary.LittleEndian.Uint32(selfStatus)
	if selfFlags&(csValid|csRuntime) != csValid|csRuntime {
		return true
	}
	if selfFlags&(csForcedLV|csRequireLV) == 0 {
		return true
	}
	if selfFlags&csDebugged != 0 {
		return true
	}
	return false
}

// evaluateCsopsFlags classifies XNU code-signing status flags:
// - Ad-hoc or get-task-allow development binaries are always rejected immediately.
// - Any process with CS_VALID|CS_RUNTIME and no CS_DEBUGGED uses the sub-ms
//   in-kernel XNU csops fast path (covering both stock macOS 0x22011311 and
//   custom-AMFI Intel Macs without CS_FORCED_LV 0x22011301, with zero disk I/O).
// - On stock macOS (!hostAmfiRelaxed), any process lacking CS_VALID|CS_RUNTIME
//   or carrying CS_DEBUGGED is hard-rejected immediately in kernel memory.
// - Only when the host kernel itself runs with relaxed AMFI (hostAmfiRelaxed),
//   bundle signature verification with inode pinning is permitted as fallback.
func evaluateCsopsFlags(flags uint32, hostAmfiRelaxed bool) (hardReject bool, fastPathReady bool, reason string) {
	if flags&(csAdhoc|csGetTaskAllow) != 0 {
		return true, false, fmt.Sprintf("untrusted ad-hoc or debuggable process flags=0x%x", flags)
	}
	if flags&(csValid|csRuntime) == csValid|csRuntime && flags&csDebugged == 0 {
		return false, true, ""
	}
	if !hostAmfiRelaxed {
		return true, false, fmt.Sprintf("client is not a protected release process on stock AMFI host (flags=0x%x)", flags)
	}
	return false, false, fmt.Sprintf("relaxed host AMFI runtime flags=0x%x", flags)
}

func verifySystemParentDir(dir string) error {
	var st unix.Stat_t
	if err := unix.Lstat(dir, &st); err != nil {
		return fmt.Errorf("lstat %s: %w", dir, err)
	}
	if st.Mode&unix.S_IFMT == unix.S_IFLNK {
		return fmt.Errorf("refusing symlinked system directory %s", dir)
	}
	if st.Uid != 0 {
		return fmt.Errorf("refusing non-root parent directory %s (uid=%d)", dir, st.Uid)
	}
	if st.Mode&0o002 != 0 {
		return fmt.Errorf("refusing world-writable directory %s (mode=%04o)", dir, st.Mode&0o777)
	}
	return nil
}

func verifyBundleComponent(target string, callerUid uint32) error {
	var st unix.Stat_t
	if err := unix.Lstat(target, &st); err != nil {
		return fmt.Errorf("lstat %s: %w", target, err)
	}
	if st.Mode&unix.S_IFMT == unix.S_IFLNK {
		return fmt.Errorf("refusing symlinked bundle component %s", target)
	}
	if st.Uid != 0 && st.Uid != callerUid {
		return fmt.Errorf("refusing bundle component %s owned by uid=%d", target, st.Uid)
	}
	if st.Mode&0o022 != 0 {
		return fmt.Errorf("refusing group/world-writable component %s (mode=%04o)", target, st.Mode&0o777)
	}
	return nil
}

func verifyBundleExecutableSignature(execPath string) error {
	cleaned := filepath.Clean(execPath)
	if !strings.HasPrefix(cleaned, "/Applications/") {
		return fmt.Errorf("fallback verification requires /Applications install path: %s", cleaned)
	}
	macosDir := filepath.Dir(cleaned)
	contentsDir := filepath.Dir(macosDir)
	bundleDir := filepath.Dir(contentsDir)
	appsDir := filepath.Dir(bundleDir)
	if appsDir != "/Applications" ||
		filepath.Base(macosDir) != "MacOS" ||
		filepath.Base(contentsDir) != "Contents" ||
		!strings.HasSuffix(strings.ToLower(filepath.Base(bundleDir)), ".app") {
		return fmt.Errorf("executable is not a top-level /Applications/*.app binary: %s", cleaned)
	}
	for _, sysDir := range []string{"/", "/Applications"} {
		if err := verifySystemParentDir(sysDir); err != nil {
			return err
		}
	}
	callerUid := uint32(os.Getuid())
	for _, component := range []string{bundleDir, contentsDir, macosDir, cleaned} {
		if err := verifyBundleComponent(component, callerUid); err != nil {
			return err
		}
	}

	// Pin the target file's (st_dev, st_ino) via O_NOFOLLOW before running codesign
	// to defeat RENAME_SWAP / TOCTOU races across verification.
	pinnedFd, err := unix.Open(cleaned, unix.O_RDONLY|unix.O_NOFOLLOW|unix.O_CLOEXEC, 0)
	if err != nil {
		return fmt.Errorf("open O_NOFOLLOW %s: %w", cleaned, err)
	}
	defer unix.Close(pinnedFd)
	var beforeStat unix.Stat_t
	if err := unix.Fstat(pinnedFd, &beforeStat); err != nil {
		return fmt.Errorf("fstat %s: %w", cleaned, err)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	cmd := exec.CommandContext(
		ctx,
		"/usr/bin/codesign",
		"--verify",
		"--strict",
		"-R",
		trustedAppRequirement,
		cleaned,
	)
	cmd.Env = []string{"PATH=/usr/bin:/bin"}
	output, err := cmd.CombinedOutput()
	if err != nil {
		return fmt.Errorf("codesign verification failed for %s: %v (%s)", cleaned, err, strings.TrimSpace(string(output)))
	}

	var afterStat unix.Stat_t
	if err := unix.Lstat(cleaned, &afterStat); err != nil {
		return fmt.Errorf("post-verify lstat %s: %w", cleaned, err)
	}
	if beforeStat.Dev != afterStat.Dev || beforeStat.Ino != afterStat.Ino {
		return fmt.Errorf("executable inode changed during verification (%s)", cleaned)
	}
	return nil
}

func verifySignedProcess(pid int) error {
	status := make([]byte, 4)
	csopsErr := csops(pid, 0, status)
	hostRelaxed := isHostAmfiRelaxed()
	var flags uint32
	var tier1Reason string

	if csopsErr == nil {
		flags = binary.LittleEndian.Uint32(status)
		hardReject, fastPathReady, reason := evaluateCsopsFlags(flags, hostRelaxed)
		if hardReject {
			return fmt.Errorf("client rejected by XNU signing policy (%s)", reason)
		}
		if fastPathReady {
			team, teamErr := codeIdentity(pid, 14)
			identity, idErr := codeIdentity(pid, 11)
			again := make([]byte, 4)
			againErr := csops(pid, 0, again)
			if teamErr == nil && team == trustedTeam &&
				idErr == nil && identity == trustedApp &&
				againErr == nil && bytes.Equal(status, again) {
				return nil
			}
			if !hostRelaxed {
				return fmt.Errorf(
					"client identity rejected on stock AMFI host (flags=0x%x team=%q/%v id=%q/%v recheck=%v)",
					flags, team, teamErr, identity, idErr, againErr,
				)
			}
			tier1Reason = fmt.Sprintf(
				"fast-path identity mismatch (flags=0x%x team=%q/%v id=%q/%v recheck=%v)",
				flags, team, teamErr, identity, idErr, againErr,
			)
		} else {
			tier1Reason = reason
		}
	} else {
		if !hostRelaxed {
			return fmt.Errorf("csops status query failed on stock AMFI host: %w", csopsErr)
		}
		tier1Reason = fmt.Sprintf("csops status query failed: %v", csopsErr)
	}

	execPath, pathErr := procPidPath(pid)
	if pathErr != nil {
		return fmt.Errorf("peer pid=%d failed XNU check (%s) and proc_pidpath: %w", pid, tier1Reason, pathErr)
	}
	if err := verifyBundleExecutableSignature(execPath); err != nil {
		return fmt.Errorf("peer pid=%d (%s) failed authorization [%s]: %w", pid, execPath, tier1Reason, err)
	}
	afterPath, afterErr := procPidPath(pid)
	if afterErr != nil || afterPath != execPath {
		return fmt.Errorf("peer pid=%d executable changed during verification (%q -> %q, err=%v)", pid, execPath, afterPath, afterErr)
	}
	log.Infoln("[PRIV-AUTH] Verified Mclash parent pid=%d via /Applications inode-pinned signature (%s, path=%s)", pid, tier1Reason, execPath)
	return nil
}

func authorizePeer(conn io.ReadWriteCloser) error {
	if os.Geteuid() != 0 {
		return nil
	}
	unixConn, ok := conn.(*net.UnixConn)
	if !ok {
		return fmt.Errorf("privileged core requires a Unix socket")
	}
	raw, err := unixConn.SyscallConn()
	if err != nil {
		return err
	}
	var peerErr error
	pid := 0
	for attempt := 0; attempt < 20; attempt++ {
		if err := raw.Control(func(fd uintptr) {
			pid, peerErr = unix.GetsockoptInt(int(fd), 0, unix.LOCAL_PEERPID)
		}); err != nil {
			return err
		}
		if peerErr == nil && pid > 0 {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	ppid := os.Getppid()
	if peerErr != nil || pid <= 1 || pid != ppid {
		return fmt.Errorf("socket peer is not the launching application (peerPid=%d ppid=%d err=%v)", pid, ppid, peerErr)
	}
	return verifySignedProcess(pid)
}
