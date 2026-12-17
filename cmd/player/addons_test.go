package main

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/pluginpack"
	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

type pilot struct {
	t      *testing.T
	root   string
	layout slots.Layout
	key    ed25519.PrivateKey
	*addons
}

func newPilot(t *testing.T) *pilot {
	_, key, e := ed25519.GenerateKey(rand.Reader)
	if e != nil {
		t.Fatal(e)
	}
	old := contract
	contract = slots.Digest([]byte("test host"))
	t.Cleanup(func() { contract = old })
	p := &pilot{t: t, root: t.TempDir(), layout: slots.Layout{Engine: "0.26.0", Plugin: "1.7.0", ABI: slots.ABI}, key: key}
	p.reload()
	return p
}
func (p *pilot) reload() {
	p.addons = pluginsFor(p.root, p.layout)
	p.addons.key = p.key.Public().(ed25519.PublicKey)
}
func (p *pilot) sign(n int, extra string) []byte {
	files, err := pluginpack.Collect("../..")
	if err != nil {
		p.t.Fatal(err)
	}
	files["Adapter/Main.lua"] = fmt.Sprintf("-- revision %d %s\n", n, extra) + files["Adapter/Main.lua"]
	body, err := pluginpack.Sign(pluginpack.Bundle{Target: p.target, Revision: n, Files: files}, p.key)
	if err != nil {
		p.t.Fatal(err)
	}
	return body
}
func (p *pilot) start(want int, bad ...int) {
	p.t.Helper()
	count := 0
	ok, err := p.boot(func(data []byte, accept func() error) (bool, error) {
		count++
		n := want
		if count <= len(bad) {
			n = bad[count-1]
		}
		if n == 0 && len(data) != 0 || n != 0 && !bytes.Contains(data, []byte(fmt.Sprintf("-- revision %d ", n))) {
			p.t.Fatalf("wrong module image for %d", n)
		}
		if count <= len(bad) {
			return false, errors.New("health check failed")
		}
		return true, accept()
	})
	if !ok || err != nil || count != len(bad)+1 || p.state.Active.Number != want || p.state.Pending != nil || p.state.Testing {
		p.t.Fatalf("boot %d: attempts=%d err=%v state=%+v", want, count, err, p.state)
	}
}
func TestPluginRecoveryAndRollback(t *testing.T) {
	p := newPilot(t)
	p.start(0)
	first := p.sign(1, "")
	if p.accept(first, false) != "staged" || p.state.Active.Number != 0 {
		t.Fatal("changed a live session")
	}
	p.reload()
	p.start(1)
	if p.accept(first, false) != "same" || p.accept(p.sign(1, "changed"), false) != "conflict" {
		t.Fatal("revision reused")
	}
	second := p.sign(2, "")
	if p.accept(second, false) != "staged" {
		t.Fatal("upgrade")
	}
	p.start(2)
	third := p.sign(3, "")
	p.control("auto")
	if p.accept(third, true) != "staged" || p.accept(first, false) != "old" {
		t.Fatal("incorrect version floor")
	}
	p.reload()
	p.start(2, 3)
	if number(p.state.Previous) != 1 || p.state.Auto || p.status != "fallback" || p.accept(third, true) != "paused" {
		t.Fatal("retry loop or lost fallback")
	}
	if p.control("undo") != "restored" {
		t.Fatal("rollback")
	}
	p.start(1)
	if p.control("builtin") != "restored" {
		t.Fatal("builtin")
	}
	p.start(0)
	if p.accept(third, false) != "staged" || p.control("undo") != "paused" {
		t.Fatal("cancel")
	}
	p.start(0)
	if p.accept(third, false) != "staged" {
		t.Fatal("explicit retry")
	}
	p.start(3)
	p.control("builtin")
	p.start(3, 0)
}
func TestPluginCrashCacheAndSignature(t *testing.T) {
	p := newPilot(t)
	first := p.sign(1, "")
	damaged := bytes.Clone(first)
	damaged[len(damaged)/2] ^= 1
	if p.accept(damaged, false) != "invalid" || p.state.Pending != nil {
		t.Fatal("corrupt signature accepted")
	}
	p.target.Host = "1.8.0"
	if p.accept(first, false) != "invalid" {
		t.Fatal("accepted wrong host")
	}
	p.reload()
	p.accept(first, false)
	p.start(1)
	second := p.sign(2, "")
	p.accept(second, false)
	p.control("auto")
	p.boot(func(_ []byte, _ func() error) (bool, error) { return true, errors.New("crash before confirmation") })
	p.reload()
	if p.status != "fallback" || p.state.Pending != nil || p.state.Auto {
		t.Fatal("abandoned trial retried")
	}
	p.start(1)
	p.accept(second, false)
	p.start(2)
	writeTest(t, filepath.Join(p.addons.root, "r2.json"), "truncated")
	p.reload()
	p.start(1)
	if p.state.Highest.Number != 2 || p.accept(first, false) != "old" {
		t.Fatal("version floor lost")
	}
	writeTest(t, filepath.Join(p.addons.root, "state.json"), "invalid")
	p.reload()
	if p.status != "disabled" {
		t.Fatal("malformed metadata reset the version floor")
	}
	p.start(0)
}
func TestPluginSession(t *testing.T) {
	p := newPilot(t)
	dir := t.TempDir()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	body := p.sign(1, "")
	s := &pluginSession{addons: p.addons, dir: dir}
	s.fetch = func(_ context.Context, name string) ([]byte, string) {
		if name != "0.26.0-1.7.0.json" {
			return nil, "invalid"
		}
		return body, ""
	}
	poll := func() {
		for s.poll(ctx); s.pending != nil; s.poll(ctx) {
			select {
			case <-ctx.Done():
				t.Fatal("timeout")
			case <-time.After(time.Millisecond):
			}
		}
	}
	poll()
	if s.state.Pending != nil || s.status != "idle" {
		t.Fatal("auto must default to off")
	}
	send := func(verb string) { writeTest(t, filepath.Join(dir, "plugins-request.txt"), verb); poll() }
	send("check")
	data, _ := os.ReadFile(filepath.Join(dir, "plugins.txt"))
	if string(data) != "0 -1 1 0 staged" {
		t.Fatalf("unexpected update panel: %s", data)
	}
	send("auto")
	p.reload()
	p.start(1)
	s = &pluginSession{addons: p.addons, dir: dir}
	s.fetch = func(context.Context, string) ([]byte, string) { return nil, "network" }
	poll()
	if s.status != "network" || s.state.Active.Number != 1 {
		t.Fatal("offline handling")
	}
	// Model a failed replace (for example a Windows sharing violation).
	status := filepath.Join(dir, "plugins.txt")
	if err := os.Remove(status); err != nil {
		t.Fatal(err)
	}
	if err := os.Mkdir(status, 0700); err != nil {
		t.Fatal(err)
	}
	send("manual")
	if !s.dirty {
		t.Fatal("lost panel report")
	}
	if err := os.Remove(status); err != nil {
		t.Fatal(err)
	}
	poll()
	if s.dirty {
		t.Fatal("failed to retry panel report")
	}
	data, _ = os.ReadFile(status)
	if string(data) != "1 0 -1 0 idle" {
		t.Fatalf("stale status: %s", data)
	}
	if s.state.Auto {
		t.Fatal("manual")
	}
}
