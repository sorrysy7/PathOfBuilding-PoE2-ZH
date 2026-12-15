package profiles

import (
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"testing"
)

func workspace(t *testing.T) string {
	t.Helper()
	root := filepath.Join(t.TempDir(), "Isolated")
	t.Cleanup(func() {
		// Unfreeze only files created in this test, so TempDir cleanup can run.
		_ = filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
			if err != nil || d.Type()&os.ModeSymlink != 0 {
				return err
			}
			if d.IsDir() {
				return os.Chmod(path, 0700)
			}
			return os.Chmod(path, 0600)
		})
	})
	return root
}

func put(t *testing.T, root, path, content string) {
	t.Helper()
	dest := filepath.Join(root, path)
	if err := os.MkdirAll(filepath.Dir(dest), 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(dest, []byte(content), 0600); err != nil {
		t.Fatal(err)
	}
}

func expect(t *testing.T, root, path, expected string) {
	t.Helper()
	buf, err := os.ReadFile(filepath.Join(root, path))
	if err != nil || string(buf) != expected {
		t.Fatalf("%s: got %q and %v, want %q", path, buf, err, expected)
	}
}

func absent(t *testing.T, path string) {
	t.Helper()
	if _, err := os.Lstat(path); !os.IsNotExist(err) {
		t.Fatalf("unexpected file %s, err=%v", path, err)
	}
}

func backups(t *testing.T, root string, count int) []string {
	t.Helper()
	matches, err := filepath.Glob(filepath.Join(root, "Backups", "*"))
	if err != nil || len(matches) != count {
		t.Fatalf("wanted %d backups, got %v: %v", count, matches, err)
	}
	return matches
}

func TestPrepareSnapshotRestore(t *testing.T) {
	root := workspace(t)
	legacy := t.TempDir()
	const rel = "Builds/旧流派/Build A.XML"
	put(t, legacy, rel, "<initial/>")
	put(t, legacy, "Builds/ignore.txt", "irrelevant")
	put(t, legacy, "Settings.xml", "old paths and account details")
	put(t, legacy, "PoB2-language.txt", "zh-CN")
	old, err := Prepare(root, "0.26.0_zh-3", "unknown", legacy)
	if err != nil {
		t.Fatal(err)
	}
	first := backups(t, root, 1)[0]
	if !filepath.IsAbs(old) || !valid(filepath.Base(first)) {
		t.Fatal("unexpected paths", old, first)
	}
	for _, folder := range []string{first, old} {
		expect(t, folder, rel, "<initial/>")
		expect(t, folder, "PoB2-language.txt", "zh-CN")
		absent(t, filepath.Join(folder, "Builds", "ignore.txt"))
		absent(t, filepath.Join(folder, "Settings.xml"))
	}
	if info, err := os.Stat(filepath.Join(first, rel)); err != nil || info.Mode().Perm()&0222 != 0 {
		t.Fatal("snapshot is writable", err)
	}
	put(t, old, rel, "<edited/>")
	expect(t, legacy, rel, "<initial/>")
	expect(t, first, rel, "<initial/>")
	newDir, err := Prepare(root, "new", filepath.Base(old), legacy)
	if err != nil {
		t.Fatal(err)
	}
	backups(t, root, 2)
	expect(t, newDir, rel, "<edited/>")
	put(t, newDir, rel, "<current/>")
	again, err := Prepare(root, "new", "unknown", legacy)
	if err != nil || again != newDir {
		t.Fatalf("reopening existing profile: %v %s", err, again)
	}
	expect(t, newDir, rel, "<current/>")
	expect(t, old, rel, "<edited/>")
	backups(t, root, 2)
	manual, err := Snapshot(root, "new")
	if err != nil {
		t.Fatal(err)
	}
	backups(t, root, 3)
	put(t, newDir, rel, "<later/>")
	if _, err = Restore(root, "new", filepath.Base(manual)); err == nil {
		t.Fatal("restore allowed an existing profile to be overwritten")
	}
	restored, err := Restore(root, "restored", filepath.Base(manual))
	if err != nil {
		t.Fatal(err)
	}
	expect(t, restored, rel, "<current/>")
	put(t, restored, rel, "<recovered/>")
	expect(t, newDir, rel, "<later/>")
	expect(t, manual, rel, "<current/>")
}

func TestEmptyAndInvalid(t *testing.T) {
	root := workspace(t)
	for _, id := range []string{"", "..", "../escape", "C:/abs", "A..\\b", "LPT1.txt", "a.", ".a", "a b", "CON", "A/B"} {
		if _, err := Prepare(root, id, "", ""); err == nil {
			t.Fatalf("allowed dangerous id %q", id)
		}
		if _, err := Restore(root, "new", id); err == nil {
			t.Fatalf("allowed dangerous snapshot id %q", id)
		}
	}
	if _, err := Prepare(root, "safe", "../outside", ""); err == nil {
		t.Fatal("accepted invalid previous id")
	}
	if _, err := Snapshot(root, "missing"); err == nil {
		t.Fatal("missing profile was backed up")
	}
	dst, err := Prepare(root, "empty", "", filepath.Join(root, "missing"))
	if err != nil {
		t.Fatal(err)
	}
	backups(t, root, 0)
	if info, err := os.Stat(filepath.Join(dst, "Builds")); err != nil || !info.IsDir() {
		t.Fatal("missing Builds", err)
	}
	if _, err := Prepare(root, "clone", "empty", ""); err != nil {
		t.Fatal(err)
	}
	backups(t, root, 1)
}

func TestRefuseDamagedBackup(t *testing.T) {
	root := workspace(t)
	old := filepath.Join(root, "Profiles", "old")
	put(t, old, "Builds/a.xml", "old")
	snap, err := Snapshot(root, "old")
	if err != nil {
		t.Fatal(err)
	}
	if err := os.Chmod(filepath.Join(snap, "Builds", "a.xml"), 0600); err != nil {
		t.Fatal(err)
	}
	put(t, snap, "Builds/a.xml", "damaged")
	if _, err := Restore(root, "restore", filepath.Base(snap)); err == nil {
		t.Fatal("accepted a damaged backup")
	}
	absent(t, filepath.Join(root, "Profiles", "restore"))
	expect(t, old, "Builds/a.xml", "old")
	if entries, err := os.ReadDir(filepath.Join(root, "Profiles")); err != nil || len(entries) != 1 {
		t.Fatal("partial target or staging directories", entries, err)
	}
}

func TestRefuseLinks(t *testing.T) {
	for _, test := range []string{"profile", "builds", "file", "target", "hardlink"} {
		t.Run(test, func(t *testing.T) {
			root := workspace(t)
			external := t.TempDir()
			put(t, external, "external.xml", "<external/>")
			legacy := t.TempDir()
			link := filepath.Join(legacy, "Builds", "a.xml")
			outside := filepath.Join(external, "external.xml")
			switch test {
			case "profile":
				legacy = filepath.Join(legacy, "linked")
				link, outside = legacy, external
			case "builds":
				link, outside = filepath.Dir(link), external
			case "target":
				link, outside = filepath.Join(root, "Profiles"), external
			}
			if err := os.MkdirAll(filepath.Dir(link), 0700); err != nil {
				t.Fatal(err)
			}
			if test == "hardlink" {
				if err := os.Link(outside, link); err != nil {
					t.Fatal(err)
				}
			} else if err := os.Symlink(outside, link); err != nil {
				if runtime.GOOS == "windows" {
					t.Skip("symlink creation not permitted", err)
				}
				t.Fatal(err)
			}
			if _, err := Prepare(root, "next", "", legacy); err == nil {
				t.Fatal("accepted link")
			}
			expect(t, external, "external.xml", "<external/>")
			absent(t, filepath.Join(external, "next"))
			absent(t, filepath.Join(root, "Profiles", "next"))
			if test != "target" {
				backups(t, root, 0)
			}
		})
	}
}
