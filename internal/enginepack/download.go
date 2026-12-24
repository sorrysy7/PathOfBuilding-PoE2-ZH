package enginepack

import (
	"context"
	"crypto/ed25519"
	"crypto/sha256"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

var ErrMissing = errors.New("暂无适配包")
var ErrNetwork = errors.New("未能获取更新")
var ErrDisk = errors.New("无法准备文件")

type Feed struct {
	Store, Source, Platform, Fonts string
	Assets                         string
	Key                            ed25519.PublicKey
	Transport                      http.RoundTripper
}

func (f Feed) assets() string {
	if f.Assets != "" {
		return f.Assets
	}
	return f.Source
}
func (f Feed) compatible(b *Bundle) bool {
	if b == nil || b.Platform != f.Platform {
		return false
	}
	_, spec, err := b.Target()
	return err == nil && (f.Fonts == "" || f.Fonts == spec.Reuse["fonts"]) && b.reuse(f.assets(), "") == nil
}
func (f Feed) root() string             { return filepath.Join(f.Store, "EngineUpdates") }
func (f Feed) Receipt(id string) string { return filepath.Join(f.root(), "Receipts", id+".json") }
func (f Feed) Read(path string) (*Bundle, []byte, error) {
	info, err := os.Lstat(path)
	if err != nil {
		return nil, nil, err
	}
	if !info.Mode().IsRegular() || info.Size() > MaxBytes {
		return nil, nil, ErrInvalid
	}
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil, nil, err
	}
	b, err := Verify(raw, f.Platform, f.Key)
	if err != nil || !f.compatible(b) {
		return nil, nil, ErrInvalid
	}
	return b, raw, nil
}
func (f Feed) client(timeout time.Duration) *http.Client {
	return &http.Client{Transport: f.Transport, Timeout: timeout, CheckRedirect: func(req *http.Request, via []*http.Request) error {
		if len(via) > 6 || req.URL.Scheme != "https" || req.URL.User != nil {
			return ErrInvalid
		}
		h := req.URL.Hostname()
		if h == "github.com" || strings.HasSuffix(h, ".githubusercontent.com") || strings.HasSuffix(h, ".dl.sourceforge.net") {
			return nil
		}
		return ErrInvalid
	}}
}
func (f Feed) Check(ctx context.Context, from string) (*Bundle, []byte, error) {
	if !version.MatchString(from) {
		return nil, nil, ErrInvalid
	}
	name := Name(from, f.Platform)
	if b, raw, e := f.Read(filepath.Join(f.root(), "Inbox", name)); !os.IsNotExist(e) {
		if e != nil || !f.compatible(b) || b.From != from {
			return nil, nil, ErrInvalid
		}
		return b, raw, nil
	}
	// Only the signed, domain-separated release metadata can approve an engine.
	// GitHub releases/latest is informational and never used to select a download.
	missing := false
	for _, base := range []string{
		"https://raw.githubusercontent.com/sorrysy7/PathOfBuilding-PoE2-ZH/refs/heads/engine-updates/",
		"https://gitee.com/seanqinrhonin/PathOfBuilding-PoE2-ZH/raw/engine-updates/",
	} {
		req, err := http.NewRequestWithContext(ctx, "GET", base+name, nil)
		if err != nil {
			return nil, nil, ErrInvalid
		}
		req.Header.Set("Cache-Control", "no-cache")
		res, err := f.client(18 * time.Second).Do(req)
		if err != nil {
			continue
		}
		raw, err := io.ReadAll(io.LimitReader(res.Body, MaxBytes+1))
		res.Body.Close()
		if res.StatusCode == 404 {
			missing = true
			continue
		}
		if res.StatusCode != 200 || err != nil {
			continue
		}
		b, e := Verify(raw, f.Platform, f.Key)
		if e != nil || !f.compatible(b) || b.From != from {
			return nil, nil, ErrInvalid
		}
		return b, raw, nil
	}
	if missing {
		return nil, nil, ErrMissing
	}
	return nil, nil, ErrNetwork
}

func matches(path string, size int64, want string) bool {
	info, e := os.Lstat(path)
	if e != nil || !info.Mode().IsRegular() || info.Size() != size {
		return false
	}
	file, e := os.Open(path)
	if e != nil {
		return false
	}
	defer file.Close()
	h := sha256.New()
	n, e := io.Copy(h, file)
	return e == nil && n == size && fmt.Sprintf("%x", h.Sum(nil)) == want
}

type meter struct {
	n, size int64
	notify  func(string, int)
}

func (p *meter) Write(buf []byte) (int, error) {
	p.n += int64(len(buf))
	p.notify("downloading", int(p.n*100/p.size))
	return len(buf), nil
}

func (f Feed) receive(ctx context.Context, url, path string, size int64, notify func(string, int)) error {
	file, e := os.OpenFile(path, os.O_RDWR|os.O_CREATE, 0600)
	if e != nil {
		return ErrDisk
	}
	defer file.Close()
	offset, e := file.Seek(0, io.SeekEnd)
	if e != nil {
		return ErrDisk
	}
	req, e := http.NewRequestWithContext(ctx, "GET", url, nil)
	if e != nil {
		return ErrInvalid
	}
	req.Header.Set("Accept-Encoding", "identity")
	if offset > 0 {
		req.Header.Set("Range", fmt.Sprintf("bytes=%d-", offset))
	}
	res, e := f.client(30 * time.Minute).Do(req)
	if e != nil {
		return ErrNetwork
	}
	defer res.Body.Close()
	if strings.HasPrefix(strings.ToLower(res.Header.Get("Content-Type")), "text/html") {
		return ErrNetwork
	}
	switch res.StatusCode {
	case http.StatusPartialContent:
		if res.Header.Get("Content-Range") != fmt.Sprintf("bytes %d-%d/%d", offset, size-1, size) {
			return ErrInvalid
		}
	case http.StatusOK:
		if res.Header.Get("Content-Range") != "" {
			return ErrInvalid
		}
		offset = 0
	default:
		return ErrNetwork
	}
	if res.ContentLength >= 0 && res.ContentLength != size-offset {
		return ErrNetwork
	}
	if offset == 0 {
		if file.Truncate(0) != nil {
			return ErrDisk
		}
		if _, e = file.Seek(0, io.SeekStart); e != nil {
			return ErrDisk
		}
	}
	n, e := io.Copy(io.MultiWriter(file, &meter{offset, size, notify}), io.LimitReader(res.Body, size-offset+1))
	if errors.Is(e, os.ErrPermission) || file.Sync() != nil {
		return ErrDisk
	}
	if e != nil || n+offset != size {
		return ErrNetwork
	}
	return nil
}

// A local Core, offline archive or cached completed download must pass the
// same signed layout check. Partial downloads are never mounted as runtimes.
func (f Feed) Prepare(ctx context.Context, b *Bundle, notify func(string, int)) error {
	ver, s, err := b.Target()
	if err != nil || !f.compatible(b) || b.check() != nil {
		return ErrInvalid
	}
	if _, e := slots.Verify(f.Store, b.Layout); e == nil {
		return nil
	}
	notify("verifying", 0)
	for _, name := range []string{ver, "v" + ver, b.From} {
		if f.Source == "" {
			break
		}
		dir := filepath.Join(f.Source, "Core", name)
		if slots.ManifestNumber(dir) == ver {
			if e := b.Stage(f.Store, "", dir, f.assets()); e == nil {
				return nil
			}
		}
	}
	path := filepath.Join(f.root(), "Cache", s.SHA256+".part")
	if os.MkdirAll(filepath.Dir(path), 0700) != nil {
		return ErrDisk
	}
	for _, offline := range []string{filepath.Join(f.root(), "Inbox", Archive), path} {
		if matches(offline, b.Size, s.SHA256) {
			return b.Stage(f.Store, offline, "", f.assets())
		}
	}
	if st, e := os.Lstat(path); e == nil {
		if !st.Mode().IsRegular() {
			return ErrInvalid
		}
		if st.Size() >= b.Size && os.Remove(path) != nil {
			return ErrDisk
		}
	}
	last := ErrNetwork
	for _, base := range []string{
		"https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/download/",
		"https://downloads.sourceforge.net/project/path-building-poe2.mirror/",
		"https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/download/",
	} {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		url := base + "v" + ver + "/" + Archive
		last = f.receive(ctx, url, path, b.Size, notify)
		if last == ErrDisk {
			return last
		}
		if ctx.Err() != nil {
			return ctx.Err()
		}
		if st, e := os.Stat(path); e == nil && st.Size() >= b.Size {
			notify("verifying", 100)
			if matches(path, b.Size, s.SHA256) {
				return b.Stage(f.Store, path, "", f.assets())
			}
			if os.Remove(path) != nil {
				return ErrDisk
			}
			last = ErrInvalid
		}
	}
	if last == nil {
		return ErrNetwork
	}
	return last
}
