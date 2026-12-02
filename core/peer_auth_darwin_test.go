//go:build !cgo && darwin

package main

import (
	"net"
	"os"
	"path/filepath"
	"strconv"
	"testing"
)

func TestUnsignedProcessCannotAuthorize(t *testing.T) {
	if err := csops(os.Getpid(), 0, make([]byte, 4)); err != nil {
		t.Fatalf("cannot query XNU code signing status: %v", err)
	}
	if err := verifySignedProcess(os.Getpid()); err == nil {
		t.Fatal("unsigned test process was accepted as Mclash")
	}
}

func TestEvaluateCsopsFlagsCompatibility(t *testing.T) {
	// 1. Stock Apple Silicon / Intel Mac with --options runtime (CS_REQUIRE_LV=0, CS_FORCED_LV=0x10)
	hardReject, fastReady, _ := evaluateCsopsFlags(0x22011311, false)
	if hardReject || !fastReady {
		t.Fatalf("expected stock runtime flags 0x22011311 to use fast path: reject=%v fast=%v", hardReject, fastReady)
	}

	// 2. Intel / custom AMFI Mac where CS_FORCED_LV (0x10) is NOT injected (0x22011301):
	// Still passes in-kernel csops fast path with zero disk TOCTOU!
	hardReject, fastReady, _ = evaluateCsopsFlags(0x22011301, false)
	if hardReject || !fastReady {
		t.Fatalf("expected non-forced-LV runtime flags 0x22011301 to use fast path: reject=%v fast=%v", hardReject, fastReady)
	}

	// 3. On a stock AMFI host (hostAmfiRelaxed=false), cleared CS_VALID or set CS_DEBUGGED MUST be hard-rejected!
	for _, compromised := range []uint32{0x32011311, 0x20010000, 0x00000001, 0x00000000} {
		hardReject, _, _ = evaluateCsopsFlags(compromised, false)
		if !hardReject {
			t.Fatalf("expected compromised flags 0x%x on stock AMFI host to be hard-rejected", compromised)
		}
	}

	// 4. On an OpenCore Hackintosh (hostAmfiRelaxed=true, e.g. i7-12700KF with amfi_get_out_of_my_way=1),
	// relaxed flags delegate cleanly to /Applications inode-pinned signature verification.
	for _, hackFlags := range []uint32{0x32011301, 0x20010000, 0x00000000} {
		hardReject, fastReady, _ = evaluateCsopsFlags(hackFlags, true)
		if hardReject || fastReady {
			t.Fatalf("expected relaxed AMFI flags 0x%x on Hackintosh host to delegate to fallback: reject=%v fast=%v", hackFlags, hardReject, fastReady)
		}
	}

	// 5. Ad-hoc or get-task-allow binaries MUST always be hard-rejected even on Hackintosh hosts.
	for _, badFlags := range []uint32{csValid | csRuntime | csAdhoc, csValid | csRuntime | csGetTaskAllow, csAdhoc} {
		for _, relaxed := range []bool{false, true} {
			hardReject, _, _ = evaluateCsopsFlags(badFlags, relaxed)
			if !hardReject {
				t.Fatalf("expected untrusted flags 0x%x (relaxed=%v) to be hard-rejected", badFlags, relaxed)
			}
		}
	}
}

func TestProcPidPathReturnsSelfExecutable(t *testing.T) {
	got, err := procPidPath(os.Getpid())
	if err != nil {
		t.Fatalf("procPidPath(self) failed: %v", err)
	}
	if !filepath.IsAbs(got) {
		t.Fatalf("expected absolute executable path, got %q", got)
	}
}

func TestVerifyBundleExecutableSignatureEnforcesApplicationsRootAndAcceptsInstalledMclash(t *testing.T) {
	if err := verifyBundleExecutableSignature("/bin/ls"); err == nil {
		t.Fatal("expected /bin/ls outside /Applications to be rejected")
	}
	if err := verifyBundleExecutableSignature("/tmp/Fake.app/Contents/MacOS/mclash"); err == nil {
		t.Fatal("expected /tmp bundle to be rejected")
	}
	// Reject user-owned staging directories outside /Applications (defeats RENAME_SWAP TOCTOU!)
	if stageAbs, err := filepath.Abs("../dist/macos-release/stage-x64/Mclash.app/Contents/MacOS/mclash"); err == nil {
		if err := verifyBundleExecutableSignature(stageAbs); err == nil {
			t.Fatalf("expected user-writable parent directory %s outside /Applications to be rejected", stageAbs)
		}
	}

	const installedExec = "/Applications/Mclash.app/Contents/MacOS/mclash"
	if _, statErr := os.Stat(installedExec); statErr == nil {
		if err := verifyBundleExecutableSignature(installedExec); err != nil {
			t.Fatalf("expected /Applications/Mclash.app executable to pass inode-pinned signature check: %v", err)
		}
	}
}
func TestRealUserHomeUsesAccountDatabase(t *testing.T) {
	want, err := realUserHome()
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv("HOME", "/tmp/not-the-user-home")
	got, err := realUserHome()
	if err != nil || got != want {
		t.Fatalf("home follows untrusted environment: %q %v", got, err)
	}
}

func TestSignedMclashProcess(t *testing.T) {
	value := os.Getenv("MCLASH_SIGNED_CLIENT_PID")
	if value == "" {
		t.Skip("set MCLASH_SIGNED_CLIENT_PID for a running signed app")
	}
	pid, err := strconv.Atoi(value)
	if err != nil {
		t.Fatal(err)
	}
	if err := verifySignedProcess(pid); err != nil {
		t.Fatal(err)
	}
}

func TestLocalPeerTokenAndPidVersionMatchLiveSocket(t *testing.T) {
	dir := "/tmp"
	sockPath := filepath.Join(dir, "mclash_peertok_"+strconv.Itoa(os.Getpid())+".sock")
	_ = os.Remove(sockPath)
	defer os.Remove(sockPath)

	ln, err := net.ListenUnix("unix", &net.UnixAddr{Name: sockPath, Net: "unix"})
	if err != nil {
		t.Fatalf("ListenUnix failed: %v", err)
	}
	defer ln.Close()

	accepted := make(chan *net.UnixConn, 1)
	go func() {
		c, err := ln.AcceptUnix()
		if err == nil {
			accepted <- c
		}
	}()

	client, err := net.DialUnix("unix", nil, &net.UnixAddr{Name: sockPath, Net: "unix"})
	if err != nil {
		t.Fatalf("DialUnix failed: %v", err)
	}
	defer client.Close()

	serverSide := <-accepted
	defer serverSide.Close()

	raw, err := client.SyscallConn()
	if err != nil {
		t.Fatal(err)
	}
	var tok peerAuditIdentity
	var tokErr error
	if err := raw.Control(func(fd uintptr) {
		tok, tokErr = getsockoptPeerAuditToken(int(fd))
	}); err != nil {
		t.Fatal(err)
	}
	if tokErr != nil {
		t.Fatalf("getsockoptPeerAuditToken failed: %v", tokErr)
	}
	if tok.pid != os.Getpid() {
		t.Fatalf("expected peer pid %d, got %d", os.Getpid(), tok.pid)
	}
	if tok.ruid != uint32(os.Getuid()) || tok.euid != uint32(os.Geteuid()) {
		t.Fatalf("unexpected peer uids: %+v", tok)
	}
	if liveVer, ok := procPidVersion(os.Getpid()); !ok || liveVer != tok.pidVersion {
		t.Fatalf("expected live pidversion (%d, ok=%v) to match socket audit token (%d)", liveVer, ok, tok.pidVersion)
	}
	if flags, sec, _, bsdErr := procBsdStartAndFlags(os.Getpid()); bsdErr != nil || sec == 0 || flags&procFlagTraced != 0 {
		t.Fatalf("unexpected procBsdStartAndFlags: flags=0x%x sec=%d err=%v", flags, sec, bsdErr)
	}
}

