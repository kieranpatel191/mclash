//go:build !cgo

package main

import (
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"sync"
	"time"
)

var (
	conn   io.ReadWriteCloser
	connMu sync.Mutex
)

func (result ActionResult) send() {
	data, err := result.Json()
	if err != nil {
		logError("ActionResult marshal error: method=%s id=%s err=%v", result.Method, result.Id, err)
		return
	}
	send(data)
}

func sendMessage(message Message) {
	result := ActionResult{
		Method: messageMethod,
		Data:   message,
	}
	result.send()
}

func writeFrame(w io.Writer, data []byte) error {
	frame := make([]byte, 4+len(data))
	binary.LittleEndian.PutUint32(frame, uint32(len(data)))
	copy(frame[4:], data)
	_, err := w.Write(frame)
	return err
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

func send(data []byte) {
	connMu.Lock()
	defer connMu.Unlock()
	if conn == nil {
		return
	}
	if wd, ok := conn.(interface{ SetWriteDeadline(time.Time) error }); ok {
		_ = wd.SetWriteDeadline(time.Now().Add(5 * time.Second))
	}
	if err := writeFrame(conn, data); err != nil {
		fmt.Fprintf(os.Stderr, "[CORE-ERR] server write error: %v\n", err)
		_ = conn.Close()
		conn = nil
	}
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
	defer func() {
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
