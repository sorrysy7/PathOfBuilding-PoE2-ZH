// Package slots builds a launchable view without altering the original tree.
// A digest covers every shipped file. Only the local installer creates layouts.
package slots

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"sort"
	"strings"
)

// ClientVersion is the installer and UI release. The plugin host and its
// signed update channel are pinned independently in compatibility.json.
const ClientVersion = "1.8.0"

const ABI = "pob2-sg-1"
const LayoutFile = "layout.json"

type Spec struct {
	Reuse                           map[string]string
	Plugin, Status, Channel, SHA256 string
	Files                           map[string]string
}
type Table struct {
	Schema   int
	Stable   string
	Versions map[string]Spec
}

var version = regexp.MustCompile("^[0-9]{1,6}[.][0-9]{1,6}[.][0-9]{1,6}$")
var channelRE = regexp.MustCompile("^[0-9]+[.][0-9]+[.][0-9]+-zh[.][0-9]+$")
var sumRE = regexp.MustCompile("^[a-f0-9]{64}$")

func Parse(b []byte) (string, Spec, error) {
	var cfg Table
	if err := json.Unmarshal(b, &cfg); err != nil {
		return "", Spec{}, err
	}
	s := cfg.Versions[cfg.Stable]
	if cfg.Schema != 1 || !version.MatchString(cfg.Stable) || !version.MatchString(s.Plugin) || s.Status != "stable" || !sumRE.MatchString(s.SHA256) || !channelRE.MatchString(s.Channel) || !strings.HasPrefix(s.Channel, cfg.Stable+"-zh.") || s.Files["Launch.lua"] == "" || s.Files["Modules/Main.lua"] == "" {
		return "", Spec{}, errors.New("没有通过审核的兼容组合")
	}
	for name, h := range s.Files {
		if !fs.ValidPath(name) || strings.ContainsAny(name, "\\:") || !sumRE.MatchString(h) {
			return "", Spec{}, errors.New("无效的兼容清单")
		}
	}
	return cfg.Stable, s, nil
}

type Layout struct {
	Engine, Plugin, ABI, Channel string
	Release                      string `json:",omitempty"`
	Files                        map[string]string
}

// Older layouts used the host version as the release number. A rollback
// must display the selected slot's version, not the new launcher's version.
func (l Layout) DisplayVersion() string {
	if l.Release != "" {
		return l.Release
	}
	return l.Plugin
}

func (l Layout) Valid() bool {
	return version.MatchString(l.Engine) && version.MatchString(l.Plugin) &&
		(l.Release == "" || version.MatchString(l.Release)) && l.ABI == ABI &&
		channelRE.MatchString(l.Channel) && strings.HasPrefix(l.Channel, l.Engine+"-zh.") && len(l.Files) > 0
}
func Digest(b []byte) string { return fmt.Sprintf("%x", sha256.Sum256(b)) }
func fileSum(p string, dest io.Writer) (string, error) {
	info, e := os.Lstat(p)
	if e != nil {
		return "", e
	}
	if !info.Mode().IsRegular() {
		return "", errors.New("拒绝特殊文件或链接")
	}
	f, e := os.Open(p)
	if e != nil {
		return "", e
	}
	defer f.Close()
	h := sha256.New()
	if _, e = io.Copy(io.MultiWriter(dest, h), f); e != nil {
		return "", e
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}
func sourceName(l Layout, name string) string {
	switch {
	case name == "OriginalLaunch.lua":
		return "Core/" + l.Engine + "/Launch.lua"
	case name == "Launch.lua":
		return "Plugins/" + l.Plugin + "/Bootstrap.lua"
	case strings.HasPrefix(name, "ZhCN/") || strings.HasPrefix(name, "Adapter/"):
		return "Plugins/" + l.Plugin + "/" + name
	default:
		return "Core/" + l.Engine + "/" + name
	}
}
func Build(root, engine string, s Spec, release string) error {
	l := Layout{Engine: engine, Plugin: s.Plugin, ABI: ABI, Channel: s.Channel, Release: release, Files: map[string]string{}}
	for _, prefix := range []string{"Core/" + engine, "Plugins/" + s.Plugin} {
		base := filepath.Join(root, filepath.FromSlash(prefix))
		err := filepath.WalkDir(base, func(p string, d fs.DirEntry, e error) error {
			if e != nil || d.IsDir() {
				return e
			}
			name, e := filepath.Rel(base, p)
			if e != nil {
				return e
			}
			name = filepath.ToSlash(name)
			target := name
			if prefix == "Core/"+engine && name == "Launch.lua" {
				target = "OriginalLaunch.lua"
			}
			if prefix == "Plugins/"+s.Plugin && name == "Bootstrap.lua" {
				target = "Launch.lua"
			}
			if l.Files[target] != "" || sourceName(l, target) != prefix+"/"+name {
				return fmt.Errorf("运行目录路径冲突 %s", name)
			}
			digest, e := fileSum(p, io.Discard)
			if e != nil {
				return e
			}
			l.Files[target] = digest
			return nil
		})
		if err != nil {
			return err
		}
	}
	for name, h := range s.Files {
		if name == "Launch.lua" {
			name = "OriginalLaunch.lua"
		}
		if l.Files[name] != h {
			return fmt.Errorf("上游文件与适配器不匹配 %s", name)
		}
	}
	for _, name := range []string{"Launch.lua", "OriginalLaunch.lua", "Adapter/Classes.lua", "Adapter/Main.lua", "ZhCN/Dict.lua", "ZhCN/zh.lua", "manifest.xml"} {
		if l.Files[name] == "" {
			return fmt.Errorf("组件不完整 %s", name)
		}
	}
	b, e := json.Marshal(l)
	if e != nil {
		return e
	}
	return os.WriteFile(filepath.Join(root, LayoutFile), b, 0644)
}
func Read(dir, expected string) (Layout, string, error) {
	var l Layout
	b, e := os.ReadFile(filepath.Join(dir, LayoutFile))
	if e != nil {
		return l, "", e
	}
	id := Digest(b)
	if expected != "" && id != expected {
		return l, "", errors.New("运行清单摘要不符")
	}
	if e = json.Unmarshal(b, &l); e != nil || !l.Valid() {
		return l, "", errors.New("运行清单不兼容")
	}
	for name, h := range l.Files {
		if !fs.ValidPath(name) || !filepath.IsLocal(filepath.FromSlash(name)) || strings.ContainsAny(name, "\\:") || name == LayoutFile || !sumRE.MatchString(h) {
			return l, "", errors.New("运行目录包含无效路径")
		}
	}
	return l, id, nil
}
func Dir(store, id string) string { return filepath.Join(store, "Runtime", id) }
func Verify(store, id string) (Layout, error) {
	var empty Layout
	if !sumRE.MatchString(id) {
		return empty, errors.New("运行标识无效")
	}
	base := Dir(store, id)
	l, _, e := Read(base, id)
	if e != nil {
		return empty, e
	}
	count := 0
	e = filepath.WalkDir(base, func(p string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		if !d.Type().IsRegular() {
			return fmt.Errorf("运行目录中存在链接 %s", d.Name())
		}
		name, err := filepath.Rel(base, p)
		if err != nil {
			return err
		}
		name = filepath.ToSlash(name)
		if name == LayoutFile {
			return nil
		}
		if h, ok := l.Files[name]; ok {
			count++
			sum, err := fileSum(p, io.Discard)
			if err != nil {
				return err
			}
			if sum != h {
				return fmt.Errorf("组件损坏 %s", name)
			}
		} else {
			switch strings.ToLower(filepath.Ext(name)) {
			case ".dll", ".dylib", ".exe", ".lua", ".luac", ".so":
				return fmt.Errorf("未知模块 %s", name)
			}
		}
		return nil
	})
	if e != nil {
		return empty, e
	}
	if count != len(l.Files) {
		return empty, errors.New("运行文件缺失")
	}
	return l, nil
}

// Stage publishes an entire private directory with one rename. The caller
// keeps the current selection until the new program has drawn successfully.
func Stage(root, store string, l Layout, id string) error {
	base := filepath.Join(store, "Runtime")
	if e := os.MkdirAll(base, 0700); e != nil {
		return e
	}
	tmp, e := os.MkdirTemp(base, ".staging-")
	if e != nil {
		return e
	}
	defer os.RemoveAll(tmp)
	names := make([]string, 0, len(l.Files))
	for k := range l.Files {
		names = append(names, k)
	}
	sort.Strings(names)
	for _, k := range names {
		path := filepath.Join(tmp, filepath.FromSlash(k))
		if e = os.MkdirAll(filepath.Dir(path), 0700); e != nil {
			return e
		}
		out, err := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
		if err != nil {
			return err
		}
		sum, err := fileSum(filepath.Join(root, filepath.FromSlash(sourceName(l, k))), out)
		ce := out.Close()
		if err != nil {
			return err
		}
		if ce != nil {
			return ce
		}
		if sum != l.Files[k] {
			return fmt.Errorf("安装源校验未通过 %s", k)
		}
	}
	b, e := os.ReadFile(filepath.Join(root, LayoutFile))
	if e != nil {
		return e
	}
	if !sumRE.MatchString(id) || Digest(b) != id {
		return errors.New("安装清单已改变")
	}
	if e = os.WriteFile(filepath.Join(tmp, LayoutFile), b, 0600); e != nil {
		return e
	}
	final := Dir(store, id)
	if _, err := os.Lstat(final); err == nil {
		// Keep damaged caches for diagnosis. The manager holds the per-store lock.
		if e = os.Rename(final, tmp+".damaged"); e != nil {
			return e
		}
	}
	return os.Rename(tmp, final)
}

func UserRoot() (string, error) {
	home, e := os.UserConfigDir()
	if e != nil {
		return "", e
	}
	if local := os.Getenv("LOCALAPPDATA"); runtime.GOOS == "windows" && local != "" {
		home = local
	}
	return filepath.Join(home, "PoB2-ZH", "Isolated"), nil
}
