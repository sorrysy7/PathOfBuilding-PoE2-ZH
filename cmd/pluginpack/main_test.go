package main

import (
	"bytes"
	"crypto/ed25519"
	"encoding/hex"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

func TestKeyFiles(t *testing.T) {
	tmp := t.TempDir()
	key := filepath.Join(tmp, "private", "fixture.key")
	pin := filepath.Join(tmp, "empty.pub")
	if err := os.WriteFile(pin, nil, 0600); err != nil {
		t.Fatal(err)
	}
	if err := keygen(key, pin); err != nil {
		t.Fatal(err)
	}
	old, err := os.ReadFile(key)
	if err != nil {
		t.Fatal(err)
	}
	if fi, err := os.Stat(key); err != nil || runtime.GOOS != "windows" && fi.Mode().Perm() != 0600 {
		t.Fatal("not private")
	}
	priv, err := signingKey(key)
	if err != nil {
		t.Fatal(err)
	}
	pub, err := os.ReadFile(pin)
	if err != nil {
		t.Fatal(err)
	}
	if hex.EncodeToString(priv.Public().(ed25519.PublicKey)) != strings.TrimSpace(string(pub)) {
		t.Fatal("wrong pin")
	}
	if err := keygen(key+"2", pin); err == nil {
		t.Fatal("overwrote public key")
	}
	if err := os.WriteFile(pin, nil, 0600); err != nil {
		t.Fatal(err)
	}
	if err := keygen(key, pin); err == nil {
		t.Fatal("overwrote private key")
	}
	if got, err := os.ReadFile(key); err != nil || !bytes.Equal(got, old) {
		t.Fatal("private key changed")
	}
	if runtime.GOOS != "windows" {
		if err := os.Chmod(key, 0644); err != nil {
			t.Fatal(err)
		}
		if _, err := signingKey(key); err == nil {
			t.Fatal("accepted exposed signing key")
		}
	}
}

func TestInvalidArguments(t *testing.T) {
	for _, args := range [][]string{nil, {"sign"}, {"verify"}, {"pack", "-revision", "1"}, {"pack", "-out", "x"}, {"pack", "-revision", "-1", "-out", "x"}, {"keygen", "arg"}} {
		if err := run(args, &bytes.Buffer{}); err == nil {
			t.Fatal(args)
		}
	}
}

func TestExportNeverOverwrites(t *testing.T) {
	file := filepath.Join(t.TempDir(), "dist", "package.json")
	if err := export(file, []byte("content")); err != nil {
		t.Fatal(err)
	}
	if err := export(file, []byte("replace")); err == nil {
		t.Fatal("replaced package")
	}
	if _, err := readFile(file, 3, false); err == nil {
		t.Fatal("limit ignored")
	}
	if got, err := readFile(file, 7, false); err != nil || string(got) != "content" {
		t.Fatal(err)
	}
}
