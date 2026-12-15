package main

import (
	"archive/zip"
	"bytes"
	"crypto/sha256"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestNoOverwrite(t *testing.T) {
	for _, mac := range []bool{true, false} {
		d := t.TempDir()
		target := "PoB2-ZH"
		if mac {
			target += ".app"
		}
		test := filepath.Join(d, target, "original")
		if e := write(test, []byte("keep"), 0600); e != nil {
			t.Fatal(e)
		}
		if e := install(d, mac, true); e == nil || !strings.Contains(e.Error(), "目标已存在") {
			t.Fatal(e)
		}
		b, e := os.ReadFile(test)
		if e != nil || string(b) != "keep" {
			t.Fatal(e)
		}
	}
}
func TestHash(t *testing.T) {
	d := t.TempDir()
	for i, payload := range []string{"PoB", "arbitrary", "PoB!"} {
		tmp := t.TempDir()
		if err := os.WriteFile(filepath.Join(d, "test"), []byte(payload), 0600); err != nil {
			t.Fatal(err)
		}
		s := source{"test", "", fmt.Sprintf("%x", sha256.Sum256([]byte("PoB"))), 3}
		if _, err := s.materialize(d, tmp, true); (err == nil) != (i == 0) {
			t.Fatal("wrong hash or size handling", i)
		}
	}
}
func TestRejectUnsafePath(t *testing.T) {
	for _, name := range []string{"../outside", "/absolute", "C:/outside", "a\\..\\outside"} {
		dir := t.TempDir()
		z := filepath.Join(dir, "bad.zip")
		h, e := os.Create(z)
		if e != nil {
			t.Fatal(e)
		}
		w := zip.NewWriter(h)
		if _, e = w.Create(name); e != nil {
			t.Fatal(e)
		}
		if e = w.Close(); e != nil {
			t.Fatal(e)
		}
		if e = h.Close(); e != nil {
			t.Fatal(e)
		}
		if e = unzip(z, filepath.Join(dir, "inner"), ""); e == nil {
			t.Fatal("unsafe path accepted", name)
		}
	}
}
func TestDictionaryInput(t *testing.T) {
	c, e := loadConverter()
	if e != nil {
		t.Fatal(e)
	}
	if got := c.convert("閃電傷害與護甲"); got != "闪电伤害与护甲" {
		t.Fatal(got)
	}
	var b bytes.Buffer
	appendTable(&b, "dict", map[string]string{"A": "中\n\"文\""})
	if !strings.Contains(b.String(), `t["A"]="中\010\"文\""`) {
		t.Fatal(b.String())
	}
	if validStat("increased damage", "减少伤害") {
		t.Fatal("inverted stat")
	}
}
func TestLocalPortable(t *testing.T) {
	// Integration test uses only verified originals, in a fresh output directory.
	d := os.Getenv("POB_TEST_ORIGINALS")
	if d == "" {
		t.Skip("set POB_TEST_ORIGINALS for offline Windows staging")
	}
	if e := install(d, false, true); e != nil {
		t.Fatal(e)
	}
	root := filepath.Join(d, "PoB2-ZH")
	for _, name := range []string{"Path of Building-PoE2.exe", "ZhCN/Dict.lua", "ZhCN/Render.lua", "LICENSE.md", "Data/QueryMods.lua"} {
		if _, e := os.Stat(filepath.Join(root, name)); e != nil {
			t.Fatal(e)
		}
	}
}
