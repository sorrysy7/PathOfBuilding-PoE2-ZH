package main

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/pluginpack"
	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

// Plugin reports and pending updates belong to this launcher contract, not to
// a build or to state.json. Switching plugins must never switch a saved build.
const feed = "https://raw.githubusercontent.com/sorrysy7/PathOfBuilding-PoE2-ZH/refs/heads/plugin-updates/"

type revision struct {
	Number int
	Hash   string
}
type pluginState struct {
	Active, Highest   revision
	Previous, Pending *revision
	Auto              bool
	// A crash while the candidate starts must not cause a retry loop.
	Testing bool
}
type addons struct {
	root   string
	target pluginpack.Target
	key    ed25519.PublicKey
	state  pluginState
	status string
	fetch  func(context.Context, string) ([]byte, string)
}

func pluginsFor(root string, l slots.Layout) *addons {
	a := &addons{target: pluginpack.Target{Engine: l.Engine, Host: l.Plugin, ABI: l.ABI, Contract: contract},
		root: filepath.Join(root, "PluginUpdates", contract), key: pluginpack.PublicKey(), status: "idle", fetch: downloadPlugins}
	if len(a.key) != ed25519.PublicKeySize || os.MkdirAll(a.root, 0700) != nil {
		a.status = "disabled"
		return a
	}
	data, e := os.ReadFile(filepath.Join(a.root, "state.json"))
	if os.IsNotExist(e) {
		return a
	}
	var s pluginState
	if e != nil || json.Unmarshal(data, &s) != nil || !s.valid() {
		// Do not erase the revision floor if metadata was truncated.
		a.status = "disabled"
		return a
	}
	a.state = s
	if s.Testing {
		s.Testing = false
		s.Auto = false
		s.Pending = nil
		a.status = "fallback"
		if a.save(s) != nil {
			a.status = "disabled"
			a.state = pluginState{}
		}
	}
	return a
}
func (s pluginState) valid() bool {
	for _, r := range []*revision{&s.Active, &s.Highest, s.Pending, s.Previous} {
		if r == nil {
			continue
		}
		if r.Number == 0 {
			if r.Hash != "" {
				return false
			}
			continue
		}
		if r.Number < 0 || len(r.Hash) != 64 || r.Number > s.Highest.Number || (r.Number == s.Highest.Number && *r != s.Highest) {
			return false
		}
	}
	return true
}
func (a *addons) save(s pluginState) error {
	if !s.valid() {
		return errors.New("插件状态无效")
	}
	b, e := json.Marshal(s)
	if e != nil {
		return e
	}
	if e = replace(a.root, "state.json", b); e != nil {
		return e
	}
	a.state = s
	return nil
}
func (r revision) file() string { return fmt.Sprintf("r%d.json", r.Number) }
func (a *addons) read(r revision) (pluginpack.Bundle, error) {
	var empty pluginpack.Bundle
	if r.Number == 0 {
		return empty, nil
	}
	f, e := os.Open(filepath.Join(a.root, r.file()))
	if e != nil {
		return empty, e
	}
	defer f.Close()
	data, e := io.ReadAll(io.LimitReader(f, pluginpack.MaxSize+1))
	if e != nil || len(data) > pluginpack.MaxSize || slots.Digest(data) != r.Hash {
		return empty, errors.New("插件缓存不完整")
	}
	b, e := pluginpack.Verify(data, a.target, a.key)
	if e != nil || b.Revision != r.Number {
		return empty, errors.New("插件签名或版本不符")
	}
	return b, nil
}
func (a *addons) cleanup() {
	names, _ := os.ReadDir(a.root)
	s := a.state
	for _, entry := range names {
		name := entry.Name()
		n, e := strconv.Atoi(strings.TrimSuffix(strings.TrimPrefix(name, "r"), ".json"))
		if e != nil || n <= 0 || name != (revision{Number: n}).file() || !entry.Type().IsRegular() {
			continue
		}
		if n != s.Active.Number && n != number(s.Previous) && n != number(s.Pending) {
			_ = os.Remove(filepath.Join(a.root, name))
		}
	}
}

func downloadPlugins(ctx context.Context, name string) ([]byte, string) {
	// This is a single pinned GitHub endpoint, never a URL from a package.
	client := http.Client{Timeout: 25 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, feed+name, nil)
	if err != nil {
		return nil, "network"
	}
	req.Header.Set("Cache-Control", "no-cache")
	resp, err := client.Do(req)
	if err != nil {
		return nil, "network"
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound {
		return nil, "missing"
	}
	if resp.StatusCode != http.StatusOK {
		return nil, "network"
	}
	if resp.ContentLength > pluginpack.MaxSize {
		return nil, "invalid"
	}
	b, err := io.ReadAll(io.LimitReader(resp.Body, pluginpack.MaxSize+1))
	if err != nil {
		return nil, "network"
	}
	if len(b) > pluginpack.MaxSize {
		return nil, "invalid"
	}
	return b, ""
}
func (a *addons) accept(data []byte, automatic bool) string {
	b, e := pluginpack.Verify(data, a.target, a.key)
	if e != nil {
		return "invalid"
	}
	r := revision{b.Revision, slots.Digest(data)}
	s := a.state
	if r.Number < s.Highest.Number {
		return "old"
	}
	if r.Number == s.Highest.Number && r.Hash != s.Highest.Hash {
		return "conflict"
	}
	if s.Pending != nil {
		return "staged"
	}
	if r == s.Active {
		return "same"
	}
	if automatic && r == s.Highest {
		return "paused"
	}
	if replace(a.root, r.file(), data) != nil {
		return "disk"
	}
	s.Pending = &r
	s.Highest = r
	if a.save(s) != nil {
		return "disk"
	}
	a.cleanup()
	return "staged"
}
func number(r *revision) int {
	if r == nil {
		return -1
	}
	return r.Number
}
func (a *addons) report(dir string) error {
	s := a.state
	auto := 0
	if s.Auto {
		auto = 1
	}
	return replace(dir, "plugins.txt", []byte(fmt.Sprintf("%d %d %d %d %s", s.Active.Number, number(s.Previous), number(s.Pending), auto, a.status)))
}
func (a *addons) control(verb string) string {
	s := a.state
	status := "idle"
	switch verb {
	case "manual":
		s.Auto = false
	case "auto":
		s.Auto = true
	case "undo":
		s.Auto = false
		if s.Pending != nil {
			s.Pending = nil
			status = "paused"
		} else if s.Previous != nil {
			s.Pending = s.Previous
			status = "restored"
		} else {
			return "same"
		}
	case "builtin":
		s.Auto = false
		if s.Active.Number == 0 {
			s.Pending = nil
			status = "paused"
		} else {
			s.Pending = &revision{}
			status = "restored"
		}
	default:
		return "invalid"
	}
	if a.save(s) != nil {
		return "disk"
	}
	a.cleanup()
	return status
}

// Only the HTTP request runs off the main loop. The session lock serializes
// all state transitions, including rollback, downloads and profile changes.
type response struct {
	data   []byte
	status string
	auto   bool
}
type pluginSession struct {
	*addons
	dir     string
	pending chan response
	started bool
	dirty   bool
}

func (s *pluginSession) check(ctx context.Context, auto bool) {
	s.status = "checking"
	ch := make(chan response, 1)
	s.pending = ch
	name := s.target.Engine + "-" + s.target.Host + ".json"
	go func() { data, status := s.fetch(ctx, name); ch <- response{data, status, auto} }()
}
func (s *pluginSession) poll(ctx context.Context) {
	if s == nil {
		return
	}
	if s.status == "disabled" {
		if s.dirty {
			s.dirty = s.report(s.dir) != nil
		}
		return
	}
	changed := false
	if !s.started {
		s.started = true
		if s.state.Auto && s.state.Pending == nil {
			s.check(ctx, true)
			changed = true
		}
	}
	select {
	case result := <-s.pending:
		s.pending = nil
		s.status = result.status
		if s.status == "" {
			s.status = s.accept(result.data, result.auto)
		}
		changed = true
	default:
	}
	if s.pending == nil {
		path := filepath.Join(s.dir, "plugins-request.txt")
		if b, e := os.ReadFile(path); e == nil && os.Remove(path) == nil {
			changed = true
			if string(b) == "check" {
				if s.state.Pending == nil {
					s.check(ctx, false)
				} else {
					s.status = "staged"
				}
			} else {
				s.status = s.control(string(b))
			}
		}
	}
	// On Windows the reader can hold a short-lived lock during rename.
	if changed || s.dirty {
		s.dirty = s.report(s.dir) != nil
	}
}

// A temporary length-delimited memory image, never an overlay on Core or on
// Runtime. The launcher pins its hash in the child environment.
func modules(b pluginpack.Bundle) []byte {
	names := make([]string, 0, len(b.Files))
	for name := range b.Files {
		names = append(names, name)
	}
	sort.Strings(names)
	var buf bytes.Buffer
	for _, name := range names {
		fmt.Fprintf(&buf, "%s %d\n", strings.TrimSuffix(name, ".lua"), len(b.Files[name]))
		buf.WriteString(b.Files[name])
	}
	return buf.Bytes()
}

// boot retries the same engine and profile before the existing whole-version
// recovery path. Only a host-confirmed ready signal commits a staged bundle.
func (a *addons) boot(start func([]byte, func() error) (bool, error)) (bool, error) {
	s := a.state
	candidates := []*revision{s.Pending, &s.Active, s.Previous, {}}
	tried := map[revision]bool{}
	failed := false
	var last error
	for _, r := range candidates {
		if r == nil || tried[*r] {
			continue
		}
		tried[*r] = true
		next := s
		next.Pending = nil
		next.Testing = false
		if failed {
			next.Auto = false
			if *r != s.Active || (s.Previous != nil && tried[*s.Previous]) {
				next.Previous = nil
			}
			a.status = "fallback"
		} else if s.Pending != nil {
			old := s.Active
			next.Previous = &old
		}
		next.Active = *r
		// If the launcher itself dies before the ready signal, discard the
		// candidate on restart. Never mark a trial as known-good in advance.
		if s.Pending != nil && !failed {
			trial := s
			trial.Testing = true
			trial.Pending = nil
			if a.save(trial) != nil {
				failed = true
				continue
			}
		}
		bundle, err := a.read(*r)
		if err != nil {
			failed = true
			continue
		}
		payload := modules(bundle)
		ready, err := start(payload, func() error {
			if s.Pending == nil && !failed {
				return nil
			}
			if err := a.save(next); err != nil {
				return err
			}
			a.cleanup()
			return nil
		})
		if ready {
			return ready, err
		}
		if err != nil {
			last = err
		}
		failed = true
	}
	if last != nil {
		return false, last
	}
	return false, errors.New("插件启动失败")
}
