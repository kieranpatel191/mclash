//go:build !cgo

package main

import (
	"bytes"
	"encoding/binary"
	"testing"
)

func TestReadFrameRejectsUnboundedAllocation(t *testing.T) {
	for _, length := range []uint32{0, 32*1024*1024 + 1, ^uint32(0)} {
		var buffer bytes.Buffer
		binary.Write(&buffer, binary.LittleEndian, length)
		if _, err := readFrame(&buffer); err == nil {
			t.Fatalf("accepted %d", length)
		}
	}
}
