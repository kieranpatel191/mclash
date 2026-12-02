//go:build windows && !cgo

package main

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"unsafe"

	"github.com/metacubex/mihomo/log"
	"golang.org/x/sys/windows"
)

var (
	modKernel32                     = windows.NewLazySystemDLL("kernel32.dll")
	procGetNamedPipeServerProcessId = modKernel32.NewProc("GetNamedPipeServerProcessId")
)

func queryProcessImagePath(proc windows.Handle) (string, error) {
	size := uint32(1024)
	buf := make([]uint16, size)
	if err := windows.QueryFullProcessImageName(proc, 0, &buf[0], &size); err != nil {
		return "", err
	}
	return windows.UTF16ToString(buf[:size]), nil
}

func authorizePeer(conn io.ReadWriteCloser) error {
	if !isPrivilegedProcess() {
		return nil
	}
	pipeConn, ok := conn.(*windowsPipeConn)
	if !ok || pipeConn.handle == 0 {
		return fmt.Errorf("privileged Windows core requires an authenticated named pipe handle")
	}

	var serverPid uint32
	r1, _, callErr := procGetNamedPipeServerProcessId.Call(
		uintptr(pipeConn.handle),
		uintptr(unsafe.Pointer(&serverPid)),
	)
	if r1 == 0 || serverPid <= 4 {
		return fmt.Errorf("GetNamedPipeServerProcessId failed (pid=%d): %v", serverPid, callErr)
	}

	proc, err := windows.OpenProcess(windows.PROCESS_QUERY_LIMITED_INFORMATION, false, serverPid)
	if err != nil {
		return fmt.Errorf("OpenProcess(serverPid=%d) failed: %w", serverPid, err)
	}
	defer windows.CloseHandle(proc)

	peerImage, err := queryProcessImagePath(proc)
	if err != nil {
		return fmt.Errorf("QueryFullProcessImageName(serverPid=%d) failed: %w", serverPid, err)
	}
	selfImage, err := os.Executable()
	if err != nil {
		return fmt.Errorf("os.Executable() failed: %w", err)
	}

	canonPeer, err := canonicalWindowsPath(peerImage)
	if err != nil {
		return fmt.Errorf("canonicalize peer image %q failed: %w", peerImage, err)
	}
	canonSelf, err := canonicalWindowsPath(selfImage)
	if err != nil {
		return fmt.Errorf("canonicalize self image %q failed: %w", selfImage, err)
	}

	if !strings.EqualFold(filepath.Base(canonPeer), "Mclash.exe") {
		return fmt.Errorf("untrusted pipe server executable %q (expected Mclash.exe)", canonPeer)
	}
	if !strings.EqualFold(filepath.Dir(canonPeer), filepath.Dir(canonSelf)) {
		return fmt.Errorf("pipe server %q is outside core directory %q", canonPeer, filepath.Dir(canonSelf))
	}

	var tok windows.Token
	if err := windows.OpenProcessToken(proc, windows.TOKEN_QUERY, &tok); err != nil {
		return fmt.Errorf("OpenProcessToken(serverPid=%d) failed: %w", serverPid, err)
	}
	defer tok.Close()

	roamingDir, err := tok.KnownFolderPath(windows.FOLDERID_RoamingAppData, windows.KF_FLAG_DEFAULT)
	if err != nil || strings.TrimSpace(roamingDir) == "" {
		return fmt.Errorf("KnownFolderPath(RoamingAppData) for serverPid=%d failed: %w", serverPid, err)
	}
	expectedDataDir := filepath.Join(roamingDir, "com.follow", "mclash")
	setAuthorizedPeerDataDir(expectedDataDir)
	log.Infoln("[PRIV-AUTH] Verified Windows Mclash pipe server pid=%d (%s, dataDir=%s)", serverPid, canonPeer, expectedDataDir)
	return nil
}
