package main

import (
	"errors"
	"path/filepath"
	"reflect"
	"testing"
	"time"
)

func TestValidateTimeZoneRequestAllowlist(t *testing.T) {
	for _, valid := range []string{
		"America/Los_Angeles",
		"America/New_York",
		"Asia/Tokyo",
		"Asia/Singapore",
		"Asia/Seoul",
		"Europe/London",
		"Asia/Shanghai",
	} {
		winTz, err := validateTimeZoneRequest(setSystemTimeZoneParams{
			TimeZone:    valid,
			DisableAuto: true,
		})
		if err != nil || winTz == "" {
			t.Fatalf("expected %s to pass allowlist, got winTz=%q err=%v", valid, winTz, err)
		}
	}

	// Lock-only current timezone (empty TimeZone with DisableAuto=true)
	if _, err := validateTimeZoneRequest(setSystemTimeZoneParams{
		TimeZone:    "",
		DisableAuto: true,
	}); err != nil {
		t.Fatalf("expected lock-only request to pass, got %v", err)
	}

	// Reject arbitrary / path-traversal / shell-injection payloads
	for _, malicious := range []string{
		"../../etc/passwd",
		"America/Los_Angeles; touch /tmp/pwn",
		"UTC",
		"",
	} {
		if _, err := validateTimeZoneRequest(setSystemTimeZoneParams{
			TimeZone:    malicious,
			DisableAuto: false,
		}); err == nil {
			t.Fatalf("expected malicious/empty timezone %q to be rejected", malicious)
		}
	}
}

func TestWindowsTimeZoneAutoLockFailureStopsBeforeSwitch(t *testing.T) {
	for _, tt := range []struct {
		name   string
		output string
		want   string
	}{
		{"permission denied", "ERROR: Access is denied.", errNotPrivileged},
		{"localized permission denied", "错误: 拒绝访问。", errNotPrivileged},
		{"other failure", "unable to write", "disable Windows tzautoupdate failed: exit status 1 (unable to write)"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			var calls []string
			got := setWindowsTimeZone("Windows", "Pacific Standard Time", true, func(_ time.Duration, name string, _ ...string) (string, error) {
				calls = append(calls, filepath.Base(name))
				return tt.output, errors.New("exit status 1")
			})
			if got != tt.want || !reflect.DeepEqual(calls, []string{"reg.exe"}) {
				t.Fatalf("got result %q and calls %v; want %q and a single registry command", got, calls, tt.want)
			}
		})
	}
}

func TestWindowsTimeZoneSwitchAfterAutoLock(t *testing.T) {
	var calls []string
	got := setWindowsTimeZone("Windows", "Pacific Standard Time", true, func(_ time.Duration, name string, args ...string) (string, error) {
		calls = append(calls, filepath.Base(name))
		if filepath.Base(name) == "tzutil.exe" && !reflect.DeepEqual(args, []string{"/s", "Pacific Standard Time"}) {
			t.Fatalf("unexpected tzutil arguments: %v", args)
		}
		return "", nil
	})
	if got != "" || !reflect.DeepEqual(calls, []string{"reg.exe", "tzutil.exe"}) {
		t.Fatalf("got result %q and calls %v; want success after locking and switching", got, calls)
	}
}

func TestFilterDarwinPhysicalServices(t *testing.T) {
	sample := `An asterisk (*) denotes that a network service is disabled.
Wi-Fi
*Bluetooth PAN
USB 10/100/1000 LAN
Tailscale Tunnel
Mclash VPN`
	got := filterDarwinPhysicalServices(sample)
	if len(got) != 2 || got[0] != "Wi-Fi" || got[1] != "USB 10/100/1000 LAN" {
		t.Fatalf("unexpected filtered services: %#v", got)
	}
}
