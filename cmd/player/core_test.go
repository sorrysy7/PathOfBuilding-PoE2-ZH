package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

func manifest(v string) string {
	return "<?xml version='1.0' encoding='utf-8'?>\r\n<PoBVersion>\n<Version number=\"" + v + "\" platform=\"win32\" branch=\"master\" />\n</PoBVersion>\n"
}

// A Core update must be visible without changing the actual runtime or
// granting an unreviewed engine permission to launch.
func TestProbeChangedCoreWithExistingRuntime(t *testing.T) {
	p := release(t, testStore(t), "0.26.0", "1.7.0")
	name := filepath.Join(p.source, "Core", "0.26.0", "manifest.xml")
	writeTest(t, name, manifest("0.26.0"))
	raw, err := os.ReadFile(filepath.Join(p.source, "compatibility.json"))
	if err != nil {
		t.Fatal(err)
	}
	version, spec, err := slots.Parse(raw)
	if err != nil {
		t.Fatal(err)
	}
	if err = slots.Build(p.source, version, spec, ""); err != nil {
		t.Fatal(err)
	}
	l, id, err := p.installed()
	if err != nil {
		t.Fatal(err)
	}
	original := p.choose(l, id)
	if _, _, err = p.prepare(original, l, id); err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	want := func(text string) {
		t.Helper()
		raw, err := os.ReadFile(filepath.Join(dir, "core.txt"))
		if err != nil || string(raw) != text+"\n" {
			t.Fatalf("wanted %q, got %q (%v)", text, raw, err)
		}
	}
	if err = p.reportCore(dir, l); err != nil {
		t.Fatal(err)
	}
	want("same 0.26.0 0.26.0 -")
	writeTest(t, name, manifest("0.27.0"))
	p.pollCore(dir, l)
	want("same 0.26.0 0.26.0 -")
	request := filepath.Join(dir, "core-request.txt")
	writeTest(t, request, "probe")
	p.pollCore(dir, l)
	if _, err := os.Stat(request); !os.IsNotExist(err) {
		t.Fatal("not acknowledged")
	}
	want("different 0.26.0 0.27.0 -")
	cached, _, err := p.prepare(original, l, id)
	if err != nil || cached.Engine != "0.26.0" {
		t.Fatal("running version changed", err)
	}
	if err = slots.Stage(p.source, testStore(t), l, id); err == nil {
		t.Fatal("unapproved Core accepted")
	}
	if raw, err = os.ReadFile(name); err != nil || string(raw) != manifest("0.27.0") {
		t.Fatal("installation modified")
	}
	writeTest(t, filepath.Join(p.source, "Core", "0.28.0", "manifest.xml"), manifest("0.28.0"))
	writeTest(t, request, "probe")
	p.pollCore(dir, l)
	want("different 0.26.0 0.27.0 0.28.0")
}

func TestCoreManifestIsAdvisory(t *testing.T) {
	root := t.TempDir()
	base := filepath.Join(root, "Core")
	path := filepath.Join(base, "0.26.0", "manifest.xml")
	layout := slots.Layout{Engine: "0.26.0", Files: map[string]string{"manifest.xml": slots.Digest([]byte(manifest("0.26.0")))}}
	if slots.InspectCore(root, layout).Status != "missing" {
		t.Fatal("missing manifest")
	}
	for _, bad := range []string{"", manifest("next"), manifest("0.27.0\ninjected"), "<PoBVersion><Version number='0.26.0'/><Version number='0.27.0'/></PoBVersion>", strings.Repeat(" ", 4<<20) + manifest("0.26.0")} {
		writeTest(t, path, bad)
		got := slots.InspectCore(root, layout)
		if got.Status != "invalid" || got.Found != "" {
			t.Fatalf("accepted malformed data %v", got)
		}
	}
	writeTest(t, path, manifest("0.26.0")+"\n")
	writeTest(t, filepath.Join(base, "v0.9.0", "manifest.xml"), manifest("0.9.0"))
	writeTest(t, filepath.Join(base, "manifest.xml"), manifest("0.27.0"))
	writeTest(t, filepath.Join(base, "backup", "manifest.xml"), manifest("1.0.0"))
	got := slots.InspectCore(root, layout)
	if got.Status != "changed" || got.Other != "0.27.0" {
		t.Fatal(got)
	}
	if slots.InspectCore(root, slots.Layout{Engine: "../1.0.0"}).Status != "unknown" {
		t.Fatal("invalid layout")
	}
}
