//go:build !cgo && !darwin && !windows && !linux

package main

import "io"

func authorizePeer(conn io.ReadWriteCloser) error { return nil }
