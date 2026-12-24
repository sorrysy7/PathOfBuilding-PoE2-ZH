package main

import (
	"context"
	"errors"
	"fmt"
	"maps"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync/atomic"
	"time"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/enginepack"
	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/pluginpack"
	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/profiles"
)

func (p *player) engineFeed() enginepack.Feed {
	feed := enginepack.Feed{Store: p.root, Source: p.source, Platform: runtime.GOOS + "-" + runtime.GOARCH, Key: pluginpack.PublicKey()}
	if runtime.GOOS == "darwin" {
		// This launcher reuses the installed Mac font assets on every engine.
		feed.Fonts = "a3e3b991992f5aa1abba0c58841ab401b1ec59182439c429692622102fee8c9a"
	}
	return feed
}

// An older launcher may have rewritten state.json without the new fields.
func (p *player) managed(s selection) bool {
	if p.state.Engines[s.Slot] || strings.HasPrefix(s.Profile, "engine-") {
		return true
	}
	_, err := os.Lstat(p.engineFeed().Receipt(s.Slot))
	return !os.IsNotExist(err)
}

type engineResult struct {
	b   *enginepack.Bundle
	raw []byte
	err error
}
type progress struct {
	status  string
	percent int
}
type engineSession struct {
	feed                            enginepack.Feed
	from, dir, status, target, last string
	data                            engineResult
	pending                         chan engineResult
	cancel                          context.CancelFunc
	progress                        atomic.Pointer[progress]
}

func (e *engineSession) report() {
	pct := 0
	status := e.status
	if e.pending != nil {
		if current := e.progress.Load(); current != nil {
			status, pct = current.status, current.percent
		}
	}
	target := e.target
	if target == "" {
		target = "-"
	}
	line := fmt.Sprintf("%s %s %d\n", status, target, pct)
	if e.last != line && replace(e.dir, "engine.txt", []byte(line)) == nil {
		e.last = line
	}
}
func (e *engineSession) start(ctx context.Context, install bool) {
	ctx, e.cancel = context.WithCancel(ctx)
	ch := make(chan engineResult, 1)
	e.pending = ch
	e.progress.Store(nil)
	if !install {
		e.status = "checking"
		e.target = ""
		e.data = engineResult{}
		go func() { b, raw, err := e.feed.Check(ctx, e.from); ch <- engineResult{b, raw, err} }()
		return
	}
	e.status = "verifying"
	b := e.data.b
	go func() {
		err := e.feed.Prepare(ctx, b, func(s string, n int) {
			if n >= 0 && n <= 100 {
				e.progress.Store(&progress{s, n})
			}
		})
		if ctx.Err() != nil {
			err = ctx.Err()
		}
		ch <- engineResult{err: err}
	}()
}
func (e *engineSession) close() {
	if e.pending != nil {
		e.cancel()
		<-e.pending
	}
}

// Finalize on the player loop, never from the download goroutine. Profile
// migration happens on next boot so a final Save after downloading is kept.
func (e *engineSession) stage(p *player) error {
	b := e.data.b
	if b == nil || b.From != e.from || p.state.Next.Slot != "" || p.state.EngineTrial != nil {
		return enginepack.ErrInvalid
	}
	receipt := e.feed.Receipt(b.Layout)
	if err := os.MkdirAll(filepath.Dir(receipt), 0700); err != nil {
		return err
	}
	if err := replace(filepath.Dir(receipt), filepath.Base(receipt), e.data.raw); err != nil {
		return err
	}
	// Automatic backups must not replace the last manual restore point.
	if _, err := profiles.Snapshot(p.root, p.state.Active.Profile); err != nil {
		return err
	}
	next := p.state
	next.EngineTrial = &selection{b.Layout, fmt.Sprintf("engine-%s-%d", b.Layout[:12], time.Now().UnixNano())}
	next.Engines = maps.Clone(p.state.Engines)
	if next.Engines == nil {
		next.Engines = map[string]bool{}
	}
	next.Engines[b.Layout] = true
	return p.save(next)
}
func (e *engineSession) poll(ctx context.Context, p *player, plug *pluginSession) {
	defer e.report()
	select {
	case r := <-e.pending:
		e.pending = nil
		e.cancel()
		switch {
		case e.status == "canceling":
			e.status = "canceled"
		case errors.Is(r.err, enginepack.ErrMissing):
			e.status = "missing"
		case errors.Is(r.err, enginepack.ErrNetwork):
			e.status = "network"
		case errors.Is(r.err, enginepack.ErrInvalid):
			e.status = "invalid"
		case r.err != nil:
			e.status = "error"
		case r.b != nil:
			e.data = r
			e.target, _, _ = r.b.Target()
			e.status = "available"
		case e.stage(p) != nil:
			e.status = "error"
		default:
			e.status = "staged"
			e.data = engineResult{}
		}
	default:
	}
	name := filepath.Join(e.dir, "engine-request.txt")
	st, err := os.Lstat(name)
	if err != nil || !st.Mode().IsRegular() || st.Size() > 32 {
		return
	}
	data, err := os.ReadFile(name)
	if err != nil || os.Remove(name) != nil {
		return
	}
	cmd := strings.TrimSpace(string(data))
	if e.pending != nil {
		if cmd == "cancel" {
			e.status = "canceling"
			e.cancel()
			e.progress.Store(nil)
		}
		return
	}
	if (cmd == "discard" || cmd == "cancel") && p.state.EngineTrial != nil {
		next := p.state
		next.EngineTrial = nil
		if p.save(next) != nil {
			e.status = "error"
		} else {
			e.status = "canceled"
			e.target = ""
		}
		return
	}
	if p.state.EngineTrial != nil || p.state.Next.Slot != "" || (plug != nil && (plug.state.Pending != nil || plug.pending != nil)) {
		if p.state.EngineTrial == nil {
			e.status = "blocked"
		}
		return
	}
	switch cmd {
	case "check":
		e.start(ctx, false)
	case "install":
		if e.status == "available" && e.data.b != nil {
			e.start(ctx, true)
		}
	}
}
