package main

import (
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

func expectDownloadLockFailure(t *testing.T, path string) {
	t.Helper()
	if f, err := lockDownload(path); err == nil {
		f.Close()
		t.Fatalf("unexpected lock on %q", path)
	}
}

func TestLockDownloadExclusiveAndResumable(t *testing.T) {
	path := filepath.Join(t.TempDir(), "archive.part")
	f, err := lockDownload(path)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := f.WriteString("partial"); err != nil {
		f.Close()
		t.Fatal(err)
	}
	expectDownloadLockFailure(t, path)
	if err := f.Close(); err != nil {
		t.Fatal(err)
	}
	reopened, err := lockDownload(path)
	if err != nil {
		t.Fatal(err)
	}
	defer reopened.Close()
	if data, err := io.ReadAll(reopened); err != nil || string(data) != "partial" {
		t.Fatalf("resume read %q, err %v", data, err)
	}
	if _, err := reopened.WriteString(" continuation"); err != nil {
		t.Fatal(err)
	}
}

func TestLockDownloadReleasedAfterExit(t *testing.T) {
	const key = "POB_TEST_DOWNLOAD_LOCK_CHILD"
	if path := os.Getenv(key); path != "" {
		f, err := lockDownload(path)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := f.WriteString("unfinished"); err != nil {
			t.Fatal(err)
		}
		os.Exit(0) // Deliberately skip Close, as in a terminated installer.
	}
	path := filepath.Join(t.TempDir(), "archive.lock")
	cmd := exec.Command(os.Args[0], "-test.run=^TestLockDownloadReleasedAfterExit$")
	cmd.Env = append(os.Environ(), key+"="+path)
	if output, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("child: %v, %s", err, output)
	}
	f, err := lockDownload(path)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	if data, err := io.ReadAll(f); err != nil || string(data) != "unfinished" {
		t.Fatalf("after process exit read %q, err %v", data, err)
	}
}

func TestLockDownloadRejectsLinksAndDirectories(t *testing.T) {
	dir := t.TempDir()
	expectDownloadLockFailure(t, dir)
	expectDownloadLockFailure(t, os.DevNull)
	target := filepath.Join(dir, "original")
	if err := os.WriteFile(target, []byte("keep"), 0600); err != nil {
		t.Fatal(err)
	}
	t.Run("symlink", func(t *testing.T) {
		link := filepath.Join(dir, "symlink.part")
		if err := os.Symlink(target, link); err != nil {
			t.Skipf("symlinks unavailable: %v", err)
		}
		expectDownloadLockFailure(t, link)
		missing := filepath.Join(dir, "missing")
		dangling := filepath.Join(dir, "dangling.part")
		if err := os.Symlink(missing, dangling); err != nil {
			t.Fatal(err)
		}
		expectDownloadLockFailure(t, dangling)
		if _, err := os.Lstat(missing); !os.IsNotExist(err) {
			t.Fatal("opening a dangling link created its target")
		}
	})
	t.Run("hardlink", func(t *testing.T) {
		link := filepath.Join(dir, "hardlink.part")
		if err := os.Link(target, link); err != nil {
			t.Skipf("hard links unavailable: %v", err)
		}
		expectDownloadLockFailure(t, link)
		expectDownloadLockFailure(t, target)
	})
	if data, err := os.ReadFile(target); err != nil || string(data) != "keep" {
		t.Fatalf("target changed: %q, err %v", data, err)
	}
}
