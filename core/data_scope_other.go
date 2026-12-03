//go:build !darwin && !windows && !linux

package main

import "os"

func isPrivilegedProcess() bool { return os.Geteuid() == 0 }

func validateHomeDirectory(home string) error { return nil }

func openDataRoot(home string) (*os.Root, error) { return os.OpenRoot(home) }
