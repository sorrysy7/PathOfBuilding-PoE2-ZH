// Package enginepack binds one reviewed upstream archive to its matching
// Chinese adapter and exact runtime layout. This is separate from plugin updates.
package enginepack

import (
	"archive/zip"
	"bytes"
	"crypto/ed25519"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"regexp"
	"strings"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

const MaxBytes = 16 << 20
const domain = "PoB2-ZH/engine-v1\x00"
const Archive = "PathOfBuildingCommunity-PoE2-Portable.zip"

var version = regexp.MustCompile("^[0-9]{1,6}[.][0-9]{1,6}[.][0-9]{1,6}$")
var digest = regexp.MustCompile("^[a-f0-9]{64}$")
var ErrInvalid = errors.New("引擎适配包校验失败")

type Bundle struct {
	From, Platform, ABI, Release, Layout string
	Size                                 int64
	Compatibility, Plugins               []byte
	Local                                map[string]string
}
type envelope struct {
	Payload   json.RawMessage
	Signature []byte
}

func Name(from, platform string) string               { return from + "-" + platform + ".json" }
func (b *Bundle) Target() (string, slots.Spec, error) { return slots.Parse(b.Compatibility) }

var staticAsset = regexp.MustCompile(`^ZhCN/(Dict[.]lua|Glyphs-[0-9]+[.]png)$`)

func (b *Bundle) check() error {
	for name, hash := range b.Local {
		if !staticAsset.MatchString(name) || !digest.MatchString(hash) {
			return ErrInvalid
		}
	}
	v, s, err := b.Target()
	if err != nil || !version.MatchString(b.From) || !version.MatchString(b.Release) || !slots.Newer(v, b.From) ||
		!digest.MatchString(b.Layout) || b.ABI != slots.ABI ||
		(b.Platform != "darwin-arm64" && b.Platform != "windows-amd64") || b.Size <= 0 || b.Size > 2<<30 ||
		len(b.Plugins) == 0 || len(b.Compatibility) > 256<<10 || !digest.MatchString(s.Reuse["fonts"]) {
		return ErrInvalid
	}
	return nil
}
func message(p []byte) []byte { return append([]byte(domain), p...) }
func Sign(b *Bundle, key ed25519.PrivateKey) ([]byte, error) {
	if len(key) != ed25519.PrivateKeySize || b.check() != nil {
		return nil, ErrInvalid
	}
	data, err := json.Marshal(b)
	if err != nil {
		return nil, err
	}
	raw, err := json.Marshal(envelope{data, ed25519.Sign(key, message(data))})
	if len(raw) > MaxBytes {
		return nil, ErrInvalid
	}
	return raw, err
}
func Verify(data []byte, platform string, key ed25519.PublicKey) (*Bundle, error) {
	var e envelope
	var b Bundle
	if len(key) != ed25519.PublicKeySize || len(data) > MaxBytes || json.Unmarshal(data, &e) != nil ||
		!ed25519.Verify(key, message(e.Payload), e.Signature) || json.Unmarshal(e.Payload, &b) != nil ||
		b.Platform != platform || b.check() != nil {
		return nil, ErrInvalid
	}
	return &b, nil
}

// Build the adapter from a tested install. Never package Core or profiles.
func Collect(source, from, platform string, size int64) (*Bundle, error) {
	l, id, err := slots.Read(source, "")
	if err != nil {
		return nil, err
	}
	cfg, err := os.ReadFile(filepath.Join(source, "compatibility.json"))
	if err != nil {
		return nil, err
	}
	b := &Bundle{From: from, Platform: platform, ABI: l.ABI, Layout: id, Release: l.DisplayVersion(), Size: size, Compatibility: cfg, Local: map[string]string{}}
	v, s, err := b.Target()
	if err != nil || v != l.Engine || s.Plugin != l.Plugin || l.Channel != s.Channel {
		return nil, ErrInvalid
	}
	var buf bytes.Buffer
	z := zip.NewWriter(&buf)
	base := filepath.Join(source, "Plugins", l.Plugin)
	err = filepath.WalkDir(base, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() {
			return err
		}
		if !entry.Type().IsRegular() {
			return ErrInvalid
		}
		rel, err := filepath.Rel(base, path)
		if err != nil {
			return err
		}
		name := filepath.ToSlash(rel)
		target := name
		if name == "Bootstrap.lua" {
			target = "Launch.lua"
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		if slots.Digest(data) != l.Files[target] {
			return fmt.Errorf("%w: %s", ErrInvalid, name)
		}
		// The generated dictionary and glyphs are already installed. Only
		// include their signed hashes in the public adapter.
		if staticAsset.MatchString(name) {
			b.Local[name] = l.Files[target]
			return nil
		}
		w, err := z.Create(name)
		if err != nil {
			return err
		}
		_, err = w.Write(data)
		return err
	})
	if err != nil {
		return nil, err
	}
	if err = z.Close(); err != nil {
		return nil, err
	}
	b.Plugins = buf.Bytes()
	return b, b.check()
}

// macOS keeps the app's signed native runtime and fonts. An extracted
// portable Core and the corresponding archive must produce the same layout.
func skipMacFile(name string) bool {
	switch strings.ToLower(path.Ext(name)) {
	case ".exe", ".dll", ".cfg":
		return true
	}
	return strings.HasPrefix(name, "SimpleGraphic/")
}

type localCoreFS struct {
	fs.FS
	mac bool
}

func (c localCoreFS) ReadDir(dir string) ([]fs.DirEntry, error) {
	entries, err := fs.ReadDir(c.FS, dir)
	if err != nil {
		return nil, err
	}
	keep := entries[:0]
	for _, entry := range entries {
		if !entry.IsDir() && !entry.Type().IsRegular() {
			return nil, ErrInvalid
		}
		if c.mac && !entry.IsDir() && skipMacFile(path.Join(dir, entry.Name())) {
			continue
		}
		keep = append(keep, entry)
	}
	return keep, nil
}

// Only unpack regular data in a fresh, private staging tree.
func unpack(files []*zip.File, root string, plugins, mac bool) error {
	if len(files) > 40000 {
		return ErrInvalid
	}
	left := int64(3 << 30)
	if plugins {
		left = 64 << 20
	}
	for _, f := range files {
		if f.FileInfo().IsDir() {
			continue
		}
		name := f.Name
		rel := filepath.FromSlash(name)
		if !fs.ValidPath(name) || !filepath.IsLocal(rel) || strings.ContainsAny(name, "\\:") || !f.Mode().IsRegular() ||
			f.UncompressedSize64 > 128<<20 {
			return ErrInvalid
		}
		left -= int64(f.UncompressedSize64)
		if left < 0 {
			return ErrInvalid
		}
		if plugins && name != "Bootstrap.lua" && !strings.HasPrefix(name, "Adapter/") && !strings.HasPrefix(name, "ZhCN/") {
			return ErrInvalid
		}
		if mac && !plugins && skipMacFile(name) {
			continue
		}
		dst := filepath.Join(root, rel)
		if err := os.MkdirAll(filepath.Dir(dst), 0700); err != nil {
			return err
		}
		in, err := f.Open()
		if err != nil {
			return err
		}
		out, err := os.OpenFile(dst, os.O_EXCL|os.O_CREATE|os.O_WRONLY, 0600)
		if err != nil {
			in.Close()
			return err
		}
		_, err = io.Copy(out, in)
		in.Close()
		closeErr := out.Close()
		if err != nil {
			return err
		}
		if closeErr != nil {
			return closeErr
		}
	}
	return nil
}

// Stage never changes Active or user data. Even a local Core must match the
// entire signed layout including data files before it is eligible to boot.
func (b *Bundle) Stage(store, archive, local, assets string) error {
	if b.check() != nil {
		return ErrInvalid
	}
	engine, spec, err := b.Target()
	if err != nil {
		return err
	}
	if _, err := slots.Verify(store, b.Layout); err == nil {
		return nil
	}
	temp, err := os.MkdirTemp(store, ".engine-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(temp)
	plug, err := zip.NewReader(bytes.NewReader(b.Plugins), int64(len(b.Plugins)))
	if err != nil {
		return err
	}
	if err = unpack(plug.File, filepath.Join(temp, "Plugins", spec.Plugin), true, false); err != nil {
		return err
	}
	if err = b.reuse(assets, filepath.Join(temp, "Plugins", spec.Plugin)); err != nil {
		return err
	}
	core := filepath.Join(temp, "Core", engine)
	mac := b.Platform == "darwin-arm64"
	if local != "" {
		st, e := os.Lstat(local)
		if e != nil || !st.IsDir() {
			return ErrInvalid
		}
		if err = os.MkdirAll(core, 0700); err != nil {
			return err
		}
		err = os.CopyFS(core, localCoreFS{FS: os.DirFS(local), mac: mac})
	} else {
		original, e := zip.OpenReader(archive)
		if e != nil {
			return e
		}
		defer original.Close()
		err = unpack(original.File, core, false, mac)
	}
	if err != nil {
		return err
	}
	if err = slots.Build(temp, engine, spec, b.Release); err != nil {
		return err
	}
	l, _, err := slots.Read(temp, b.Layout)
	if err != nil {
		return ErrInvalid
	}
	return slots.Stage(temp, store, l, b.Layout)
}

// Reuse only the agreed generated assets from the installed launcher.
// With dst empty this is a preflight check. Validate again at write time.
func (b *Bundle) reuse(source, dst string) error {
	if len(b.Local) == 0 {
		return nil
	}
	if source == "" {
		return ErrInvalid
	}
	l, _, err := slots.Read(source, "")
	if err != nil {
		return err
	}
	for name, hash := range b.Local {
		if !staticAsset.MatchString(name) || l.Files[name] != hash {
			return ErrInvalid
		}
		if dst == "" {
			continue
		}
		data, err := os.ReadFile(filepath.Join(source, "Plugins", l.Plugin, filepath.FromSlash(name)))
		if err != nil || slots.Digest(data) != hash {
			return ErrInvalid
		}
		out := filepath.Join(dst, filepath.FromSlash(name))
		if err = os.MkdirAll(filepath.Dir(out), 0700); err != nil {
			return err
		}
		if err = os.WriteFile(out, data, 0600); err != nil {
			return err
		}
	}
	return nil
}
