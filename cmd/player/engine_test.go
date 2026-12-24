package main

import (
	"context"
	"crypto/ed25519"
	"io"
	"os"
	"path/filepath"
	"runtime"
	"testing"
	"time"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/enginepack"
	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

func engineCommand(t *testing.T, p *player, e *engineSession, command, status string) {
	t.Helper()
	writeTest(t, filepath.Join(e.dir, "engine-request.txt"), command)
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	e.poll(ctx, p, nil)
	for e.pending != nil {
		if ctx.Err() != nil {
			t.Fatal(command, "timeout")
		}
		time.Sleep(20 * time.Millisecond)
		e.poll(ctx, p, nil)
	}
	if e.status != status {
		t.Fatalf("%s returned %s, expected %s", command, e.status, status)
	}
}

func TestEngineCancelRacingCompletion(t *testing.T) {
	p := release(t, testStore(t), "0.26.0", "1.7.0")
	if err := p.runTestPrepare(); err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	e := engineSession{feed: p.engineFeed(), dir: dir, from: "0.26.0", pending: make(chan engineResult, 1), cancel: func() {}, status: "verifying"}
	e.data = engineResult{b: &enginepack.Bundle{From: e.from, Layout: slots.Digest([]byte("trial"))}}
	e.pending <- engineResult{}
	engineCommand(t, &p, &e, "cancel", "canceled")
	if p.state.EngineTrial != nil || p.state.Next.Slot != "" {
		t.Fatal("canceled engine will still activate")
	}
}
func (p *player) runTestPrepare() error {
	l, id, err := p.installed()
	if err != nil {
		return err
	}
	s := p.choose(l, id)
	if _, _, err = p.prepare(s, l, id); err != nil {
		return err
	}
	return p.promote(s, id)
}

// Optional real-archive integration. This uses neither the project's signing
// key nor the user's store. The Engine stub only models startup signals.
func TestEngineArchiveUpgrade(t *testing.T) {
	source, archive := os.Getenv("POB_TEST_ENGINE_RESOURCES"), os.Getenv("POB_TEST_ENGINE_ZIP")
	if runtime.GOOS != "darwin" || source == "" || archive == "" {
		t.Skip("Mac app resources and Portable.zip required")
	}
	p := release(t, testStore(t), "0.26.0", "1.7.0")
	must := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	must(p.runTestPrepare())
	orig := p.state.Active
	file := func(s selection) string { return filepath.Join(p.root, "Profiles", s.Profile, "Builds", "test.xml") }
	writeTest(t, file(orig), "before")
	writeTest(t, filepath.Join(p.root, "Profiles", orig.Profile, "Settings.xml"), "private")
	_, err := p.action("backup")
	must(err)
	manual := p.state.Backup
	pub, key, err := ed25519.GenerateKey(nil)
	must(err)
	feed := p.engineFeed()
	feed.Key = pub
	feed.Assets = os.Getenv("POB_TEST_OLD_RESOURCES")
	if feed.Assets == "" {
		feed.Assets = source
	}
	in, err := os.Open(archive)
	must(err)
	defer in.Close()
	info, err := in.Stat()
	must(err)
	b, err := enginepack.Collect(source, "0.26.0", feed.Platform, info.Size())
	must(err)
	raw, err := enginepack.Sign(b, key)
	must(err)
	inbox := filepath.Join(p.root, "EngineUpdates", "Inbox")
	writeTest(t, filepath.Join(inbox, enginepack.Name(b.From, feed.Platform)), string(raw))
	out, err := os.Create(filepath.Join(inbox, enginepack.Archive))
	must(err)
	_, err = io.Copy(out, in)
	must(err)
	must(out.Close())
	e := engineSession{feed: feed, dir: t.TempDir(), from: b.From, status: "idle"}
	defer e.close()
	stage := func() {
		engineCommand(t, &p, &e, "check", "available")
		engineCommand(t, &p, &e, "install", "staged")
		if p.state.EngineTrial == nil || p.state.Next.Slot != "" || p.state.Active != orig || p.state.Backup != manual {
			t.Fatal("trial leaked into current session or manual restore")
		}
		if p.choose(slots.Layout{}, slots.Digest([]byte("different app"))).Slot == b.Layout {
			t.Fatal("trial leaked to another launcher")
		}
	}
	stage()
	if _, err = p.action("restore"); err == nil {
		t.Fatal("restore allowed during trial")
	}
	engineCommand(t, &p, &e, "discard", "canceled")
	stage()
	t.Logf("staged %s -> %s (%d bytes adapter), verified %s", b.From, e.target, len(raw), b.Layout)
	exe := filepath.Join(p.bin, "Engine")
	ready := "printf ready > \"$POB2_SESSION/ready\"\n"
	writeTest(t, exe, "#!/bin/sh\nif [ \"$POB2_MANAGED_ENGINE\" = 1 ]; then printf failed > \"$POB2_SESSION/failed\"; exit 17; fi\n[ \"$POB2_FALLBACK/$POB2_ADDONS\" = true/1 ] || exit 23\n"+ready)
	must(p.runWithFeed(feed))
	if p.state.Active != orig || p.state.EngineTrial != nil {
		t.Fatal("failed boot stuck")
	}
	t.Log("failed launch returned to old engine and its plugin channel")
	stage()
	writeTest(t, file(orig), "final save")
	writeTest(t, exe, "#!/bin/sh\n"+ready)
	must(p.runWithFeed(feed))
	trial := p.state.Active
	if trial.Slot != b.Layout || p.state.Previous != orig || p.state.EngineTrial != nil {
		t.Fatal("no promotion")
	}
	data, err := os.ReadFile(file(trial))
	must(err)
	if string(data) != "final save" {
		t.Fatal("last save lost")
	}
	if _, err = os.Stat(filepath.Join(p.root, "Profiles", trial.Profile, "Settings.xml")); !os.IsNotExist(err) {
		t.Fatal("private settings copied")
	}
	writeTest(t, file(trial), "new")
	_, err = p.action("rollback")
	must(err)
	must(p.runWithFeed(feed))
	if p.state.Active != orig || p.state.Previous != trial {
		t.Fatal("rollback failed")
	}
	data, err = os.ReadFile(file(orig))
	must(err)
	if string(data) != "final save" {
		t.Fatal("rollback damaged original")
	}
	_, err = p.action("rollback")
	must(err)
	writeTest(t, feed.Receipt(b.Layout), "invalid")
	must(p.runWithFeed(feed))
	if p.state.Active != orig || p.state.Next.Slot != "" {
		t.Fatal("invalid receipt activated")
	}
	t.Log("last save, isolated upgrade, rollback and rejection of tampered receipt passed")
}
