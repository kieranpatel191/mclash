package main

import (
	"os"
	"path/filepath"
	"runtime"
	"testing"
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
}

