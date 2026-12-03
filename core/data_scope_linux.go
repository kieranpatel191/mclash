//go:build linux

package main

import (
	"fmt"
	"os"
	"os/user"
	"path/filepath"
	"strconv"
	"strings"
)

func isPrivilegedProcess() bool {
	return os.Geteuid() == 0 && os.Getuid() != 0
}

func validateHomeDirectory(home string) error {
	if !isPrivilegedProcess() {
		return nil
	}
	trimmed := strings.TrimSpace(home)
	if trimmed == "" || !filepath.IsAbs(trimmed) {
		return fmt.Errorf("privileged home-dir must be an absolute path: %q", home)
	}
	acct, err := user.LookupId(strconv.Itoa(os.Getuid()))
	if err != nil || acct == nil || strings.TrimSpace(acct.HomeDir) == "" {
		return fmt.Errorf("unable to resolve real user account for uid=%d: %v", os.Getuid(), err)
	}
	realUserHome, err := filepath.EvalSymlinks(acct.HomeDir)
	if err != nil {
		realUserHome = filepath.Clean(acct.HomeDir)
	}
	cleanTarget := filepath.Clean(trimmed)
	if resolved, err := filepath.EvalSymlinks(cleanTarget); err == nil {
		cleanTarget = resolved
	}
	rel, err := filepath.Rel(realUserHome, cleanTarget)
	if err != nil || !filepath.IsLocal(rel) {
		return fmt.Errorf("privileged home-dir %q must reside under real user home %q", cleanTarget, realUserHome)
	}
	return nil
}

func openDataRoot(home string) (*os.Root, error) {
	return os.OpenRoot(home)
}
