//go:build !cgo && !darwin && !windows

package main

import "io"

func authorizePeer(conn io.ReadWriteCloser) error { return nil }
