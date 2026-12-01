package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestDeleteConfinedToDataSubdirectories(t *testing.T) {
	home := t.TempDir()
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
	home, outside := t.TempDir(), t.TempDir()
	marker := filepath.Join(outside, "marker")
	if err := os.WriteFile(marker, []byte("keep"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(outside, filepath.Join(home, "profiles")); err != nil {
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
	home := t.TempDir()
	marker := filepath.Join(home, "database.sqlite")
	if err := os.WriteFile(marker, []byte("keep"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(".", filepath.Join(home, "profiles")); err != nil {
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
