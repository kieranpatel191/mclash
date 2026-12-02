package main

import (
	"fmt"
	"os"
	"os/user"
	"path/filepath"
	"strconv"
)

const appSupportRelative = "Library/Application Support/com.follow.mclash"

func isPrivilegedProcess() bool {
	return os.Geteuid() == 0
}

func realUserHome() (string, error) {
	u, err := user.LookupId(strconv.Itoa(os.Getuid()))
	if err != nil {
		return "", err
	}
	return u.HomeDir, nil
}

func validateHomeDirectory(home string) error {
	if os.Geteuid() != 0 {
		return nil
	}
	userHome, err := realUserHome()
	if err != nil {
		return err
	}
	expected := filepath.Join(userHome, appSupportRelative)
	if filepath.Clean(home) != expected {
		return fmt.Errorf("privileged core requires the real user's Mclash data directory")
	}
	if info, lerr := os.Lstat(expected); lerr == nil {
		if !info.IsDir() || info.Mode()&os.ModeSymlink != 0 {
			return fmt.Errorf("privileged core data directory must not be a symlink")
		}
	}
	return nil
}

func openDataRoot(home string) (*os.Root, error) {
	if err := validateHomeDirectory(home); err != nil {
		return nil, err
	}
	if os.Geteuid() != 0 {
		return os.OpenRoot(home)
	}
	userHome, err := realUserHome()
	if err != nil {
		return nil, err
	}
	root, err := os.OpenRoot(userHome)
	if err != nil {
		return nil, err
	}
	defer root.Close()
	return root.OpenRoot(appSupportRelative)
}
