package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"github.com/metacubex/mihomo/adapter/provider"
	"github.com/metacubex/mihomo/config"
	cp "github.com/metacubex/mihomo/constant/provider"
	rp "github.com/metacubex/mihomo/rules/provider"
)

func validatePrivilegedProviderPath(home, target string) error {
	cleanHome := filepath.Clean(home)
	cleanTarget := filepath.Clean(target)
	rel, err := filepath.Rel(cleanHome, cleanTarget)
	if err != nil || !filepath.IsLocal(rel) {
		return fmt.Errorf("provider path %q escapes data root %q", target, cleanHome)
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
			return lerr
		}
		if info.Mode()&os.ModeSymlink != 0 {
			return fmt.Errorf("provider path %q traverses symlink %q", target, current)
		}
	}
	return nil
}

func validatePrivilegedConfigScope(home string, cfg *config.Config) error {
	if !isPrivilegedProcess() || cfg == nil {
		return nil
	}
	if err := validateHomeDirectory(home); err != nil {
		return err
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
