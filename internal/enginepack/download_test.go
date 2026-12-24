package enginepack

import (
	"archive/zip"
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
	"strings"
	"testing"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

type mockTransport func(*http.Request) (*http.Response, error)

func (fn mockTransport) RoundTrip(req *http.Request) (*http.Response, error) { return fn(req) }

func reply(code int, data []byte) *http.Response {
	return &http.Response{StatusCode: code, Header: make(http.Header),
		Body: io.NopCloser(bytes.NewReader(data)), ContentLength: int64(len(data))}
}

func put(t *testing.T, path string, data []byte) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, data, 0600); err != nil {
		t.Fatal(err)
	}
}

type sampleUpdate struct {
	Feed
	bundle          *Bundle
	archive, signed []byte
	source, cache   string
	key             ed25519.PrivateKey
}

// Exercise the real collector, layout, signature and staging paths without a
// developer key, installed game, network connection or user configuration.
func sample(t *testing.T) sampleUpdate {
	t.Helper()
	const from, to, platform = "0.26.0", "0.28.0", "darwin-arm64"
	source := t.TempDir()
	var buf bytes.Buffer
	z := zip.NewWriter(&buf)
	spec := slots.Spec{
		Plugin: "1.8.0", Channel: to + "-zh.1", Status: "stable",
		Reuse: map[string]string{"fonts": slots.Digest([]byte("fonts"))},
		Files: map[string]string{},
	}
	for name, data := range map[string]string{
		"manifest.xml":     `<PoBVersion><Version number="0.28.0"/></PoBVersion>`,
		"Launch.lua":       "-- upstream",
		"Modules/Main.lua": "-- main",
		"Data/test.dat":    "original",
	} {
		put(t, filepath.Join(source, "Core", to, name), []byte(data))
		w, err := z.Create(name)
		if err != nil {
			t.Fatal(err)
		}
		if _, err = io.WriteString(w, data); err != nil {
			t.Fatal(err)
		}
		// The unpinned data file must still be checked by the full layout digest.
		if name != "Data/test.dat" {
			spec.Files[name] = slots.Digest([]byte(data))
		}
	}
	// These files ship in the upstream portable ZIP but not in a Mac Core.
	for _, name := range []string{"Path of Building.exe", "lua.DLL", "settings.cfg", "SimpleGraphic/Fonts/Body.ttf"} {
		if _, err := z.Create(name); err != nil {
			t.Fatal(err)
		}
	}
	if err := z.Close(); err != nil {
		t.Fatal(err)
	}
	spec.SHA256 = slots.Digest(buf.Bytes())
	for _, name := range []string{"Bootstrap.lua", "Adapter/Classes.lua", "Adapter/Main.lua", "ZhCN/Dict.lua", "ZhCN/zh.lua"} {
		put(t, filepath.Join(source, "Plugins", spec.Plugin, name), []byte("-- "+name))
	}
	cfg, err := json.Marshal(slots.Table{Schema: 1, Stable: to, Versions: map[string]slots.Spec{to: spec}})
	if err != nil {
		t.Fatal(err)
	}
	put(t, filepath.Join(source, "compatibility.json"), cfg)
	if err = slots.Build(source, to, spec, spec.Plugin); err != nil {
		t.Fatal(err)
	}
	b, err := Collect(source, from, platform, int64(buf.Len()))
	if err != nil {
		t.Fatal(err)
	}
	pub, key, err := ed25519.GenerateKey(nil)
	if err != nil {
		t.Fatal(err)
	}
	raw, err := Sign(b, key)
	if err != nil {
		t.Fatal(err)
	}
	b, err = Verify(raw, platform, pub)
	if err != nil {
		t.Fatal(err)
	}
	f := Feed{Assets: source, Store: t.TempDir(), Key: pub, Platform: platform, Fonts: spec.Reuse["fonts"], Transport: mockTransport(func(req *http.Request) (*http.Response, error) {
		t.Fatalf("unexpected network request %s", req.URL)
		return nil, ErrNetwork
	})}
	return sampleUpdate{Feed: f, bundle: b, archive: buf.Bytes(), signed: raw, source: source,
		cache: filepath.Join(f.root(), "Cache", spec.SHA256+".part"), key: key}
}

func (s sampleUpdate) prepare(t *testing.T) {
	t.Helper()
	if err := s.Prepare(context.Background(), s.bundle, func(string, int) {}); err != nil {
		t.Fatal(err)
	}
	if l, err := slots.Verify(s.Store, s.bundle.Layout); err != nil || l.Engine != "0.28.0" {
		t.Fatalf("staged %q: %v", l.Engine, err)
	}
}

func (s sampleUpdate) noRuntime(t *testing.T) {
	t.Helper()
	if _, err := os.Lstat(slots.Dir(s.Store, s.bundle.Layout)); !os.IsNotExist(err) {
		t.Fatalf("unexpected runtime after failed update: %v", err)
	}
}

func TestFeedCheckTrust(t *testing.T) {
	s := sample(t)
	ctx := context.Background()
	from := s.bundle.From
	path := filepath.Join(s.root(), "Inbox", Name(from, s.Platform))
	put(t, path, s.signed)
	if b, raw, err := s.Check(ctx, from); err != nil || b.Layout != s.bundle.Layout || !bytes.Equal(raw, s.signed) {
		t.Fatalf("offline metadata: %v", err)
	}
	if _, err := Verify(s.signed, "windows-amd64", s.Key); !errors.Is(err, ErrInvalid) {
		t.Fatalf("accepted wrong platform: %v", err)
	}
	if _, err := Verify(s.signed, s.Platform, make(ed25519.PublicKey, ed25519.PublicKeySize)); !errors.Is(err, ErrInvalid) {
		t.Fatalf("accepted untrusted key: %v", err)
	}
	tampered := bytes.Replace(s.signed, []byte(from), []byte("0.25.0"), 1)
	if _, err := Verify(tampered, s.Platform, s.Key); !errors.Is(err, ErrInvalid) {
		t.Fatalf("accepted tampered signature: %v", err)
	}
	put(t, path, tampered)
	if _, _, err := s.Check(ctx, from); !errors.Is(err, ErrInvalid) {
		t.Fatalf("accepted changed metadata: %v", err)
	}
	// A signed payload must also pass version policy independently of the signer.
	for _, version := range []string{"0.28.0", "0.29.0"} {
		b := *s.bundle
		b.From = version
		if _, err := Sign(&b, s.key); !errors.Is(err, ErrInvalid) {
			t.Fatalf("signed non-upgrade from %s: %v", version, err)
		}
		payload, err := json.Marshal(b)
		if err != nil {
			t.Fatal(err)
		}
		raw, err := json.Marshal(envelope{Payload: payload, Signature: ed25519.Sign(s.key, message(payload))})
		if err != nil {
			t.Fatal(err)
		}
		if _, err = Verify(raw, s.Platform, s.Key); !errors.Is(err, ErrInvalid) {
			t.Fatalf("accepted non-upgrade from %s: %v", version, err)
		}
	}
}

func TestRejectIncompatibleMacFonts(t *testing.T) {
	s := sample(t)
	s.Fonts = slots.Digest([]byte("different fonts"))
	ctx := context.Background()
	s.Transport = mockTransport(func(*http.Request) (*http.Response, error) {
		return reply(200, s.signed), nil
	})
	if _, _, err := s.Check(ctx, s.bundle.From); !errors.Is(err, ErrInvalid) {
		t.Fatalf("incompatible remote metadata: %v", err)
	}
	put(t, s.Receipt(s.bundle.Layout), s.signed)
	if _, _, err := s.Read(s.Receipt(s.bundle.Layout)); !errors.Is(err, ErrInvalid) {
		t.Fatalf("incompatible local receipt: %v", err)
	}
	s.Source = s.source
	if err := s.Prepare(ctx, s.bundle, func(string, int) {}); !errors.Is(err, ErrInvalid) {
		t.Fatalf("incompatible installation: %v", err)
	}
	s.noRuntime(t)
}

func TestFeedMetadataMirror(t *testing.T) {
	s := sample(t)
	for _, tc := range []struct {
		name string
		code int
		want error
	}{
		{"mirror", 200, nil}, {"missing", 404, ErrMissing}, {"unavailable", 503, ErrNetwork}, {"wrong-source", 200, ErrInvalid},
	} {
		t.Run(tc.name, func(t *testing.T) {
			from := s.bundle.From
			if tc.name == "wrong-source" {
				from = "0.27.0"
			}
			s.Transport = mockTransport(func(r *http.Request) (*http.Response, error) {
				if r.URL.Scheme != "https" || !strings.HasSuffix(r.URL.Path, "/"+Name(from, s.Platform)) {
					t.Fatalf("unexpected feed %s", r.URL)
				}
				switch r.URL.Host {
				case "raw.githubusercontent.com":
					return nil, io.ErrUnexpectedEOF
				case "gitee.com":
					return reply(tc.code, s.signed), nil
				default:
					t.Fatalf("unexpected host %q", r.URL.Host)
					return nil, ErrNetwork
				}
			})
			b, raw, err := s.Check(context.Background(), from)
			if !errors.Is(err, tc.want) || (err == nil && (b.Layout != s.bundle.Layout || !bytes.Equal(raw, s.signed))) {
				t.Fatalf("feed check: %v", err)
			}
		})
	}
}

func TestPrepareResumeAcrossMirrors(t *testing.T) {
	for _, result := range []string{"resume", "restart-on-200"} {
		t.Run(result, func(t *testing.T) {
			s := sample(t)
			offset := len(s.archive) / 3
			calls := 0
			s.Transport = mockTransport(func(r *http.Request) (*http.Response, error) {
				calls++
				if r.Header.Get("Accept-Encoding") != "identity" || !strings.HasSuffix(r.URL.Path, "/v0.28.0/"+Archive) {
					t.Fatalf("unexpected download %s", r.URL)
				}
				start := r.Header.Get("Range")
				if calls == 1 {
					if start != "" || r.URL.Host != "github.com" {
						t.Fatalf("initial request %s %q", r.URL, start)
					}
					res := reply(200, s.archive[:offset])
					res.ContentLength = s.bundle.Size // connection closed mid-transfer
					return res, nil
				}
				if start != fmt.Sprintf("bytes=%d-", offset) {
					t.Fatalf("incorrect range %q", start)
				}
				if calls == 2 {
					if r.URL.Host != "downloads.sourceforge.net" {
						t.Fatalf("no mirror fallback: %s", r.URL)
					}
					res := reply(206, s.archive[offset:])
					res.Header.Set("Content-Range", "bytes 0-1/2") // never append a conflicting range
					return res, nil
				}
				if result == "restart-on-200" {
					return reply(200, s.archive), nil
				}
				res := reply(206, s.archive[offset:])
				res.Header.Set("Content-Range", fmt.Sprintf("bytes %d-%d/%d", offset, s.bundle.Size-1, s.bundle.Size))
				return res, nil
			})
			s.prepare(t)
			got, err := os.ReadFile(s.cache)
			if calls != 3 || err != nil || !bytes.Equal(got, s.archive) {
				t.Fatalf("cache after %d calls: %v", calls, err)
			}
		})
	}
}

func TestPrepareInterruptedAndCorrupt(t *testing.T) {
	s := sample(t)
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	offset := len(s.archive) / 2
	s.Transport = mockTransport(func(r *http.Request) (*http.Response, error) {
		res := reply(200, s.archive[:offset])
		res.ContentLength = s.bundle.Size
		return res, nil
	})
	if err := s.Prepare(ctx, s.bundle, func(status string, _ int) {
		if status == "downloading" {
			cancel()
		}
	}); !errors.Is(err, context.Canceled) {
		t.Fatalf("cancel: %v", err)
	}
	s.noRuntime(t)
	if got, err := os.ReadFile(s.cache); err != nil || !bytes.Equal(got, s.archive[:offset]) {
		t.Fatalf("lost partial download: %v", err)
	}
	bad := bytes.Repeat([]byte{'x'}, len(s.archive))
	calls := 0
	s.Transport = mockTransport(func(r *http.Request) (*http.Response, error) {
		calls++
		want := ""
		if calls == 1 {
			want = fmt.Sprintf("bytes=%d-", offset)
		}
		if start := r.Header.Get("Range"); start != want {
			t.Fatalf("range after retry %q, expected %q", start, want)
		}
		return reply(200, bad), nil
	})
	if err := s.Prepare(context.Background(), s.bundle, func(string, int) {}); !errors.Is(err, ErrInvalid) {
		t.Fatalf("accepted corrupt archive: %v", err)
	}
	s.noRuntime(t)
	if _, err := os.Lstat(s.cache); !os.IsNotExist(err) {
		t.Fatalf("bad download retained: %v", err)
	}
}

func TestPrepareMacExtractedPortable(t *testing.T) {
	s := sample(t)
	s.Source = t.TempDir()
	z, err := zip.NewReader(bytes.NewReader(s.archive), int64(len(s.archive)))
	if err != nil {
		t.Fatal(err)
	}
	core := filepath.Join(s.Source, "Core", "0.28.0")
	if err := os.CopyFS(core, z); err != nil {
		t.Fatal(err)
	}
	s.prepare(t) // no network or cached archive available
	if _, err := os.Stat(filepath.Join(core, "SimpleGraphic", "Fonts", "Body.ttf")); err != nil {
		t.Fatalf("original portable tree changed: %v", err)
	}
	// Filtering is specific to macOS. Keep the Windows engine and its fonts.
	dst := t.TempDir()
	if err := os.CopyFS(dst, localCoreFS{FS: os.DirFS(core)}); err != nil {
		t.Fatal(err)
	}
	for _, entry := range z.File {
		if _, err := os.Stat(filepath.Join(dst, entry.Name)); err != nil {
			t.Fatal(err)
		}
	}
}

func TestPrepareOffline(t *testing.T) {
	for _, mode := range []string{"updated-in-place", "archive-after-invalid-core", "cache-after-invalid-archive", "corrupt-adapter"} {
		t.Run(mode, func(t *testing.T) {
			s := sample(t)
			inbox := filepath.Join(s.root(), "Inbox", Archive)
			switch mode {
			case "updated-in-place":
				s.Source = s.source
				if err := os.Rename(filepath.Join(s.Source, "Core", "0.28.0"), filepath.Join(s.Source, "Core", s.bundle.From)); err != nil {
					t.Fatal(err)
				}
			case "archive-after-invalid-core":
				s.Source = s.source
				put(t, filepath.Join(s.Source, "Core", "0.28.0", "Data/test.dat"), []byte("changed"))
				put(t, inbox, s.archive)
			case "cache-after-invalid-archive":
				put(t, inbox, bytes.Repeat([]byte{'x'}, len(s.archive)))
				put(t, s.cache, s.archive)
			case "corrupt-adapter":
				s.bundle.Plugins = []byte("invalid zip")
				put(t, inbox, s.archive)
				if err := s.Prepare(context.Background(), s.bundle, func(string, int) {}); err == nil {
					t.Fatal("accepted broken adapter")
				}
				s.noRuntime(t)
				return
			}
			s.prepare(t)
		})
	}
}

func TestReuseInstalledAssets(t *testing.T) {
	s := sample(t)
	b := s.bundle
	if b.Local["ZhCN/Dict.lua"] == "" {
		t.Fatal("dictionary not pinned")
	}
	z, err := zip.NewReader(bytes.NewReader(b.Plugins), int64(len(b.Plugins)))
	if err != nil {
		t.Fatal(err)
	}
	for _, entry := range z.File {
		if staticAsset.MatchString(entry.Name) {
			t.Fatal("distributed local asset", entry.Name)
		}
	}
	put(t, filepath.Join(s.source, "Plugins", "1.8.0", "ZhCN", "Dict.lua"), []byte("changed"))
	put(t, s.cache, s.archive)
	if err = s.Prepare(context.Background(), b, func(string, int) {}); !errors.Is(err, ErrInvalid) {
		t.Fatalf("invalid local asset: %v", err)
	}
}
