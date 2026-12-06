//go:build !cgo

package main

import (
	"bytes"
	"errors"
	"os"
	"testing"
	"time"

	"github.com/metacubex/mihomo/tunnel/statistic"
)

type stubDeadlineConn struct {
	buf                       bytes.Buffer
	closed                    bool
	deadlines                 []time.Time
	failNextZeroByteDeadlines int
	partialBytesBeforeErr     int
}

func (s *stubDeadlineConn) Read(p []byte) (int, error) {
	return s.buf.Read(p)
}

func (s *stubDeadlineConn) Write(p []byte) (int, error) {
	if s.partialBytesBeforeErr > 0 {
		n := s.partialBytesBeforeErr
		if n > len(p) {
			n = len(p)
		}
		_, _ = s.buf.Write(p[:n])
		s.partialBytesBeforeErr = 0
		return n, os.ErrDeadlineExceeded
	}
	if s.failNextZeroByteDeadlines > 0 {
		s.failNextZeroByteDeadlines--
		return 0, os.ErrDeadlineExceeded
	}
	return s.buf.Write(p)
}

func (s *stubDeadlineConn) Close() error {
	s.closed = true
	return nil
}

func (s *stubDeadlineConn) SetWriteDeadline(t time.Time) error {
	s.deadlines = append(s.deadlines, t)
	return nil
}

func TestAsyncEventBackpressureNeverBlocksOrClosesConn(t *testing.T) {
	connMu.Lock()
	prevConn := conn
	stub := &stubDeadlineConn{}
	conn = stub
	connMu.Unlock()

	asyncEventMu.Lock()
	prevCh := asyncEventCh
	ch := make(chan []byte, asyncEventQueueCapacity)
	asyncEventCh = ch
	asyncEventMu.Unlock()
	prevDropped := asyncEventsDropped.Swap(0)

	t.Cleanup(func() {
		connMu.Lock()
		conn = prevConn
		connMu.Unlock()
		asyncEventMu.Lock()
		asyncEventCh = prevCh
		asyncEventMu.Unlock()
		asyncEventsDropped.Store(prevDropped)
	})

	done := make(chan struct{})
	const totalEvents = 1500
	go func() {
		for i := 0; i < totalEvents; i++ {
			sendMessage(Message{
				Type: RequestMessage,
				Data: "wake-burst-telemetry",
			})
		}
		close(done)
	}()

	select {
	case <-done:
	case <-time.After(800 * time.Millisecond):
		t.Fatal("sendMessage blocked when asyncEventCh consumer was stalled")
	}

	if got := len(ch); got != asyncEventQueueCapacity {
		t.Fatalf("expected queue length %d, got %d", asyncEventQueueCapacity, got)
	}
	wantDropped := uint64(totalEvents - asyncEventQueueCapacity)
	if got := asyncEventsDropped.Load(); got != wantDropped {
		t.Fatalf("expected %d dropped async events, got %d", wantDropped, got)
	}
	if stub.closed {
		t.Fatal("backpressured async telemetry must never close the control/TUN socket")
	}
}

func TestWriteConnFrameZeroByteDeadlineKeepsTunnelAliveAndPartialWriteCloses(t *testing.T) {
	connMu.Lock()
	prevConn := conn
	connMu.Unlock()
	prevDropped := asyncEventsDropped.Swap(0)
	t.Cleanup(func() {
		connMu.Lock()
		conn = prevConn
		connMu.Unlock()
		asyncEventsDropped.Store(prevDropped)
	})

	t.Run("zero-byte deadline on async frame drops frame without closing conn", func(t *testing.T) {
		stub := &stubDeadlineConn{failNextZeroByteDeadlines: 1}
		connMu.Lock()
		conn = stub
		connMu.Unlock()
		asyncEventsDropped.Store(0)

		writeConnFrame([]byte(`{"type":"request"}`), false)
		if stub.closed {
			t.Fatal("expected conn to stay open on 0-byte async write deadline")
		}
		if got := asyncEventsDropped.Load(); got != 1 {
			t.Fatalf("expected 1 dropped async frame, got %d", got)
		}

		// Stream framing must still be 100% intact for subsequent control RPCs.
		writeConnFrame([]byte(`{"id":"rpc-after-drop"}`), true)
		frame, err := readFrame(&stub.buf)
		if err != nil {
			t.Fatalf("readFrame after async drop failed: %v", err)
		}
		if string(frame) != `{"id":"rpc-after-drop"}` {
			t.Fatalf("unexpected frame payload: %s", string(frame))
		}
	})

	t.Run("zero-byte deadline on control frame retries once and succeeds", func(t *testing.T) {
		stub := &stubDeadlineConn{failNextZeroByteDeadlines: 1}
		connMu.Lock()
		conn = stub
		connMu.Unlock()

		writeConnFrame([]byte(`{"id":"rpc-retry-ok"}`), true)
		if stub.closed {
			t.Fatal("expected control retry to keep conn open")
		}
		frame, err := readFrame(&stub.buf)
		if err != nil {
			t.Fatalf("readFrame after control retry failed: %v", err)
		}
		if string(frame) != `{"id":"rpc-retry-ok"}` {
			t.Fatalf("unexpected control payload: %s", string(frame))
		}
	})

	t.Run("partial write closes conn to prevent length-prefix framing desync", func(t *testing.T) {
		stub := &stubDeadlineConn{partialBytesBeforeErr: 2}
		connMu.Lock()
		conn = stub
		connMu.Unlock()

		writeConnFrame([]byte(`{"id":"partial-corrupt"}`), true)
		if !stub.closed {
			t.Fatal("expected partial frame write to close conn")
		}
		connMu.Lock()
		stillSet := conn != nil
		connMu.Unlock()
		if stillSet {
			t.Fatal("expected global conn to be cleared after partial write close")
		}
		if !errors.Is(os.ErrDeadlineExceeded, os.ErrDeadlineExceeded) {
			t.Fatal("unreachable")
		}
	})
}

func TestRequestNotifyGuardedByIsInitAndRateLimited(t *testing.T) {
	prevInit := isInit.Swap(false)
	prevSec := reqWindowSec.Swap(0)
	prevCnt := reqWindowCount.Swap(0)
	asyncEventMu.Lock()
	prevCh := asyncEventCh
	ch := make(chan []byte, asyncEventQueueCapacity)
	asyncEventCh = ch
	asyncEventMu.Unlock()

	t.Cleanup(func() {
		isInit.Store(prevInit)
		reqWindowSec.Store(prevSec)
		reqWindowCount.Store(prevCnt)
		asyncEventMu.Lock()
		asyncEventCh = prevCh
		asyncEventMu.Unlock()
	})

	for i := 0; i < 20; i++ {
		statistic.DefaultRequestNotify(nil)
	}
	if got := len(ch); got != 0 {
		t.Fatalf("expected 0 request events while isInit=false, got %d", got)
	}

	isInit.Store(true)
	for i := 0; i < 240; i++ {
		statistic.DefaultRequestNotify(nil)
	}
	if got := len(ch); got > 80 || got == 0 {
		t.Fatalf("expected request burst to be rate-limited into (0, 80], got %d", got)
	}
}
