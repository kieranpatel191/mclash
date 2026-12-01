//go:build windows

package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"golang.org/x/sys/windows"
)

const windowsAppDataSuffix = `\appdata\roaming\com.follow\mclash`

func isPrivilegedProcess() bool {
	return windows.GetCurrentProcessToken().IsElevated()
}

func validateHomeDirectory(home string) error {
	if !isPrivilegedProcess() {
		return nil
	}
	cleaned := filepath.Clean(home)
	if !filepath.IsAbs(cleaned) || strings.HasPrefix(cleaned, `\\`) {
		return fmt.Errorf("privileged core requires a local absolute Mclash data directory, got %q", home)
	}
	if !strings.HasSuffix(strings.ToLower(cleaned), windowsAppDataSuffix) {
		return fmt.Errorf("privileged core requires Mclash AppData directory (*%s), got %q", windowsAppDataSuffix, cleaned)
	}
	if info, err := os.Lstat(cleaned); err == nil {
		if !info.IsDir() || info.Mode()&os.ModeSymlink != 0 {
			return fmt.Errorf("privileged core data directory must be a real directory: %q", cleaned)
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
