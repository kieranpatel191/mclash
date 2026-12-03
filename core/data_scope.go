package main

import (
	"fmt"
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
		if info.Mode()&os.ModeSymlink != 0 {
			return cleanHome, "", fmt.Errorf("provider path %q traverses symlink %q", target, current)
		}
	}
	return cleanHome, rel, nil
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
	return root.ReadFile(rel)
}

func validatePrivilegedProviderPath(home, target string) error {
	_, _, err := resolveScopedRelPath(home, target)
	return err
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
