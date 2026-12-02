//go:build windows && !cgo

package main

import (
	"io"
	"os"
	"time"

	"github.com/Microsoft/go-winio"
	"golang.org/x/sys/windows"
)

const securitySqosPresent = 0x00100000 // SECURITY_SQOS_PRESENT | SECURITY_ANONYMOUS (0)

type windowsPipeConn struct {
	io.ReadWriteCloser
	handle windows.Handle
}

func (c *windowsPipeConn) SetWriteDeadline(t time.Time) error {
	if wd, ok := c.ReadWriteCloser.(interface{ SetWriteDeadline(time.Time) error }); ok {
		return wd.SetWriteDeadline(t)
	}
	return nil
}

func dial(path string) (io.ReadWriteCloser, error) {
	pathPtr, err := windows.UTF16PtrFromString(path)
	if err != nil {
		return nil, err
	}
	deadline := time.Now().Add(2 * time.Second)
	for {
		h, openErr := windows.CreateFile(
			pathPtr,
			windows.GENERIC_READ|windows.GENERIC_WRITE,
			0,
			nil,
			windows.OPEN_EXISTING,
			windows.FILE_FLAG_OVERLAPPED|securitySqosPresent,
			0,
		)
		if openErr == nil {
			rw, wrapErr := winio.NewOpenFile(h)
			if wrapErr != nil {
				_ = windows.CloseHandle(h)
				return nil, wrapErr
			}
			return &windowsPipeConn{ReadWriteCloser: rw, handle: h}, nil
		}
		if openErr != windows.ERROR_PIPE_BUSY || time.Now().After(deadline) {
			return nil, &os.PathError{Op: "open", Path: path, Err: openErr}
		}
		time.Sleep(10 * time.Millisecond)
	}
}

