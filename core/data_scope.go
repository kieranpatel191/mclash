package main

import (
	"fmt"
	"io"
	"net"
	"os"
	"path/filepath"
	"strings"

	"github.com/metacubex/mihomo/adapter/provider"
	"github.com/metacubex/mihomo/config"
	"github.com/metacubex/mihomo/constant"
	cp "github.com/metacubex/mihomo/constant/provider"
	"github.com/metacubex/mihomo/log"
	rp "github.com/metacubex/mihomo/rules/provider"
)

const maxProfileConfigBytes = 16 * 1024 * 1024

func rejectUnsafePrivilegedEnv() error {
	if !isPrivilegedProcess() {
		return nil
	}
	for _, entry := range os.Environ() {
		key, val, ok := strings.Cut(entry, "=")
		if !ok {
			continue
		}
		upper := strings.ToUpper(strings.TrimSpace(key))
		switch {
		case strings.HasPrefix(upper, "DYLD_"),
			strings.HasPrefix(upper, "LD_"):
			return fmt.Errorf("forbidden loader environment variable %q in privileged core", key)
		case (upper == "SKIP_SAFE_PATH_CHECK" || upper == "SAFE_PATHS") && strings.TrimSpace(val) != "":
			return fmt.Errorf("forbidden mihomo path-override environment variable %q in privileged core", key)
		}
	}
	return nil
}

func resolveCanonicalExistingAncestor(target string) string {
	cleaned := filepath.Clean(target)
	cur := cleaned
	var tail []string
	for {
		if resolved, err := filepath.EvalSymlinks(cur); err == nil {
			for i := len(tail) - 1; i >= 0; i-- {
				resolved = filepath.Join(resolved, tail[i])
			}
			return filepath.Clean(resolved)
		}
		parent := filepath.Dir(cur)
		if parent == cur {
			return cleaned
		}
		tail = append(tail, filepath.Base(cur))
		cur = parent
	}
}

func resolveScopedRelPath(home, target string) (string, string, error) {
	cleanHome := filepath.Clean(home)
	cleanTarget := filepath.Clean(target)
	rel, err := filepath.Rel(cleanHome, cleanTarget)
	if err != nil || !filepath.IsLocal(rel) {
		canonHome := resolveCanonicalExistingAncestor(cleanHome)
		canonTarget := resolveCanonicalExistingAncestor(cleanTarget)
		rel2, err2 := filepath.Rel(canonHome, canonTarget)
		if err2 != nil || !filepath.IsLocal(rel2) {
			return cleanHome, "", fmt.Errorf("provider path %q escapes data root %q", target, cleanHome)
		}
		cleanHome = canonHome
		rel = rel2
	}
	current := cleanHome
	for _, part := range strings.Split(rel, string(filepath.Separator)) {
		if part == "" || part == "." {
			continue
		}
		current = filepath.Join(current, part)
		info, lerr := os.Lstat(current)
		if os.IsNotExist(lerr) {
			break
		}
		if lerr != nil {
			return cleanHome, "", lerr
		}
		if info.Mode()&os.ModeSymlink != 0 || (!info.IsDir() && !info.Mode().IsRegular()) {
			return cleanHome, "", fmt.Errorf("provider path %q traverses symlink or reparse point %q", target, current)
		}
	}
	return cleanHome, rel, nil
}

func readBoundedFromFile(f *os.File, maxBytes int64) ([]byte, error) {
	if info, err := f.Stat(); err == nil && info.Size() > maxBytes {
		return nil, fmt.Errorf("配置文件体积超过 %d MB 安全上限", maxBytes/(1024*1024))
	}
	data, err := io.ReadAll(io.LimitReader(f, maxBytes+1))
	if err != nil {
		return nil, err
	}
	if int64(len(data)) > maxBytes {
		return nil, fmt.Errorf("配置文件体积超过 %d MB 安全上限", maxBytes/(1024*1024))
	}
	return data, nil
}

func readConfigScoped(path string) ([]byte, error) {
	if !isPrivilegedProcess() {
		return readFile(path)
	}
	if !isInit.Load() {
		return nil, fmt.Errorf("privileged core is not initialized")
	}
	home := constant.Path.HomeDir()
	cleanHome, rel, err := resolveScopedRelPath(home, path)
	if err != nil {
		return nil, err
	}
	root, err := openDataRoot(cleanHome)
	if err != nil {
		return nil, err
	}
	defer root.Close()
	f, err := root.Open(rel)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	return readBoundedFromFile(f, maxProfileConfigBytes)
}

func validatePrivilegedProviderPath(home, target string) error {
	_, _, err := resolveScopedRelPath(home, target)
	return err
}

func resolveConfigRefPath(home, raw string) string {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" || filepath.IsAbs(trimmed) {
		return trimmed
	}
	return filepath.Join(home, trimmed)
}

func isLoopbackListenHost(listenAddr string) bool {
	trimmed := strings.TrimSpace(listenAddr)
	if trimmed == "" {
		return false
	}
	host := trimmed
	if h, _, err := net.SplitHostPort(trimmed); err == nil {
		host = h
	}
	host = strings.Trim(strings.ToLower(strings.TrimSpace(host)), "[]")
	return host == "127.0.0.1" || host == "::1" || host == "localhost"
}

func validateMaybeCertOrPath(home, fieldName, raw string) error {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" || strings.Contains(trimmed, "-----BEGIN") {
		return nil
	}
	if err := validatePrivilegedProviderPath(home, resolveConfigRefPath(home, trimmed)); err != nil {
		return fmt.Errorf("%s rejected: %w", fieldName, err)
	}
	return nil
}

func validatePrivilegedRawConfigScope(home string, rawCfg *config.RawConfig) error {
	if !isPrivilegedProcess() || rawCfg == nil {
		return nil
	}
	return validateRawConfigScopeRules(home, rawCfg)
}

func validateRawConfigScopeRules(home string, rawCfg *config.RawConfig) error {
	if rawCfg == nil {
		return nil
	}
	if len(rawCfg.Tunnels) > 0 {
		return fmt.Errorf("privileged core forbids custom tunnels")
	}
	if rawCfg.TuicServer.Enable {
		return fmt.Errorf("privileged core forbids tuic-server inbound")
	}
	if rawCfg.IPTables.Enable {
		return fmt.Errorf("privileged core forbids custom iptables rules")
	}
	if strings.TrimSpace(rawCfg.ShadowSocksConfig) != "" || strings.TrimSpace(rawCfg.VmessConfig) != "" {
		return fmt.Errorf("privileged core forbids legacy ss-config/vmess-config listeners")
	}
	if !rawCfg.AllowLan {
		for idx, l := range rawCfg.Listeners {
			listenVal, _ := l["listen"].(string)
			if !isLoopbackListenHost(listenVal) {
				return fmt.Errorf("privileged listener[%d] must bind loopback when allow-lan is disabled (got %q)", idx, listenVal)
			}
		}
	}
	if err := validateMaybeCertOrPath(home, "tls.certificate", rawCfg.TLS.Certificate); err != nil {
		return err
	}
	if err := validateMaybeCertOrPath(home, "tls.private-key", rawCfg.TLS.PrivateKey); err != nil {
		return err
	}
	if err := validateMaybeCertOrPath(home, "tls.client-auth-cert", rawCfg.TLS.ClientAuthCert); err != nil {
		return err
	}
	if err := validateMaybeCertOrPath(home, "tls.ech-key", rawCfg.TLS.EchKey); err != nil {
		return err
	}
	for i, c := range rawCfg.TLS.CustomTrustCert {
		if err := validateMaybeCertOrPath(home, fmt.Sprintf("tls.custom-certifactes[%d]", i), c); err != nil {
			return err
		}
	}
	for idx, p := range rawCfg.Proxy {
		pType, _ := p["type"].(string)
		pType = strings.ToLower(strings.TrimSpace(pType))
		for _, dirKey := range []string{"state-dir", "planet"} {
			if rawVal, ok := p[dirKey].(string); ok && strings.TrimSpace(rawVal) != "" {
				if err := validatePrivilegedProviderPath(home, resolveConfigRefPath(home, rawVal)); err != nil {
					return fmt.Errorf("proxy[%d].%s rejected: %w", idx, dirKey, err)
				}
			}
		}
		for _, certKey := range []string{"certificate", "client-auth-cert", "ca"} {
			if rawVal, ok := p[certKey].(string); ok && strings.TrimSpace(rawVal) != "" {
				if err := validateMaybeCertOrPath(home, fmt.Sprintf("proxy[%d].%s", idx, certKey), rawVal); err != nil {
					return err
				}
			}
		}
		if pType == "ssh" {
			if rawKey, ok := p["private-key"].(string); ok && strings.TrimSpace(rawKey) != "" {
				if err := validateMaybeCertOrPath(home, fmt.Sprintf("proxy[%d].private-key", idx), rawKey); err != nil {
					return err
				}
			}
		} else if certVal, hasCert := p["certificate"].(string); hasCert && strings.TrimSpace(certVal) != "" {
			if rawKey, ok := p["private-key"].(string); ok && strings.TrimSpace(rawKey) != "" {
				if err := validateMaybeCertOrPath(home, fmt.Sprintf("proxy[%d].private-key", idx), rawKey); err != nil {
					return err
				}
			}
		}
	}
	return nil
}

func validatePrivilegedConfigScope(home string, cfg *config.Config) error {
	if !isPrivilegedProcess() || cfg == nil {
		return nil
	}
	root, err := openDataRoot(home)
	if err != nil {
		return err
	}
	_ = root.Close()

	if cfg.Controller != nil {
		if cfg.Controller.ExternalControllerUnix != "" ||
			cfg.Controller.ExternalControllerPipe != "" ||
			cfg.Controller.ExternalControllerTLS != "" ||
			cfg.Controller.ExternalDohServer != "" {
			return fmt.Errorf("privileged core forbids external-controller unix/pipe/tls/doh listeners")
		}
		if cfg.Controller.ExternalUI != "" ||
			cfg.Controller.ExternalUIURL != "" ||
			cfg.Controller.ExternalUIName != "" {
			return fmt.Errorf("privileged core forbids external-ui extraction")
		}
		if cfg.Controller.ExternalController != "" {
			log.Warnln("[PRIV-SCOPE] Disabled external-controller HTTP listener in privileged core; IPC remains active")
			cfg.Controller.ExternalController = ""
		}
	}
	if cfg.NTP != nil && cfg.NTP.WriteToSystem {
		return fmt.Errorf("privileged core forbids ntp.write-to-system")
	}
	if len(cfg.Tunnels) > 0 {
		return fmt.Errorf("privileged core forbids custom tunnels")
	}
	if cfg.General != nil && cfg.General.TuicServer.Enable {
		return fmt.Errorf("privileged core forbids tuic-server inbound")
	}
	if cfg.IPTables != nil && cfg.IPTables.Enable {
		return fmt.Errorf("privileged core forbids custom iptables rules")
	}

	for name, p := range cfg.Providers {
		if p == nil || p.VehicleType() == cp.Compatible {
			continue
		}
		if psp, ok := p.(*provider.ProxySetProvider); ok && psp.Vehicle() != nil && psp.Vehicle().Path() != "" {
			if err := validatePrivilegedProviderPath(home, psp.Vehicle().Path()); err != nil {
				return fmt.Errorf("proxy-provider %q rejected: %w", name, err)
			}
		}
	}
	for name, ruleProv := range cfg.RuleProviders {
		if ruleProv == nil || ruleProv.VehicleType() == cp.Compatible {
			continue
		}
		if rsp, ok := ruleProv.(*rp.RuleSetProvider); ok && rsp.Vehicle() != nil && rsp.Vehicle().Path() != "" {
			if err := validatePrivilegedProviderPath(home, rsp.Vehicle().Path()); err != nil {
				return fmt.Errorf("rule-provider %q rejected: %w", name, err)
			}
		}
	}
	return nil
}

func removeAppData(home, target string) error {
	rel, err := filepath.Rel(home, target)
	if err != nil || !filepath.IsLocal(rel) || rel == "." {
		return fmt.Errorf("delete path is outside application data")
	}
	first, child, nested := strings.Cut(rel, string(filepath.Separator))
	if first != "profiles" && first != "scripts" {
		return fmt.Errorf("delete path is outside profiles and scripts")
	}
	root, err := openDataRoot(home)
	if err != nil {
		return err
	}
	defer root.Close()
	if !nested {
		return root.RemoveAll(first)
	}
	info, err := root.Lstat(first)
	if os.IsNotExist(err) {
		return nil
	}
	if err != nil {
		return err
	}
	if !info.IsDir() || info.Mode()&os.ModeSymlink != 0 {
		return fmt.Errorf("data subdirectory must not be a link")
	}
	subdir, err := root.OpenRoot(first)
	if err != nil {
		return err
	}
	defer subdir.Close()
	opened, err := subdir.Stat(".")
	if err != nil {
		return err
	}
	if !os.SameFile(info, opened) {
		return fmt.Errorf("data subdirectory changed while opening")
	}
	// The opened whitelist directory, not the entire app home, is the boundary.
	return subdir.RemoveAll(child)
}
