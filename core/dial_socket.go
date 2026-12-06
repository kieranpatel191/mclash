//go:build !cgo && !windows

package main

import (
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"strconv"
	"syscall"
	"time"
)

func tuneUnixConnBuffers(conn net.Conn) {
	uc, ok := conn.(*net.UnixConn)
	if !ok {
		return
	}
	for _, sz := range []int{512 * 1024, 256 * 1024, 128 * 1024} {
		if err := uc.SetWriteBuffer(sz); err == nil {
			break
		}
	}
	for _, sz := range []int{512 * 1024, 256 * 1024, 128 * 1024} {
		if err := uc.SetReadBuffer(sz); err == nil {
			break
		}
	}
}

func dial(arg string) (io.ReadWriteCloser, error) {
	_, err := strconv.Atoi(arg)
	if err != nil {
		deadline := time.Now().Add(800 * time.Millisecond)
		for {
			c, dialErr := net.Dial("unix", arg)
			if dialErr == nil {
				tuneUnixConnBuffers(c)
				return c, nil
			}
			retryable := errors.Is(dialErr, os.ErrNotExist) ||
				errors.Is(dialErr, syscall.ENOENT) ||
				errors.Is(dialErr, syscall.ECONNREFUSED) ||
				errors.Is(dialErr, syscall.EAGAIN)
			if !retryable || time.Now().After(deadline) {
				return nil, dialErr
			}
			time.Sleep(25 * time.Millisecond)
		}
	}
	return net.Dial("tcp", fmt.Sprintf("127.0.0.1:%s", arg))
}
