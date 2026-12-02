//go:build windows && !cgo

package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"unsafe"

	"golang.org/x/sys/windows"
)

func TestRejectReparseAncestorsBlocksNtfsJunction(t *testing.T) {
	base := t.TempDir()
	realDir := filepath.Join(base, "real_data")
	outsideDir := filepath.Join(base, "outside_secret")
	if err := os.MkdirAll(realDir, 0o700); err != nil {
		t.Fatalf("mkdir realDir: %v", err)
	}
	if err := os.MkdirAll(outsideDir, 0o700); err != nil {
		t.Fatalf("mkdir outsideDir: %v", err)
	}
	junctionDir := filepath.Join(realDir, "profiles")
	out, err := exec.Command("cmd.exe", "/c", "mklink", "/J", junctionDir, outsideDir).CombinedOutput()
	if err != nil {
		t.Fatalf("mklink /J failed: %v (%s)", err, string(out))
	}

	if err := rejectReparseAncestors(filepath.Join(realDir, "config.yaml")); err != nil {
		t.Fatalf("expected clean directory to pass rejectReparseAncestors, got: %v", err)
	}
	escapedFile := filepath.Join(junctionDir, "escaped.yaml")
	if err := rejectReparseAncestors(escapedFile); err == nil {
		t.Fatalf("expected NTFS junction traversal %q to be rejected, got nil", escapedFile)
	}
	if isPrivilegedProcess() {
		if err := validateHomeDirectory(base); err == nil {
			t.Fatalf("expected elevated Windows process to reject arbitrary Temp home %q", base)
		}
	}
}

func TestDialWindowsPipeAnonymousSqosAndServerPid(t *testing.T) {
	pipeName := fmt.Sprintf(`\\.\pipe\MclashCore_Win11Test_%d`, os.Getpid())
	pipePtr, err := windows.UTF16PtrFromString(pipeName)
	if err != nil {
		t.Fatalf("UTF16PtrFromString: %v", err)
	}
	srvHandle, err := windows.CreateNamedPipe(
		pipePtr,
		windows.PIPE_ACCESS_DUPLEX,
		windows.PIPE_TYPE_BYTE|windows.PIPE_READMODE_BYTE|windows.PIPE_WAIT,
		2,
		65536,
		65536,
		0,
		nil,
	)
	if err != nil {
		t.Fatalf("CreateNamedPipe: %v", err)
	}
	defer windows.CloseHandle(srvHandle)

	acceptErrCh := make(chan error, 1)
	go func() {
		err := windows.ConnectNamedPipe(srvHandle, nil)
		if err != nil && err != windows.ERROR_PIPE_CONNECTED {
			acceptErrCh <- err
			return
		}
		acceptErrCh <- nil
	}()

	conn, err := dial(pipeName)
	if err != nil {
		t.Fatalf("dial failed: %v", err)
	}
	defer conn.Close()

	if err := <-acceptErrCh; err != nil {
		t.Fatalf("ConnectNamedPipe failed: %v", err)
	}

	pc, ok := conn.(*windowsPipeConn)
	if !ok || pc.handle == 0 {
		t.Fatalf("expected *windowsPipeConn with valid handle")
	}

	var serverPid uint32
	r1, _, callErr := procGetNamedPipeServerProcessId.Call(
		uintptr(pc.handle),
		uintptr(unsafe.Pointer(&serverPid)),
	)
	if r1 == 0 {
		t.Fatalf("GetNamedPipeServerProcessId failed: %v", callErr)
	}
	if int(serverPid) != os.Getpid() {
		t.Fatalf("serverPid mismatch: got %d, want %d", serverPid, os.Getpid())
	}

	proc, err := windows.OpenProcess(windows.PROCESS_QUERY_LIMITED_INFORMATION, false, serverPid)
	if err != nil {
		t.Fatalf("OpenProcess: %v", err)
	}
	defer windows.CloseHandle(proc)

	var tok windows.Token
	if err := windows.OpenProcessToken(proc, windows.TOKEN_QUERY, &tok); err != nil {
		t.Fatalf("OpenProcessToken: %v", err)
	}
	defer tok.Close()

	roamingDir, err := tok.KnownFolderPath(windows.FOLDERID_RoamingAppData, windows.KF_FLAG_DEFAULT)
	if err != nil || !strings.Contains(strings.ToLower(roamingDir), "appdata") {
		t.Fatalf("KnownFolderPath(RoamingAppData) unexpected: dir=%q err=%v", roamingDir, err)
	}
}
