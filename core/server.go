//go:build !cgo

package main

import (
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"sync"
	"sync/atomic"
	"time"
)

const asyncEventQueueCapacity = 256

var (
	conn               io.ReadWriteCloser
	connMu             sync.Mutex
	asyncEventMu       sync.RWMutex
	asyncEventCh       chan []byte
	asyncEventsDropped atomic.Uint64
)

func (result ActionResult) send() {
	data, err := result.Json()
	if err != nil {
		logError("ActionResult marshal error: method=%s id=%s err=%v", result.Method, result.Id, err)
		return
	}
	if result.Id == "" {
		enqueueAsyncEvent(data)
		return
	}
	sendControl(data)
}

func sendMessage(message Message) {
	result := ActionResult{
		Method: messageMethod,
		Data:   message,
	}
	result.send()
}

func writeFrame(w io.Writer, data []byte) (int, error) {
	frame := make([]byte, 4+len(data))
	binary.LittleEndian.PutUint32(frame, uint32(len(data)))
	copy(frame[4:], data)
	return w.Write(frame)
}

func readFrame(r io.Reader) ([]byte, error) {
	lenBuf := make([]byte, 4)
	if _, err := io.ReadFull(r, lenBuf); err != nil {
		return nil, err
	}
	length := binary.LittleEndian.Uint32(lenBuf)
	if length == 0 || length > 32*1024*1024 {
		return nil, fmt.Errorf("invalid frame length: %d", length)
	}
	data := make([]byte, length)
	if _, err := io.ReadFull(r, data); err != nil {
		return nil, err
	}
	return data, nil
}

func enqueueAsyncEvent(data []byte) {
	asyncEventMu.RLock()
	ch := asyncEventCh
	asyncEventMu.RUnlock()
	if ch == nil {
		return
	}
	select {
	case ch <- data:
	default:
		// UI / IPC consumer is temporarily backpressured (e.g. sleep/wake or GPU fence):
		// drop non-critical push telemetry rather than stalling or killing the VPN tunnel.
		asyncEventsDropped.Add(1)
	}
}

func sendControl(data []byte) {
	writeConnFrame(data, true)
}

func send(data []byte) {
	writeConnFrame(data, true)
}

func writeConnFrame(data []byte, isControl bool) {
	connMu.Lock()
	defer connMu.Unlock()
	if conn == nil {
		return
	}
	timeout := 10 * time.Second
	if isControl {
		timeout = 30 * time.Second
	}
	wd, hasDeadline := conn.(interface{ SetWriteDeadline(time.Time) error })
	if hasDeadline {
		_ = wd.SetWriteDeadline(time.Now().Add(timeout))
	}
	n, err := writeFrame(conn, data)
	if err == nil {
		if hasDeadline {
			_ = wd.SetWriteDeadline(time.Time{})
		}
		return
	}
	// If zero bytes entered the stream before write deadline expired, framing is still
	// 100% intact: drop async telemetry without killing the tunnel, or retry control once.
	if n == 0 && errors.Is(err, os.ErrDeadlineExceeded) {
		if !isControl {
			asyncEventsDropped.Add(1)
			if hasDeadline {
				_ = wd.SetWriteDeadline(time.Time{})
			}
			return
		}
		if hasDeadline {
			_ = wd.SetWriteDeadline(time.Now().Add(30 * time.Second))
		}
		n2, retryErr := writeFrame(conn, data)
		if retryErr == nil {
			if hasDeadline {
				_ = wd.SetWriteDeadline(time.Time{})
			}
			return
		}
		n = n2
		err = retryErr
	}
	fmt.Fprintf(os.Stderr, "[CORE-ERR] server write error (control=%v written=%d): %v\n", isControl, n, err)
	_ = conn.Close()
	conn = nil
}

func startServer(arg string) {
	if err := rejectUnsafePrivilegedEnv(); err != nil {
		logError("[PRIV-AUTH] unsafe environment rejected (uid=%d euid=%d ppid=%d): %v", os.Getuid(), os.Geteuid(), os.Getppid(), err)
		os.Exit(78)
	}
	var err error
	conn, err = dial(arg)
	if err != nil {
		panic(err.Error())
	}

	defer func(conn io.Closer) {
		_ = conn.Close()
	}(conn)
	if err := authorizePeer(conn); err != nil {
		logError("[PRIV-AUTH] client authorization failed (uid=%d euid=%d ppid=%d): %v", os.Getuid(), os.Geteuid(), os.Getppid(), err)
		_ = conn.Close()
		os.Exit(78)
	}
	eventCh := make(chan []byte, asyncEventQueueCapacity)
	stopAsync := make(chan struct{})
	asyncEventMu.Lock()
	asyncEventCh = eventCh
	asyncEventMu.Unlock()
	go func() {
		for {
			select {
			case <-stopAsync:
				return
			case payload := <-eventCh:
				writeConnFrame(payload, false)
			}
		}
	}()
	defer func() {
		asyncEventMu.Lock()
		asyncEventCh = nil
		asyncEventMu.Unlock()
		close(stopAsync)
		if isInit.Load() {
			watchdog := time.AfterFunc(5*time.Second, func() {
				logError("[CORE-WATCHDOG] shutdown timed out waiting on runLock, forcing exit")
				os.Exit(0)
			})
			handleShutdown()
			watchdog.Stop()
		}
	}()

	for {
		data, err := readFrame(conn)
		if err != nil {
			if err != io.EOF {
				logError("server read error: %v", err)
			}
			return
		}
		var action = &Action{}

		err = json.Unmarshal(data, action)

		if err != nil {
			logError("server unmarshal error: %v (data: %q)", err, data)
			continue
		}

		result := ActionResult{
			Id:     action.Id,
			Method: action.Method,
		}

		go handleAction(action, result)
	}
}

func nextHandle(action *Action, result ActionResult) bool {
	return false
}
