package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"runtime"
	"strings"
	"testing"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

func testStore(t *testing.T) string {
	root := t.TempDir()
	t.Cleanup(func() {
		_ = filepath.Walk(root, func(path string, info os.FileInfo, e error) error {
			if e == nil {
				return os.Chmod(path, 0700)
			}
			return e
		})
	})
	return root
}
func writeTest(t *testing.T, path, data string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(data), 0700); err != nil {
		t.Fatal(err)
	}
}
func release(t *testing.T, store, engine, plugin string) player {
	t.Helper()
	d := t.TempDir()
	root := filepath.Join(d, "Core", engine)
	for _, k := range []string{"Launch.lua", "Modules/Main.lua", "manifest.xml", "Data/Gems.lua"} {
		writeTest(t, filepath.Join(root, k), k+engine)
	}
	for _, k := range []string{"Adapter/Main.lua", "Adapter/Classes.lua", "Bootstrap.lua", "ZhCN/Dict.lua", "ZhCN/zh.lua"} {
		writeTest(t, filepath.Join(d, "Plugins", plugin, k), k+plugin)
	}
	spec := slots.Spec{Plugin: plugin, Status: "stable", Channel: engine + "-zh.3", SHA256: slots.Digest([]byte(engine)), Files: map[string]string{}}
	for _, k := range []string{"Launch.lua", "Modules/Main.lua"} {
		spec.Files[k] = slots.Digest([]byte(k + engine))
	}
	cfg, _ := json.Marshal(slots.Table{Schema: 1, Stable: engine, Versions: map[string]slots.Spec{engine: spec}})
	contract = slots.Digest(cfg)
	writeTest(t, filepath.Join(d, "compatibility.json"), string(cfg))
	if e := slots.Build(d, engine, spec, ""); e != nil {
		t.Fatal(e)
	}
	return player{root: store, source: d, bin: d}
}
func TestSlotsIsolateAndRejectChangedFiles(t *testing.T) {
	p := release(t, testStore(t), "0.26.0", "1.0.0")
	l, id, e := p.installed()
	if e != nil {
		t.Fatal(e)
	}
	s := p.choose(l, id)
	_, profile, e := p.prepare(s, l, id)
	if e != nil {
		t.Fatal(e)
	}
	orig := filepath.Join(p.source, "Core", l.Engine, "Launch.lua")
	copy := filepath.Join(slots.Dir(p.root, id), "OriginalLaunch.lua")
	writeTest(t, copy, "bad data")
	if _, e := slots.Verify(p.root, id); e == nil {
		t.Fatal("damaged runtime accepted")
	}
	if b, _ := os.ReadFile(orig); string(b) != "Launch.lua0.26.0" {
		t.Fatal("original changed")
	}
	if _, _, e := p.prepare(s, l, id); e != nil {
		t.Fatal(e)
	}
	if _, e := slots.Verify(p.root, id); e != nil {
		t.Fatal(e)
	}
	if e := p.promote(s, id); e != nil {
		t.Fatal(e)
	}
	writeTest(t, filepath.Join(profile, "Builds", "x.xml"), "old")
	if _, e := p.action("backup"); e != nil {
		t.Fatal(e)
	}
	writeTest(t, filepath.Join(profile, "Builds", "x.xml"), "new")
	if _, e := p.action("restore"); e != nil {
		t.Fatal(e)
	}
	if p.state.Active != s || p.state.Next.Profile == s.Profile {
		t.Fatal("changed current profile")
	}
	if b, _ := os.ReadFile(filepath.Join(p.root, "Profiles", p.state.Next.Profile, "Builds", "x.xml")); string(b) != "old" {
		t.Fatal("restore failed")
	}
	if b, _ := os.ReadFile(filepath.Join(profile, "Builds", "x.xml")); string(b) != "new" {
		t.Fatal("original build lost")
	}
	if _, e := p.action("rollback"); e == nil {
		t.Fatal("overwrote pending selection")
	}
}
func TestUpgradeFailureThenRollback(t *testing.T) {
	if runtime.GOOS != "darwin" {
		t.Skip("uses a local test stub for Mac Engine")
	}
	root := testStore(t)
	// This stand-in only writes a readiness marker. Version 2 fails before
	// the main window has initialized. No game, network or shell input.
	engineStub := "#!/bin/sh\nif [ \"$POB2_PLUGIN\" = 2.0.0 ]; then exit 17; fi\nprintf ready > \"$POB2_SESSION/ready\"\n"
	boot := func(p *player) {
		writeTest(t, filepath.Join(p.bin, "Engine"), engineStub)
		if e := p.run(); e != nil {
			t.Fatal(e)
		}
	}
	a := release(t, root, "0.26.0", "1.0.0")
	boot(&a)
	old := a.state.Active
	writeTest(t, filepath.Join(root, "Profiles", old.Profile, "Builds", "one.xml"), "baseline")
	b := release(t, root, "0.27.0", "2.0.0")
	boot(&b)
	if b.state.Active != old {
		t.Fatal("failed version was promoted")
	}
	c := release(t, root, "0.27.0", "2.0.1")
	writeTest(t, filepath.Join(c.source, "Core", "0.27.0", "Modules", "Main.lua"), "mismatch")
	boot(&c)
	if c.state.Active != old {
		t.Fatal("tampered candidate was promoted")
	}
	d := release(t, root, "0.27.0", "2.0.2")
	boot(&d)
	next := d.state.Active
	if d.state.Previous != old || next.Slot == old.Slot {
		t.Fatal("candidate did not promote")
	}
	if b, _ := os.ReadFile(filepath.Join(root, "Profiles", next.Profile, "Builds", "one.xml")); string(b) != "baseline" {
		t.Fatal("build not copied")
	}
	writeTest(t, filepath.Join(root, "Profiles", next.Profile, "Builds", "one.xml"), "changed")
	if msg, e := d.action("rollback"); msg != "rolling-back" || e != nil {
		t.Fatal(msg, e)
	}
	boot(&d)
	if d.state.Active != old || d.state.Previous != next || d.state.Next.Slot != "" {
		t.Fatal("rollback failed")
	}
	boot(&d)
	if d.state.Active != old {
		t.Fatal("rollback did not persist")
	}
	if b, _ := os.ReadFile(filepath.Join(root, "Profiles", old.Profile, "Builds", "one.xml")); string(b) != "baseline" {
		t.Fatal("saved build changed")
	}
}

func TestBusyStoreCancelAndRetry(t *testing.T) {
	root := testStore(t)
	old := release(t, root, "0.26.0", "1.2.1")
	layout, id, err := old.installed()
	if err != nil {
		t.Fatal(err)
	}
	sel := old.choose(layout, id)
	if _, _, err = old.prepare(sel, layout, id); err != nil {
		t.Fatal(err)
	}
	if err = old.promote(sel, id); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(root, "session.lock")
	held, err := lockStore(path)
	if err != nil {
		t.Fatal(err)
	}
	defer held.Close()

	next := release(t, root, "0.26.0", "1.3.0")
	lock, err := next.acquireLock(func(msg string) (bool, error) {
		for _, part := range []string{"1.2.1", "1.3.0", "保存构筑", "完全退出"} {
			if !strings.Contains(msg, part) {
				t.Fatalf("missing %q in %q", part, msg)
			}
		}
		return false, nil
	})
	if err != nil || lock != nil || !reflect.DeepEqual(next.state, state{}) {
		t.Fatal("cancel should leave the new launcher idle", err)
	}
	after := player{root: root}
	if err = after.load(); err != nil || !reflect.DeepEqual(after.state, old.state) {
		t.Fatal("cancel changed the saved selection", err)
	}

	attempts := 0
	lock, err = next.acquireLock(func(string) (bool, error) {
		attempts++
		if attempts == 2 {
			if e := held.Close(); e != nil {
				t.Fatal(e)
			}
		}
		return attempts <= 2, nil
	})
	if err != nil || lock == nil || attempts != 2 {
		t.Fatal("retry should acquire the lock only after exit", attempts, err)
	}
	lock.Close()
}

func TestStoreAccessErrorDoesNotPromptRetry(t *testing.T) {
	p := player{root: t.TempDir()}
	if err := os.Mkdir(filepath.Join(p.root, "session.lock"), 0700); err != nil {
		t.Fatal(err)
	}
	_, err := p.acquireLock(func(string) (bool, error) {
		t.Fatal("store access error reported as a running instance")
		return false, nil
	})
	if err == nil || !strings.Contains(err.Error(), "读写权限") {
		t.Fatal(err)
	}
}

func TestClientPatchKeepsHostAndRollback(t *testing.T) {
	if runtime.GOOS != "darwin" {
		t.Skip("uses a local test stub for Mac Engine")
	}
	store := testStore(t)
	p := release(t, store, "0.26.0", "1.7.0")
	boot := func(want string) {
		t.Helper()
		writeTest(t, filepath.Join(p.bin, "Engine"), "#!/bin/sh\nprintf '%s' \"$POB2_PLUGIN\" > \"$POB2_PROFILE/version.txt\"\nprintf ready > \"$POB2_SESSION/ready\"\n")
		if err := p.run(); err != nil {
			t.Fatal(err)
		}
		b, err := os.ReadFile(filepath.Join(store, "Profiles", p.state.Active.Profile, "version.txt"))
		if err != nil || string(b) != want {
			t.Fatalf("client label %q, want %s, %v", b, want, err)
		}
	}
	boot("1.7.0")
	old := p.state.Active
	cfg, err := os.ReadFile(filepath.Join(p.source, "compatibility.json"))
	if err != nil {
		t.Fatal(err)
	}
	engine, spec, err := slots.Parse(cfg)
	if err != nil {
		t.Fatal(err)
	}
	if err := slots.Build(p.source, engine, spec, slots.ClientVersion); err != nil {
		t.Fatal(err)
	}
	l, _, err := p.installed()
	if err != nil {
		t.Fatal(err)
	}
	if pluginsFor(store, l).target.Host != "1.7.0" || l.Channel != "0.26.0-zh.3" {
		t.Fatal("patch changed plugin or word channel")
	}
	if msg := p.lockMessage(); !strings.Contains(msg, "1.7.0") || !strings.Contains(msg, slots.ClientVersion) {
		t.Fatal(msg)
	}
	boot(slots.ClientVersion)
	if p.state.Previous != old || p.state.Active.Profile == old.Profile {
		t.Fatal("patch lost the previous profile")
	}
	if _, err := p.action("rollback"); err != nil {
		t.Fatal(err)
	}
	boot("1.7.0")
	if p.state.Active != old {
		t.Fatal("could not roll back to the old host")
	}
}
