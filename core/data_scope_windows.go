//go:build windows

package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"

	"golang.org/x/sys/windows"
)

const windowsAppDataSuffix = `\appdata\roaming\com.follow\mclash`
const volumeNameDos = 0x0

var (
	authorizedPeerMu      sync.RWMutex
	authorizedPeerDataDir string
)

func setAuthorizedPeerDataDir(dir string) {
	authorizedPeerMu.Lock()
	authorizedPeerDataDir = filepath.Clean(dir)
	authorizedPeerMu.Unlock()
}

func getAuthorizedPeerDataDir() string {
	authorizedPeerMu.RLock()
	defer authorizedPeerMu.RUnlock()
	return authorizedPeerDataDir
}

func isPrivilegedProcess() bool {
	tok := windows.GetCurrentProcessToken()
	user, err := tok.GetTokenUser()
	if err != nil {
		return tok.IsElevated()
	}
	// MclashHelperService runs as LocalSystem (S-1-5-18), which is the cross-account
	// privilege boundary where an unprivileged desktop user connects over Named Pipe.
	// Interactive Administrator / EnableLUA=0 / CI sessions share the caller's own SID.
	return user.User.Sid.IsWellKnown(windows.WinLocalSystemSid) ||
		user.User.Sid.IsWellKnown(windows.WinLocalServiceSid) ||
		user.User.Sid.IsWellKnown(windows.WinNetworkServiceSid)
}

func canonicalWindowsPath(target string) (string, error) {
	ptr, err := windows.UTF16PtrFromString(target)
	if err != nil {
		return "", err
	}
	h, err := windows.CreateFile(
		ptr,
		0,
		windows.FILE_SHARE_READ|windows.FILE_SHARE_WRITE|windows.FILE_SHARE_DELETE,
		nil,
		windows.OPEN_EXISTING,
		windows.FILE_FLAG_BACKUP_SEMANTICS,
		0,
	)
	if err != nil {
		return "", err
	}
	defer windows.CloseHandle(h)

	buf := make([]uint16, 1024)
	n, err := windows.GetFinalPathNameByHandle(h, &buf[0], uint32(len(buf)), volumeNameDos)
	if err != nil {
		return "", err
	}
	if n >= uint32(len(buf)) {
		buf = make([]uint16, n+1)
		n, err = windows.GetFinalPathNameByHandle(h, &buf[0], uint32(len(buf)), volumeNameDos)
		if err != nil {
			return "", err
		}
	}
	resolved := windows.UTF16ToString(buf[:n])
	resolved = strings.TrimPrefix(resolved, `\\?\`)
	return filepath.Clean(resolved), nil
}

func rejectReparseAncestors(cleaned string) error {
	vol := filepath.VolumeName(cleaned)
	if vol == "" {
		return fmt.Errorf("missing drive volume in %q", cleaned)
	}
	rest := strings.TrimPrefix(cleaned[len(vol):], `\`)
	current := vol + `\`
	for _, part := range strings.Split(rest, `\`) {
		if part == "" || part == "." {
			continue
		}
		current = filepath.Join(current, part)
		ptr, err := windows.UTF16PtrFromString(current)
		if err != nil {
			return err
		}
		attrs, err := windows.GetFileAttributes(ptr)
		if err != nil {
			if err == windows.ERROR_FILE_NOT_FOUND || err == windows.ERROR_PATH_NOT_FOUND {
				break
			}
			return fmt.Errorf("GetFileAttributes(%q): %w", current, err)
		}
		if attrs&windows.FILE_ATTRIBUTE_REPARSE_POINT != 0 {
			return fmt.Errorf("privileged core data path %q traverses reparse point or junction %q", cleaned, current)
		}
	}
	return nil
}

func validateHomeDirectory(home string) error {
	if !isPrivilegedProcess() {
		return nil
	}
	cleaned := filepath.Clean(home)
	if !filepath.IsAbs(cleaned) || strings.HasPrefix(cleaned, `\\`) {
		return fmt.Errorf("privileged core requires a local absolute Mclash data directory, got %q", home)
	}
	expectedPeerDir := getAuthorizedPeerDataDir()
	if expectedPeerDir == "" {
		if !strings.HasSuffix(strings.ToLower(cleaned), windowsAppDataSuffix) {
			return fmt.Errorf("privileged core requires Mclash AppData directory (*%s), got %q", windowsAppDataSuffix, cleaned)
		}
	} else if !strings.HasSuffix(strings.ToLower(cleaned), `\com.follow\mclash`) {
		return fmt.Errorf("privileged core requires Mclash data directory (*\\com.follow\\mclash), got %q", cleaned)
	}
	if err := rejectReparseAncestors(cleaned); err != nil {
		return err
	}
	if info, err := os.Lstat(cleaned); err == nil {
		if !info.IsDir() || info.Mode()&os.ModeSymlink != 0 {
			return fmt.Errorf("privileged core data directory must be a real directory: %q", cleaned)
		}
	}
	if expected := getAuthorizedPeerDataDir(); expected != "" {
		canonExpected := expected
		if resolved, err := canonicalWindowsPath(expected); err == nil {
			canonExpected = resolved
		}
		canonActual := cleaned
		if resolved, err := canonicalWindowsPath(cleaned); err == nil {
			canonActual = resolved
		}
		if !strings.EqualFold(canonActual, canonExpected) {
			return fmt.Errorf("privileged core data directory %q does not match authorized client user AppData %q", canonActual, canonExpected)
		}
	}
	return nil
}

func openDataRoot(home string) (*os.Root, error) {
	if err := validateHomeDirectory(home); err != nil {
		return nil, err
	}
	return os.OpenRoot(home)
}
