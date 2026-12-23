package main

import (
	"crypto/sha256"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"testing"
)

func TestPrepareTargets(t *testing.T) {
	want := []string{"stats.po", "items.po", "passives.po", "skills.po", "pob.po", portable.name}
	for _, target := range []string{"windows", "mac", "both"} {
		files, err := materialsFor(target)
		if err != nil {
			t.Fatal(err)
		}
		var names []string
		for _, file := range files {
			names = append(names, file.name)
		}
		expected := want
		if target != "windows" {
			expected = append(slices.Clone(want), macDMG.name)
		}
		if !slices.Equal(names, expected) {
			t.Fatalf("%s: %v", target, names)
		}
	}
	dir := t.TempDir()
	if err := prepareSources(dir, "unknown", true); err == nil {
		t.Fatal("invalid platform accepted")
	}
	if _, err := os.Lstat(filepath.Join(dir, materialsFolder)); !os.IsNotExist(err) {
		t.Fatal("unexpected output for invalid platform", err)
	}
}

func prepareFixture(name, data string) source {
	return source{name: name, checksum: fmt.Sprintf("%x", sha256.Sum256([]byte(data))), limit: int64(len(data))}
}

func checkMaterial(t *testing.T, path, want string) {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil || string(data) != want {
		t.Fatalf("%s: got %q, %v", path, data, err)
	}
}

func TestPrepareOfflineRecovery(t *testing.T) {
	dir := t.TempDir()
	home := t.TempDir()
	for _, key := range []string{"HOME", "XDG_CACHE_HOME", "LocalAppData"} {
		t.Setenv(key, home)
	}
	dest := filepath.Join(dir, materialsFolder)
	files := []source{prepareFixture("a.po", "first"), prepareFixture("b.zip", "second")}
	for name, data := range map[string]string{"a.po": "first", "b.zip": "broken", materialsFolder + "/keep": "mine"} {
		if err := write(filepath.Join(dir, name), []byte(data), 0600); err != nil {
			t.Fatal(err)
		}
	}
	if err := stageMaterials(dir, files, true); err == nil {
		t.Fatal("accepted unverified archive")
	}
	a := filepath.Join(dest, "a.po")
	b := filepath.Join(dest, "b.zip")
	checkMaterial(t, a, "first")
	first, err := os.Lstat(a)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := os.Lstat(b); !os.IsNotExist(err) {
		t.Fatal("published invalid material", err)
	}
	if err := os.Remove(filepath.Join(dir, "a.po")); err != nil {
		t.Fatal(err)
	}
	// Simulate the installer receiving just the prepared subdirectory.
	staged, err := files[0].materialize(dir, t.TempDir(), true)
	if err != nil {
		t.Fatal(err)
	}
	checkMaterial(t, staged, "first")
	if err := write(filepath.Join(dir, "b.zip"), []byte("second"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := stageMaterials(dir, files, true); err != nil {
		t.Fatal(err)
	}
	if after, err := os.Lstat(a); err != nil || !os.SameFile(first, after) {
		t.Fatal("existing verified material was replaced", err)
	}
	checkMaterial(t, b, "second")
	if err := write(b, []byte("mine"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := stageMaterials(dir, files, true); err == nil {
		t.Fatal("accepted invalid existing material")
	}
	checkMaterial(t, b, "mine")
	checkMaterial(t, filepath.Join(dir, "b.zip"), "second")
	checkMaterial(t, filepath.Join(dest, "keep"), "mine")
	if tmp, err := filepath.Glob(filepath.Join(dir, ".pob2-prepare-*")); err != nil || len(tmp) != 0 {
		t.Fatal("staging directory left behind", tmp, err)
	}
}

func TestPrepareRefusesLinks(t *testing.T) {
	s := prepareFixture("a.zip", "valid")
	for _, kind := range []string{"directory", "file"} {
		t.Run(kind, func(t *testing.T) {
			dir, outside := t.TempDir(), t.TempDir()
			src, dest := filepath.Join(dir, s.name), filepath.Join(dir, materialsFolder)
			if err := write(src, []byte("valid"), 0600); err != nil {
				t.Fatal(err)
			}
			target := outside
			if kind == "file" {
				if err := os.Mkdir(dest, 0700); err != nil {
					t.Fatal(err)
				}
				dest, target = filepath.Join(dest, s.name), src
			}
			if err := os.Symlink(target, dest); err != nil {
				t.Skip("symlink unavailable", err)
			}
			if err := stageMaterials(dir, []source{s}, true); err == nil {
				t.Fatal("accepted symbolic link")
			}
			checkMaterial(t, src, "valid")
			if _, err := os.Lstat(filepath.Join(outside, s.name)); !os.IsNotExist(err) {
				t.Fatal("wrote outside the staging area", err)
			}
		})
	}
}

func TestPublishMaterialNoClobber(t *testing.T) {
	dir := t.TempDir()
	staged, existing := filepath.Join(dir, "staged"), filepath.Join(dir, "existing")
	if err := write(staged, []byte("valid"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := write(existing, []byte("mine"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := publishMaterial(staged, existing, prepareFixture("existing", "valid")); err == nil {
		t.Fatal("overwrote concurrent output")
	}
	checkMaterial(t, existing, "mine")
}
