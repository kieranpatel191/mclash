//go:build !cgo && linux

package main

import (
	"fmt"
	"io"
	"net"
	"os"
	"path/filepath"
	"strings"
	"syscall"
)

func authorizePeer(conn io.ReadWriteCloser) error {
	if !isPrivilegedProcess() {
		return nil
	}
	unixConn, ok := conn.(*net.UnixConn)
	if !ok {
		return fmt.Errorf("privileged Linux core requires Unix domain socket transport")
	}
	rawConn, err := unixConn.SyscallConn()
	if err != nil {
		return fmt.Errorf("failed to inspect Unix socket syscall conn: %w", err)
	}
	var cred *syscall.Ucred
	var credErr error
	if err := rawConn.Control(func(fd uintptr) {
		cred, credErr = syscall.GetsockoptUcred(int(fd), syscall.SOL_SOCKET, syscall.SO_PEERCRED)
	}); err != nil {
		return fmt.Errorf("failed to read SO_PEERCRED: %w", err)
	}
	if credErr != nil {
		return fmt.Errorf("SO_PEERCRED failed: %w", credErr)
	}
	realUid := uint32(os.Getuid())
	parentPid := int32(os.Getppid())
	if cred.Uid != realUid {
		return fmt.Errorf("peer uid=%d does not match real invoking uid=%d", cred.Uid, realUid)
	}
	if parentPid <= 1 || cred.Pid != parentPid {
		return fmt.Errorf("peer pid=%d does not match parent pid=%d", cred.Pid, parentPid)
	}
	if selfExe, err := os.Executable(); err == nil {
		if selfResolved, err := filepath.EvalSymlinks(selfExe); err == nil {
			peerExe, perr := os.Readlink(fmt.Sprintf("/proc/%d/exe", cred.Pid))
			if perr != nil {
				return fmt.Errorf("failed to inspect peer executable for pid=%d: %w", cred.Pid, perr)
			}
			peerExe = strings.TrimSuffix(peerExe, " (deleted)")
			if filepath.Dir(peerExe) != filepath.Dir(selfResolved) {
				return fmt.Errorf("peer executable %q is not co-installed with %q", peerExe, selfResolved)
			}
		}
	}
	return nil
}
