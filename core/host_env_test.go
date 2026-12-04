package main

import "testing"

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
