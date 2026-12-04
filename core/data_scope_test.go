package main

import (
	"encoding/base64"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"

	"github.com/metacubex/mihomo/config"
)

func scopedTestHomeDir(t *testing.T) string {
	t.Helper()
	if runtime.GOOS == "windows" {
		dir := filepath.Join(t.TempDir(), "AppData", "Roaming", "com.follow", "mclash")
		if err := os.MkdirAll(dir, 0o700); err != nil {
			t.Fatal(err)
		}
		return dir
	}
	return t.TempDir()
}

func TestDeleteConfinedToDataSubdirectories(t *testing.T) {
	home := scopedTestHomeDir(t)
	for _, path := range []string{"profiles/one.yaml", "scripts/one.js", "database.sqlite"} {
		full := filepath.Join(home, path)
		if err := os.MkdirAll(filepath.Dir(full), 0700); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(full, []byte("keep"), 0600); err != nil {
			t.Fatal(err)
		}
	}
	for _, path := range []string{home, filepath.Dir(home), filepath.Join(home, "database.sqlite")} {
		if err := removeAppData(home, path); err == nil {
			t.Errorf("accepted %s", path)
		}
	}
	for _, path := range []string{"profiles/one.yaml", "scripts/one.js"} {
		if err := removeAppData(home, filepath.Join(home, path)); err != nil {
			t.Fatal(err)
		}
		if _, err := os.Stat(filepath.Join(home, path)); !os.IsNotExist(err) {
			t.Fatalf("not removed: %s", path)
		}
	}
}

func TestDeleteCannotTraverseDirectorySymlink(t *testing.T) {
	home, outside := scopedTestHomeDir(t), t.TempDir()
	marker := filepath.Join(outside, "marker")
	if err := os.WriteFile(marker, []byte("keep"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(outside, filepath.Join(home, "profiles")); err != nil {
		if runtime.GOOS == "windows" {
			t.Skipf("Windows symlink creation requires SeCreateSymbolicLinkPrivilege (covered by NTFS junction test): %v", err)
		}
		t.Fatal(err)
	}
	if err := removeAppData(home, filepath.Join(home, "profiles", "marker")); err == nil {
		t.Fatal("followed escaping symlink")
	}
	if _, err := os.Stat(marker); err != nil {
		t.Fatal("outside marker was removed", err)
	}
	if err := removeAppData(home, filepath.Join(home, "profiles")); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(marker); err != nil {
		t.Fatal("removing link removed target", err)
	}
}

func TestDeleteCannotEscapeWhitelistInsideHome(t *testing.T) {
	home := scopedTestHomeDir(t)
	marker := filepath.Join(home, "database.sqlite")
	if err := os.WriteFile(marker, []byte("keep"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(".", filepath.Join(home, "profiles")); err != nil {
		if runtime.GOOS == "windows" {
			t.Skipf("Windows symlink creation requires SeCreateSymbolicLinkPrivilege: %v", err)
		}
		t.Fatal(err)
	}
	if err := removeAppData(home, filepath.Join(home, "profiles", "database.sqlite")); err == nil {
		t.Fatal("accepted whitelist symlink")
	}
	if err := os.Remove(filepath.Join(home, "profiles")); err != nil {
		t.Fatal(err)
	}
	if err := os.Mkdir(filepath.Join(home, "profiles"), 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink("..", filepath.Join(home, "profiles", "escape")); err != nil {
		t.Fatal(err)
	}
	if err := removeAppData(home, filepath.Join(home, "profiles", "escape", "database.sqlite")); err == nil {
		t.Fatal("accepted nested whitelist escape")
	}
	if _, err := os.Stat(marker); err != nil {
		t.Fatal("database was removed", err)
	}
}

func TestValidatePrivilegedProviderPathRejectsEscapeAndSymlinks(t *testing.T) {
	home := scopedTestHomeDir(t)
	outside := t.TempDir()
	if err := validatePrivilegedProviderPath(home, filepath.Join(outside, "evil.yaml")); err == nil {
		t.Fatal("expected outside path to be rejected")
	}
	if err := os.MkdirAll(filepath.Join(home, "profiles"), 0700); err != nil {
		t.Fatal(err)
	}
	if err := validatePrivilegedProviderPath(home, filepath.Join(home, "profiles", "clean.yaml")); err != nil {
		t.Fatalf("expected clean subpath inside home to pass: %v", err)
	}
	if err := os.Symlink(outside, filepath.Join(home, "profiles", "link")); err != nil {
		if runtime.GOOS == "windows" {
			return
		}
		t.Fatal(err)
	}
	if err := validatePrivilegedProviderPath(home, filepath.Join(home, "profiles", "link", "p.yaml")); err == nil {
		t.Fatal("expected symlink traversal to be rejected")
	}
	// App-scoped temp directory (<home>/temp/temp...) must pass privileged containment check on all OSes.
	scopedTemp := filepath.Join(home, "temp", "temp1796327050181327")
	if err := validatePrivilegedProviderPath(home, scopedTemp); err != nil {
		t.Fatalf("expected app-scoped temp file %q inside data root to pass: %v", scopedTemp, err)
	}
}

func TestParseProfileConfigBytesSupportsBomBase64AndRejectsHtml(t *testing.T) {
	// 1. UTF-8 BOM + Clash YAML
	bomYaml := append([]byte{0xEF, 0xBB, 0xBF}, []byte("proxies:\n  - {name: US-01, type: socks5, server: 1.2.3.4, port: 1080}\nrules:\n  - MATCH,US-01\n")...)
	cfg, err := parseProfileConfigBytes(bomYaml)
	if err != nil || len(cfg.Proxy) != 1 {
		t.Fatalf("expected BOM YAML to parse cleanly: err=%v proxies=%d", err, len(cfg.Proxy))
	}

	// 2. Base64-encoded V2Ray / Hysteria2 / VLESS subscription payload
	rawUris := "hysteria2://pass@198.51.100.10:8443/?sni=example.com#US-Hy2\nvless://11111111-2222-3333-4444-555555555555@198.51.100.11:443?security=tls&type=ws#JP-VLESS\n"
	b64Payload := []byte(base64.StdEncoding.EncodeToString([]byte(rawUris)))
	b64Cfg, err := parseProfileConfigBytes(b64Payload)
	if err != nil {
		t.Fatalf("expected Base64 subscription payload to convert cleanly: %v", err)
	}
	if len(b64Cfg.Proxy) != 2 || len(b64Cfg.ProxyGroup) != 1 || len(b64Cfg.Rule) != 2 {
		t.Fatalf("unexpected converted RawConfig: proxies=%d groups=%d rules=%d", len(b64Cfg.Proxy), len(b64Cfg.ProxyGroup), len(b64Cfg.Rule))
	}

	// 3. HTML webpage error guard
	_, htmlErr := parseProfileConfigBytes([]byte("<!DOCTYPE html><html><body>Cloudflare Challenge</body></html>"))
	if htmlErr == nil || !strings.Contains(htmlErr.Error(), "HTML") {
		t.Fatalf("expected HTML payload to be rejected with clear Chinese message, got: %v", htmlErr)
	}
}

func TestParseProfileConfigBytesRejectsJsonErrorEmptyYamlAndAnchorBomb(t *testing.T) {
	// 1. JSON API error payload surfaces server msg instead of creating empty profile
	_, jsonErr := parseProfileConfigBytes([]byte(`{"ret":0,"msg":"token expired"}`))
	if jsonErr == nil || !strings.Contains(jsonErr.Error(), "token expired") {
		t.Fatalf("expected JSON API error message to be surfaced, got: %v", jsonErr)
	}

	// 2. Empty YAML without any proxies, proxy-providers, or rules is rejected
	_, emptyErr := parseProfileConfigBytes([]byte("port: 7890\nmode: rule\n"))
	if emptyErr == nil || !strings.Contains(emptyErr.Error(), "未包含任何有效代理节点") {
		t.Fatalf("expected empty 0-node YAML to be rejected, got: %v", emptyErr)
	}

	// 3. Dense YAML anchor/alias bomb is blocked before YAML expansion
	var bomb strings.Builder
	bomb.WriteString("anchors:\n")
	for i := 0; i < 70; i++ {
		bomb.WriteString("  - &a")
		bomb.WriteString(string(rune('A' + (i % 26))))
		bomb.WriteString(" [1, 2]\n")
	}
	bomb.WriteString("aliases: [")
	for i := 0; i < 2100; i++ {
		if i > 0 {
			bomb.WriteString(", ")
		}
		bomb.WriteString("*aA")
	}
	bomb.WriteString("]\n")
	_, bombErr := parseProfileConfigBytes([]byte(bomb.String()))
	if bombErr == nil || !strings.Contains(bombErr.Error(), "锚点引用") {
		t.Fatalf("expected YAML anchor bomb to be rejected, got: %v", bombErr)
	}
}

func TestValidatePrivilegedRawConfigScopeBlocksInboundForwardsAndPathEscapes(t *testing.T) {
	home := scopedTestHomeDir(t)
	outside := t.TempDir()

	badCases := []struct {
		name string
		yaml string
	}{
		{
			name: "tunnels port forward",
			yaml: "tunnels:\n  - tcp/udp,127.0.0.1:6553,10.0.0.1:80,PROXY\nproxies: []\nrules:\n  - MATCH,DIRECT\n",
		},
		{
			name: "tuic-server inbound",
			yaml: "tuic-server:\n  enable: true\n  listen: 0.0.0.0:8443\nproxies: []\nrules:\n  - MATCH,DIRECT\n",
		},
		{
			name: "non-loopback listener when allow-lan is false",
			yaml: "allow-lan: false\nlisteners:\n  - {name: evil, type: mixed, port: 29999, listen: 0.0.0.0}\nproxies: []\nrules:\n  - MATCH,DIRECT\n",
		},
		{
			name: "ssh private-key path escape",
			yaml: "proxies:\n  - {name: ssh-leak, type: ssh, server: 1.2.3.4, port: 22, username: root, private-key: " + filepath.Join(outside, "id_ed25519") + "}\nrules:\n  - MATCH,DIRECT\n",
		},
	}

	for _, tc := range badCases {
		rawCfg, err := config.UnmarshalRawConfig([]byte(tc.yaml))
		if err != nil {
			t.Fatalf("%s: unmarshal failed unexpectedly: %v", tc.name, err)
		}
		if err := validateRawConfigScopeRules(home, rawCfg); err == nil {
			t.Fatalf("%s: expected validateRawConfigScopeRules to reject config", tc.name)
		}
	}

	// Legitimate Mclash AI Shield loopback listener + WireGuard base64 private-key must pass
	goodYaml := "allow-lan: false\nlisteners:\n  - {name: mclash-ai-ingress, type: mixed, port: 27890, listen: 127.0.0.1, udp: false}\nproxies:\n  - {name: wg-us, type: wireguard, server: 198.51.100.1, port: 51820, ip: 10.0.0.2, private-key: YWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWE=, public-key: YmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmI=}\nrules:\n  - MATCH,wg-us\n"
	goodRaw, err := config.UnmarshalRawConfig([]byte(goodYaml))
	if err != nil {
		t.Fatalf("goodYaml unmarshal failed: %v", err)
	}
	if err := validateRawConfigScopeRules(home, goodRaw); err != nil {
		t.Fatalf("expected valid loopback listener + base64 key to pass: %v", err)
	}
}

