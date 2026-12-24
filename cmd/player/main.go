// Player is installed beside the independent Core and Plugins trees.
// Only authenticated, compatible Lua plugin bundles may override the built-in modules.
package main

import (
	"context"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"time"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/enginepack"
	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/profiles"
	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

// The package tool binds the reviewed compatibility table to the executable.
var contract string

type selection struct{ Slot, Profile string }
type state struct {
	Owner                  string
	Active, Previous, Next selection
	Backup                 string
	Engines                map[string]bool `json:",omitempty"`
	EngineTrial            *selection      `json:",omitempty"`
}
type player struct {
	root, source, bin, legacy string
	state                     state
}

func (p *player) load() error {
	data, err := os.ReadFile(filepath.Join(p.root, "state.json"))
	if os.IsNotExist(err) {
		return nil
	}
	if err != nil {
		return err
	}
	var loaded state
	if err := json.Unmarshal(data, &loaded); err != nil {
		return err
	}
	p.state = loaded
	return nil
}
func replace(dir, name string, data []byte) error {
	f, err := os.CreateTemp(dir, ".tmp-")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	if _, err = f.Write(data); err == nil {
		err = f.Sync()
	}
	e := f.Close()
	if err != nil {
		return err
	}
	if e != nil {
		return e
	}
	return os.Rename(f.Name(), filepath.Join(dir, name))
}
func (p *player) save(next state) error {
	data, e := json.MarshalIndent(next, "", "  ")
	if e != nil {
		return e
	}
	if e = replace(p.root, "state.json", data); e != nil {
		return e
	}
	p.state = next
	return nil
}
func (p *player) installed() (slots.Layout, string, error) {
	var empty slots.Layout
	data, e := os.ReadFile(filepath.Join(p.source, "compatibility.json"))
	if e != nil {
		return empty, "", e
	}
	if contract == "" || slots.Digest(data) != contract {
		return empty, "", errors.New("兼容清单与启动器不匹配")
	}
	engine, spec, e := slots.Parse(data)
	if e != nil {
		return empty, "", e
	}
	l, id, e := slots.Read(p.source, "")
	if e != nil {
		return empty, "", e
	}
	if engine != l.Engine || spec.Plugin != l.Plugin || spec.Channel != l.Channel {
		return empty, "", errors.New("此版本尚未适配")
	}
	for path, hash := range spec.Files {
		if path == "Launch.lua" {
			path = "OriginalLaunch.lua"
		}
		if l.Files[path] != hash {
			return empty, "", fmt.Errorf("适配器校验未通过 %s", path)
		}
	}
	return l, id, nil
}
func (p *player) choose(l slots.Layout, id string) selection {
	if p.state.EngineTrial != nil && p.state.Owner == id {
		return *p.state.EngineTrial
	}
	if p.state.Next.Slot != "" {
		return p.state.Next
	}
	if p.state.Owner == id && p.state.Active.Slot != "" {
		return p.state.Active
	}
	// Opening an older app explicitly switches back to its existing profile.
	if p.state.Previous.Slot == id {
		return p.state.Previous
	}
	if p.state.Active.Slot == id {
		return p.state.Active
	}
	return selection{id, l.Engine + "-" + l.Plugin + "-" + id[:12]}
}
func (p *player) prepare(s selection, bundled slots.Layout, id string) (slots.Layout, string, error) {
	l, err := slots.Verify(p.root, s.Slot)
	if err != nil && s.Slot == id && id != "" {
		if err = slots.Stage(p.source, p.root, bundled, id); err == nil {
			l = bundled
		}
	}
	if err != nil {
		return l, "", err
	}
	dir, err := profiles.Prepare(p.root, s.Profile, p.state.Active.Profile, p.legacy)
	return l, dir, err
}
func (p *player) promote(s selection, owner string) error {
	next := p.state
	if next.Active != s {
		next.Previous, next.Active = next.Active, s
	}
	next.Next = selection{}
	if owner != "" {
		next.Owner = owner
	}
	return p.save(next)
}
func (p *player) action(verb string) (string, error) {
	next := p.state
	if next.Next.Slot != "" || next.EngineTrial != nil {
		return "", errors.New("已安排切换")
	}
	var msg string
	switch verb {
	case "backup":
		path, e := profiles.Snapshot(p.root, next.Active.Profile)
		if e != nil {
			return "", e
		}
		next.Backup = filepath.Base(path)
		msg = "backed-up"
	case "restore":
		if next.Backup == "" {
			return "", errors.New("没有手动快照")
		}
		id := fmt.Sprintf("restore-%d", time.Now().UnixNano())
		if _, err := profiles.Restore(p.root, id, next.Backup); err != nil {
			return "", err
		}
		next.Next = selection{next.Active.Slot, id}
		msg = "restoring"
	case "rollback":
		if next.Previous.Slot == "" {
			return "", errors.New("没有可回退的版本")
		}
		if _, err := slots.Verify(p.root, next.Previous.Slot); err != nil {
			return "", err
		}
		if _, err := profiles.Snapshot(p.root, next.Active.Profile); err != nil {
			return "", err
		}
		next.Next = next.Previous
		msg = "rolling-back"
	default:
		return "", errors.New("未知操作")
	}
	return msg, p.save(next)
}
func (p *player) handle(dir string) {
	path := filepath.Join(dir, "request.txt")
	b, e := os.ReadFile(path)
	if e != nil || len(b) == 0 {
		return
	}
	if os.Remove(path) != nil {
		return
	}
	result, e := p.action(strings.TrimSpace(string(b)))
	if e != nil {
		fmt.Fprintln(os.Stderr, e)
		result = "error"
	}
	if e = replace(dir, "result.txt", []byte(result)); e != nil {
		fmt.Fprintln(os.Stderr, e)
	}
}
func (p *player) start(sel selection, layout, installed slots.Layout, profile, owner string, fallback bool, a *addons, payload []byte, accept func() error) (bool, error) {
	run := slots.Dir(p.root, sel.Slot)
	dir, err := os.MkdirTemp(p.root, ".session-")
	if err != nil {
		return false, err
	}
	defer os.RemoveAll(dir)
	exe := filepath.Join(run, "Path of Building-PoE2.exe")
	if runtime.GOOS == "darwin" {
		exe = filepath.Join(p.bin, "Engine")
	}
	prev := p.state.Active
	if sel == prev {
		prev = p.state.Previous
	}
	other := ""
	if prev.Slot != "" {
		if prev.Slot == sel.Slot {
			other = "上一份存档"
		} else if old, _, e := slots.Read(slots.Dir(p.root, prev.Slot), prev.Slot); e == nil {
			other = old.Engine + " / " + old.DisplayVersion()
		}
	}
	cmd := exec.Command(exe)
	cmd.Dir = run
	cmd.Stderr = os.Stderr
	cmd.Stdout = os.Stdout
	// Never inherit a stale module image or control session from a parent engine.
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	var updates *pluginSession
	var digest string
	if len(payload) != 0 {
		if err := replace(dir, "modules.bin", payload); err != nil {
			return false, err
		}
		digest = slots.Digest(payload)
	}
	for _, variable := range os.Environ() {
		if !strings.HasPrefix(strings.ToUpper(variable), "POB2_") {
			cmd.Env = append(cmd.Env, variable)
		}
	}
	if a != nil {
		updates = &pluginSession{addons: a, dir: dir}
		if e := updates.report(dir); e != nil {
			return false, e
		}
		cmd.Env = append(cmd.Env, "POB2_ADDONS=1", "POB2_MODULE_HASH="+digest)
	}
	// POB2_PLUGIN is the UI label read by already-signed r3 modules.
	// File paths and update verification continue to use layout.Plugin.
	cmd.Env = append(cmd.Env, "POB2_RUNTIME="+run, "POB2_PROFILE="+filepath.ToSlash(profile),
		"POB2_PLUGIN="+layout.DisplayVersion(), "POB2_WORD_CHANNEL="+layout.Channel, "POB2_PREVIOUS="+other, "POB2_BACKUP="+p.state.Backup,
		"POB2_SESSION="+filepath.ToSlash(dir), fmt.Sprintf("POB2_FALLBACK=%t", fallback))
	engine := &engineSession{feed: p.engineFeed(), dir: dir, from: layout.Engine, status: "idle"}
	defer engine.close()
	engine.report()
	managed := sel.Slot != owner && p.managed(sel)
	if managed {
		cmd.Env = append(cmd.Env, "POB2_MANAGED_ENGINE=1")
	}
	cmd.Env = append(cmd.Env, "POB2_ENGINE_UPDATES=1")
	if p.reportCore(dir, installed) == nil {
		cmd.Env = append(cmd.Env, "POB2_CORE_PROBE=1")
	}
	if err = cmd.Start(); err != nil {
		return false, err
	}
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	timer := time.NewTicker(180 * time.Millisecond)
	defer timer.Stop()
	ready := false
	deadline := time.Now().Add(120 * time.Second)
	var commitErr error
	for {
		exited := false
		select {
		case err = <-done:
			exited = true
		case <-timer.C:
		}
		if !ready && exited && err != nil {
			return false, err
		}
		if !ready && (digest != "" || managed) {
			if _, e := os.Stat(filepath.Join(dir, "failed")); e == nil {
				if !exited {
					_ = cmd.Process.Kill()
					<-done
				}
				return false, errors.New("插件未完成启动检查")
			}
		}
		if !ready {
			if data, _ := os.ReadFile(filepath.Join(dir, "ready")); string(data) == "ready" {
				ready = true
				commitErr = p.promote(sel, owner)
				if commitErr == nil && accept != nil {
					if e := accept(); e != nil {
						fmt.Fprintln(os.Stderr, e)
						updates.status = "disabled"
					}
					updates.dirty = true
				}
				if commitErr == nil && owner == sel.Slot && !fallback {
					_ = replace(p.root, "source.txt", []byte(p.source))
				}
			}
		}
		if !ready && (digest != "" || managed) && !exited {
			if time.Now().After(deadline) {
				// The candidate never reached an editable application.
				_ = cmd.Process.Kill()
				<-done
				return false, errors.New("插件未完成启动检查")
			}
		}
		if ready && commitErr == nil {
			if engine.pending == nil && p.state.EngineTrial == nil {
				updates.poll(ctx)
				p.handle(dir)
			}
			engine.poll(ctx, p, updates)
			p.pollCore(dir, installed)
		}
		if exited {
			if commitErr != nil {
				return true, commitErr
			}
			if !ready && err == nil {
				err = errors.New("主界面未完成初始化，原版本记录已保留")
			}
			return ready, err
		}
	}
}

var errStoreBusy = errors.New("PoB2-ZH 已在运行")

func (p *player) lockMessage() string {
	// This snapshot is only for display. After acquiring the lock, run reads
	// state.json again to pick up changes made while the dialog was open.
	snapshot := player{root: p.root}
	version := func(id string) string {
		if _, err := hex.DecodeString(id); err == nil && len(id) == 64 {
			if l, _, err := slots.Read(slots.Dir(p.root, id), id); err == nil {
				return l.DisplayVersion()
			}
		}
		return "未知"
	}
	last, target := "未知", "未知"
	if snapshot.load() == nil {
		last = version(snapshot.state.Active.Slot)
	}
	if l, id, err := p.installed(); err == nil {
		target = l.DisplayVersion()
		if s := snapshot.choose(l, id); s.Slot != id {
			target = version(s.Slot)
		}
	}
	return fmt.Sprintf("PoB2-ZH 已在运行。\n上次成功启动的版本为 %s，本次要打开 %s。\n\n请先在原窗口保存构筑，完全退出 PoB2-ZH 后点击“重试”。点击“取消”可继续使用原窗口。", last, target)
}

// A nil file without an error means the user cancelled this launch.
func (p *player) acquireLock(prompt func(string) (bool, error)) (*os.File, error) {
	for {
		lock, err := lockStore(filepath.Join(p.root, "session.lock"))
		if err == nil {
			return lock, nil
		}
		if !errors.Is(err, errStoreBusy) {
			return nil, fmt.Errorf("无法锁定存档目录，请检查读写权限。%w", err)
		}
		msg := p.lockMessage()
		retry, err := prompt(msg)
		if err != nil {
			return nil, fmt.Errorf("%s\n%w", msg, err)
		}
		if !retry {
			return nil, nil
		}
	}
}

func (p *player) run() error {
	return p.runWithFeed(p.engineFeed())
}

func (p *player) runWithFeed(feed enginepack.Feed) error {
	if e := os.MkdirAll(p.root, 0700); e != nil {
		return fmt.Errorf("无法创建存档目录，请检查读写权限。%w", e)
	}
	lock, e := p.acquireLock(retryLock)
	if e != nil || lock == nil {
		return e
	}
	defer lock.Close()
	if e = p.load(); e != nil {
		return e
	}
	installed, owner, firstErr := p.installed()
	candidates := []selection{}
	if firstErr == nil {
		candidates = append(candidates, p.choose(installed, owner))
	}
	if p.state.EngineTrial != nil {
		// Consume an engine trial before executing it. If the launcher itself
		// dies there is no retry loop on the next launch.
		next := p.state
		next.EngineTrial = nil
		if err := p.save(next); err != nil {
			return err
		}
	}
	candidates = append(candidates, p.state.Active, p.state.Previous)
	if owner != "" {
		candidates = append(candidates, selection{owner, installed.Engine + "-" + installed.Plugin + "-" + owner[:12]})
	}
	seen := map[selection]bool{}
	for _, candidate := range candidates {
		if candidate.Slot == "" || seen[candidate] {
			continue
		}
		seen[candidate] = true
		l, dir, err := p.prepare(candidate, installed, owner)
		if err == nil {
			var ready bool
			managed := candidate.Slot != owner && p.managed(candidate)
			selectedContract := contract
			if managed {
				b, _, e := feed.Read(feed.Receipt(candidate.Slot))
				if e != nil || b.Layout != candidate.Slot {
					if firstErr == nil {
						firstErr = errors.New("引擎签名不匹配，已保留原版本")
					}
					continue
				}
				selectedContract = slots.Digest(b.Compatibility)
			}
			if candidate.Slot == owner || managed {
				a := pluginsForContract(p.root, l, selectedContract)
				ready, err = a.boot(func(payload []byte, accept func() error) (bool, error) {
					return p.start(candidate, l, installed, dir, owner, firstErr != nil, a, payload, accept)
				})
			} else {
				ready, err = p.start(candidate, l, installed, dir, owner, firstErr != nil, nil, nil, nil)
			}
			if ready {
				return err
			}
		}
		if firstErr == nil {
			firstErr = err
		}
	}
	return firstErr
}
func run() error {
	exe, e := os.Executable()
	if e != nil {
		return e
	}
	root, e := slots.UserRoot()
	if e != nil {
		return e
	}
	support := filepath.Dir(root)
	bin := filepath.Dir(exe)
	p := player{bin: bin, source: bin, root: root}
	if runtime.GOOS == "darwin" {
		p.source = filepath.Join(filepath.Dir(bin), "Resources")
		p.legacy = filepath.Join(support, "Path of Building (PoE2)")
	} else if info, err := os.Stat(filepath.Join(bin, "Builds")); err == nil && info.IsDir() {
		p.legacy = bin
	}
	return p.run()
}
func main() {
	if e := run(); e != nil {
		fmt.Fprintln(os.Stderr, e)
		showError(e.Error())
		os.Exit(1)
	}
}
