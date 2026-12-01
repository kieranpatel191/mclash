//go:build !cgo && !darwin

package main

import "io"

func authorizePeer(conn io.ReadWriteCloser) error { return nil }
