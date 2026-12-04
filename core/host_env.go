package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"time"
)

const errNotPrivileged = "ERR_NOT_PRIVILEGED"

type setSystemTimeZoneParams struct {
	TimeZone    string `json:"timeZone"`
	DisableAuto bool   `json:"disableAuto"`
}

type setHardwareIpv6Params struct {
	Disable bool `json:"disable"`
}

// Strict allowlist mapping IANA timezone IDs to Windows tzutil IDs.
// Any timezone outside this table is rejected before touching OS state.
var allowedTimeZones = map[string]string{
	"America/Los_Angeles": "Pacific Standard Time",
	"America/New_York":    "Eastern Standard Time",
	"America/Chicago":     "Central Standard Time",
	"Asia/Tokyo":          "Tokyo Standard Time",
	"Asia/Singapore":      "Singapore Standard Time",
	"Asia/Seoul":          "Korea Standard Time",
	"Asia/Taipei":         "Taipei Standard Time",
	"Europe/London":       "GMT Standard Time",
	"Europe/Berlin":       "W. Europe Standard Time",
	"Australia/Sydney":    "AUS Eastern Standard Time",
	"Asia/Shanghai":       "China Standard Time",
}

func validateTimeZoneRequest(params setSystemTimeZoneParams) (string, error) {
	tz := strings.TrimSpace(params.TimeZone)
	if tz == "" {
		if !params.DisableAuto {
			return "", fmt.Errorf("empty timezone request")
		}
		return "", nil
	}
	winTz, ok := allowedTimeZones[tz]
	if !ok {
		return "", fmt.Errorf("unsupported timezone identifier: %s", tz)
	}
	return winTz, nil
}

func runBoundedCleanCmd(timeout time.Duration, name string, args ...string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, name, args...)
	if runtime.GOOS == "windows" {
		sysRoot := os.Getenv("SystemRoot")
		if sysRoot == "" {
			sysRoot = `C:\Windows`
		}
		cmd.Env = []string{
			"SystemRoot=" + sysRoot,
			`PATH=` + filepath.Join(sysRoot, "System32") + `;` + filepath.Join(sysRoot, `System32\WindowsPowerShell\v1.0`),
		}
	} else {
		cmd.Env = []string{"PATH=/usr/sbin:/usr/bin:/sbin:/bin", "LC_ALL=C"}
	}
	out, err := cmd.CombinedOutput()
	return strings.TrimSpace(string(out)), err
}

func handleSetSystemTimeZone(raw string, result ActionResult) {
	go func() {
		var params setSystemTimeZoneParams
		if err := json.Unmarshal([]byte(raw), &params); err != nil {
			result.success(fmt.Sprintf("invalid params: %v", err))
			return
		}
		winTz, err := validateTimeZoneRequest(params)
		if err != nil {
			result.success(err.Error())
			return
		}
		tz := strings.TrimSpace(params.TimeZone)

		switch runtime.GOOS {
		case "darwin":
			if os.Geteuid() != 0 {
				result.success(errNotPrivileged)
				return
			}
			if params.DisableAuto {
				const autoPlist = "/Library/Preferences/com.apple.timezone.auto"
				if out, cmdErr := runBoundedCleanCmd(
					6*time.Second,
					"/usr/bin/defaults",
					"write",
					autoPlist,
					"Active",
					"-bool",
					"NO",
				); cmdErr != nil {
					result.success(fmt.Sprintf("failed to disable AutoTimeZone: %v (%s)", cmdErr, out))
					return
				}
				_ = os.Chmod(autoPlist+".plist", 0o644)
			}
			if tz != "" {
				zoneFile := filepath.Join("/var/db/timezone/zoneinfo", tz)
				st, statErr := os.Stat(zoneFile)
				if statErr != nil || st.IsDir() {
					result.success(fmt.Sprintf("zoneinfo missing on host: %s", tz))
					return
				}
				tmpLink := fmt.Sprintf("/etc/.localtime.mclash.%d", os.Getpid())
				_ = os.Remove(tmpLink)
				if symErr := os.Symlink(zoneFile, tmpLink); symErr != nil {
					result.success(fmt.Sprintf("symlink timezone failed: %v", symErr))
					return
				}
				if renErr := os.Rename(tmpLink, "/etc/localtime"); renErr != nil {
					_ = os.Remove(tmpLink)
					result.success(fmt.Sprintf("update /etc/localtime failed: %v", renErr))
					return
				}
				// Best-effort systemsetup + timed HUP notification (never fatal on macOS 15/26 FDA restrictions).
				_, _ = runBoundedCleanCmd(4*time.Second, "/usr/sbin/systemsetup", "-settimezone", tz)
			}
			_, _ = runBoundedCleanCmd(3*time.Second, "/usr/bin/killall", "-HUP", "timed")
			result.success("")
			return

		case "windows":
			sysRoot := os.Getenv("SystemRoot")
			if sysRoot == "" {
				sysRoot = `C:\Windows`
			}
			if params.DisableAuto {
				regExe := filepath.Join(sysRoot, "System32", "reg.exe")
				out, regErr := runBoundedCleanCmd(
					6*time.Second,
					regExe,
					"add",
					`HKLM\SYSTEM\CurrentControlSet\Services\tzautoupdate`,
					"/v", "Start",
					"/t", "REG_DWORD",
					"/d", "4",
					"/f",
				)
				if regErr != nil && tz == "" {
					if strings.Contains(strings.ToLower(out), "access is denied") ||
						strings.Contains(out, "拒绝访问") {
						result.success(errNotPrivileged)
						return
					}
					result.success(fmt.Sprintf("disable Windows tzautoupdate failed: %v (%s)", regErr, out))
					return
				}
			}
			if winTz != "" {
				tzutilExe := filepath.Join(sysRoot, "System32", "tzutil.exe")
				if out, tzErr := runBoundedCleanCmd(6*time.Second, tzutilExe, "/s", winTz); tzErr != nil {
					result.success(fmt.Sprintf("tzutil failed: %v (%s)", tzErr, out))
					return
				}
			}
			result.success("")
			return

		default:
			result.success("unsupported platform for system timezone")
		}
	}()
}

func filterDarwinPhysicalServices(rawList string) []string {
	lines := strings.Split(strings.ReplaceAll(rawList, "\r\n", "\n"), "\n")
	var out []string
	for idx, line := range lines {
		trimmed := strings.TrimSpace(line)
		if trimmed == "" {
			continue
		}
		if idx == 0 && strings.Contains(strings.ToLower(trimmed), "asterisk") {
			continue
		}
		if strings.HasPrefix(trimmed, "*") {
			continue
		}
		lower := strings.ToLower(trimmed)
		if strings.Contains(lower, "vpn") ||
			strings.Contains(lower, "tailscale") ||
			strings.Contains(lower, "utun") ||
			strings.Contains(lower, "mclash") ||
			strings.Contains(lower, "clash") {
			continue
		}
		out = append(out, trimmed)
	}
	return out
}

func handleSetHardwareIpv6(raw string, result ActionResult) {
	go func() {
		var params setHardwareIpv6Params
		if err := json.Unmarshal([]byte(raw), &params); err != nil {
			result.success(fmt.Sprintf("invalid params: %v", err))
			return
		}
		switch runtime.GOOS {
		case "darwin":
			if os.Geteuid() != 0 {
				result.success(errNotPrivileged)
				return
			}
			listOut, err := runBoundedCleanCmd(
				6*time.Second,
				"/usr/sbin/networksetup",
				"-listallnetworkservices",
			)
			if err != nil {
				result.success(fmt.Sprintf("list network services failed: %v (%s)", err, listOut))
				return
			}
			services := filterDarwinPhysicalServices(listOut)
			flag := "-setv6off"
			if !params.Disable {
				flag = "-setv6automatic"
			}
			var errs []string
			for _, svc := range services {
				if out, svcErr := runBoundedCleanCmd(6*time.Second, "/usr/sbin/networksetup", flag, svc); svcErr != nil {
					errs = append(errs, fmt.Sprintf("%s: %s", svc, out))
				}
			}
			if len(services) > 0 && len(errs) == len(services) {
				result.success(strings.Join(errs, "; "))
				return
			}
			result.success("")
			return

		case "windows":
			sysRoot := os.Getenv("SystemRoot")
			if sysRoot == "" {
				sysRoot = `C:\Windows`
			}
			psExe := filepath.Join(sysRoot, "System32", "WindowsPowerShell", "v1.0", "powershell.exe")
			psCmd := "Disable-NetAdapterBinding -Name '*' -ComponentID ms_tcpip6 -ErrorAction Stop"
			if !params.Disable {
				psCmd = "Enable-NetAdapterBinding -Name '*' -ComponentID ms_tcpip6 -ErrorAction Stop"
			}
			out, err := runBoundedCleanCmd(10*time.Second, psExe, "-NoProfile", "-NonInteractive", "-Command", psCmd)
			if err != nil {
				if strings.Contains(strings.ToLower(out), "access is denied") ||
					strings.Contains(out, "拒绝访问") ||
					strings.Contains(strings.ToLower(out), "permissiondenied") {
					result.success(errNotPrivileged)
					return
				}
				result.success(fmt.Sprintf("ipv6 adapter update failed: %v (%s)", err, out))
				return
			}
			result.success("")
			return

		default:
			result.success("unsupported platform for hardware IPv6 toggle")
		}
	}()
}
