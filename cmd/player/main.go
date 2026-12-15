// Player is installed beside the independent Core and Plugins trees.
// No downloaded code, shell commands from manifests, or writes to the app.
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"time"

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
	return json.Unmarshal(data, &p.state)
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
	if next.Next.Slot != "" {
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
func (p *player) start(sel selection, layout slots.Layout, profile, owner string, fallback bool) (bool, error) {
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
			other = old.Engine + " / " + old.Plugin
		}
	}
	cmd := exec.Command(exe)
	cmd.Dir = run
	cmd.Stderr = os.Stderr
	cmd.Stdout = os.Stdout
	cmd.Env = append(os.Environ(), "POB2_RUNTIME="+run, "POB2_PROFILE="+filepath.ToSlash(profile),
		"POB2_PLUGIN="+layout.Plugin, "POB2_WORD_CHANNEL="+layout.Channel, "POB2_PREVIOUS="+other, "POB2_BACKUP="+p.state.Backup,
		"POB2_SESSION="+filepath.ToSlash(dir), fmt.Sprintf("POB2_FALLBACK=%t", fallback))
	if err = cmd.Start(); err != nil {
		return false, err
	}
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	timer := time.NewTicker(180 * time.Millisecond)
	defer timer.Stop()
	ready := false
	var commitErr error
	for {
		exited := false
		select {
		case err = <-done:
			exited = true
		case <-timer.C:
		}
		if !ready {
			if data, _ := os.ReadFile(filepath.Join(dir, "ready")); string(data) == "ready" {
				ready = true
				commitErr = p.promote(sel, owner)
				if commitErr == nil && owner == sel.Slot && !fallback {
					_ = replace(p.root, "source.txt", []byte(p.source))
				}
			}
		}
		if ready && commitErr == nil {
			p.handle(dir)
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
func (p *player) run() error {
	if e := os.MkdirAll(p.root, 0700); e != nil {
		return e
	}
	lock, e := lockStore(filepath.Join(p.root, "session.lock"))
	if e != nil {
		return fmt.Errorf("请先关闭已运行的独立版，或检查存档目录权限。%w", e)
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
	candidates = append(candidates, p.state.Active, p.state.Previous)
	seen := map[selection]bool{}
	for _, candidate := range candidates {
		if candidate.Slot == "" || seen[candidate] {
			continue
		}
		seen[candidate] = true
		l, dir, err := p.prepare(candidate, installed, owner)
		if err == nil {
			var ready bool
			ready, err = p.start(candidate, l, dir, owner, firstErr != nil)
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
