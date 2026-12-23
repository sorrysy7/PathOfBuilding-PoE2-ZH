package main

import (
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

const testBody = "abcdefghij"

func cacheFixture(t *testing.T) (source, string, string) {
	t.Helper()
	s := prepareFixture("file.zip", testBody)
	root := filepath.Join(t.TempDir(), "PoB2-ZH", "Downloads")
	return s, root, filepath.Join(root, s.checksum, s.name)
}
func serveDownload(t *testing.T, h http.HandlerFunc, attempts int) downloader {
	t.Helper()
	server := httptest.NewTLSServer(h)
	t.Cleanup(server.Close)
	return downloader{client: server.Client(), attempts: attempts, idle: 3 * time.Second,
		origins: func(source) []origin {
			return []origin{{server.URL + "/download", "application/octet-stream"}, {server.URL + "/backup", "*/*"}}
		}}
}

func TestDownloadRestartAndReinstall(t *testing.T) {
	s, root, cache := cacheFixture(t)
	var count atomic.Int32
	d := serveDownload(t, func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Accept-Encoding") != "identity" {
			t.Error("unexpected encoding")
		}
		switch count.Add(1) {
		case 1:
			if r.Header.Get("Range") != "" {
				t.Error("unexpected range")
			}
			w.Header().Set("Content-Length", "10")
			fmt.Fprint(w, "abcd")
		case 2:
			if r.Header.Get("Range") != "bytes=4-" {
				t.Error("missing range")
			}
			w.Header().Set("Content-Range", "bytes 4-9/10")
			w.WriteHeader(206)
			fmt.Fprint(w, "efghij")
		default:
			t.Error("unexpected request")
		}
	}, 1)
	temp := t.TempDir()
	if _, err := s.cached(root, temp, false, d); err == nil {
		t.Fatal("accepted interrupted connection")
	}
	checkMaterial(t, cache+".part", "abcd")
	for _, p := range []string{cache, filepath.Join(temp, s.name)} {
		if _, err := os.Lstat(p); !os.IsNotExist(err) {
			t.Fatal("published a partial", p)
		}
	}
	if _, err := s.cached(root, t.TempDir(), true, d); err == nil {
		t.Fatal("offline accepted incomplete cache")
	}
	staged, err := s.cached(root, t.TempDir(), false, d)
	if err != nil {
		t.Fatal(err)
	}
	checkMaterial(t, staged, testBody)
	if err := os.WriteFile(staged, []byte("user changes"), 0600); err != nil {
		t.Fatal(err)
	}
	checkMaterial(t, cache, testBody)
	if _, err := os.Lstat(cache + ".part"); !os.IsNotExist(err) {
		t.Fatal("stale partial")
	}
	for _, offline := range []bool{false, true} {
		p, err := s.cached(root, t.TempDir(), offline, d)
		if err != nil {
			t.Fatal(err)
		}
		checkMaterial(t, p, testBody)
	}
	if count.Load() != 2 {
		t.Fatal(count.Load())
	}
}

func TestDownloadFailureAndFallback(t *testing.T) {
	for _, test := range []string{"dropped", "ignored", "416", "corrupt-prefix", "wrong-hash", "bad-range", "too-many", "timeout"} {
		t.Run(test, func(t *testing.T) {
			s, root, cache := cacheFixture(t)
			prefix := "abcd"
			if test == "corrupt-prefix" {
				prefix = "bad!"
			}
			if err := write(cache+".part", []byte(prefix), 0600); err != nil {
				t.Fatal(err)
			}
			var calls atomic.Int32
			d := serveDownload(t, func(w http.ResponseWriter, r *http.Request) {
				num := calls.Add(1)
				want := "bytes=4-"
				if num == 1 {
					if r.URL.Path != "/download" {
						t.Error(r.URL.Path)
					}
				} else if num == 2 {
					if r.URL.Path != "/backup" || r.Header.Get("Accept") != "*/*" {
						t.Error("did not change sources")
					}
					switch test {
					case "dropped":
						want = "bytes=6-"
					case "corrupt-prefix", "wrong-hash":
						want = ""
					}
				} else if test == "416" && num == 3 {
					want = ""
				} else {
					t.Errorf("unexpected request %d", num)
				}
				if got := r.Header.Get("Range"); got != want {
					t.Errorf("request %d range %q want %q", num, got, want)
				}
				if num == 1 {
					switch test {
					case "dropped":
						w.Header().Set("Content-Range", "bytes 4-9/10")
						w.Header().Set("Content-Length", "6")
						w.WriteHeader(206)
						fmt.Fprint(w, "ef")
						return
					case "timeout":
						w.Header().Set("Content-Length", "10")
						w.WriteHeader(200)
						w.(http.Flusher).Flush()
						select {
						case <-r.Context().Done():
						case <-time.After(time.Second * 4):
							t.Error("timeout failed")
						}
						return
					case "ignored":
						fmt.Fprint(w, testBody)
						return
					case "bad-range":
						w.Header().Set("Content-Range", "bytes 5-9/10")
						w.WriteHeader(206)
						fmt.Fprint(w, "fghij")
						return
					case "wrong-hash":
						w.Header().Set("Content-Range", "bytes 4-9/10")
						w.WriteHeader(206)
						fmt.Fprint(w, "xxxxxx")
						return
					case "too-many":
						w.Header().Set("Content-Range", "bytes 4-9/10")
						w.WriteHeader(206)
						w.(http.Flusher).Flush()
						fmt.Fprint(w, "efghij!")
						return
					}
				}
				if test == "416" && want != "" {
					w.WriteHeader(416)
					return
				}
				switch want {
				case "":
					fmt.Fprint(w, testBody)
				case "bytes=4-":
					w.Header().Set("Content-Range", "bytes 4-9/10")
					w.WriteHeader(206)
					fmt.Fprint(w, "efghij")
				case "bytes=6-":
					w.Header().Set("Content-Range", "bytes 6-9/10")
					w.WriteHeader(206)
					fmt.Fprint(w, "ghij")
				}
			}, 3)
			if test == "timeout" {
				d.idle = 400 * time.Millisecond
			}
			p, err := s.cached(root, t.TempDir(), false, d)
			if err != nil {
				t.Fatal(err)
			}
			checkMaterial(t, p, testBody)
			checkMaterial(t, cache, testBody)
		})
	}
}

func TestCacheIntegrityAndRecovery(t *testing.T) {
	s, root, cache := cacheFixture(t)
	var calls atomic.Int32
	d := serveDownload(t, func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		if r.Header.Get("Range") != "" {
			t.Error("bad cache reused")
		}
		fmt.Fprint(w, testBody)
	}, 1)
	if err := write(cache+".part", []byte(testBody), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := s.cached(root, t.TempDir(), true, d); err != nil {
		t.Fatal(err)
	}
	checkMaterial(t, cache, testBody)
	if err := os.WriteFile(cache, []byte("xxxxxxxxxx"), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := s.cached(root, t.TempDir(), true, d); !errors.Is(err, errIntegrity) {
		t.Fatal(err)
	}
	if calls.Load() != 0 {
		t.Fatal("network use in offline mode")
	}
	p, err := s.cached(root, t.TempDir(), false, d)
	if err != nil {
		t.Fatal(err)
	}
	if calls.Load() != 1 {
		t.Fatal("wrong repairs", calls.Load())
	}
	checkMaterial(t, p, testBody)
	checkMaterial(t, cache, testBody)
}

func TestCacheLockAndDirectoryLink(t *testing.T) {
	s, root, cache := cacheFixture(t)
	if err := os.MkdirAll(filepath.Dir(cache), 0700); err != nil {
		t.Fatal(err)
	}
	lock, err := lockDownload(cache + ".lock")
	if err != nil {
		t.Fatal(err)
	}
	defer lock.Close()
	if _, err := s.cached(root, t.TempDir(), false, downloader{}); err == nil {
		t.Fatal("did not respect lock")
	}
	alias := filepath.Join(t.TempDir(), "alias")
	if err := os.Symlink(root, alias); err != nil {
		t.Skip(err)
	}
	if _, err := cacheFolder(alias, "test"); err == nil {
		t.Fatal("accepted linked directory")
	}
}

func TestContentRangeValidation(t *testing.T) {
	for _, value := range []string{"", "bytes 4-10/10", "bytes 4-9/11", "bytes 3-9/10", "bytes 4-3/10", "bytes 4-9/*", "bytes 4-9/10,3", "BYTES 4-9/10"} {
		resp := &http.Response{Header: make(http.Header), StatusCode: 206, ContentLength: -1}
		resp.Header.Set("Content-Range", value)
		if _, err := responseSize(resp, 4, 10); err == nil {
			t.Error("accepted", value)
		}
	}
	for _, field := range []string{"Content-Length", "Content-Encoding", "Content-Type", "Content-Range"} {
		resp := &http.Response{Header: make(http.Header), StatusCode: 200, ContentLength: 10}
		resp.Header.Set(field, "text/html; charset=utf-8")
		if field == "Content-Length" {
			resp.ContentLength = 9
		}
		if _, err := responseSize(resp, 4, 10); err == nil {
			t.Error("accepted", field)
		}
	}
}

func TestDownloadDestinations(t *testing.T) {
	files, _ := materialsFor("both")
	for _, s := range files {
		sites := s.origins()
		if s.limit <= 0 || len(s.checksum) != 64 || len(sites) < 2 || sites[0].url != s.url {
			t.Fatal(s)
		}
		for _, site := range sites {
			u, err := url.Parse(site.url)
			if err != nil || checkRedirect(&http.Request{URL: u}, nil) != nil || !strings.HasPrefix(site.url, "https://") {
				t.Fatal(site, err)
			}
		}
	}
	for _, dest := range []string{"http://github.com", "https://github.com.invalid", "https://foo@github.com", "https://baddl.sourceforge.net"} {
		u, _ := url.Parse(dest)
		if checkRedirect(&http.Request{URL: u}, nil) == nil {
			t.Fatal(dest)
		}
	}
}

// Explicit network smoke test. Request the entire small catalogs, but only
// the last 256 KiB of each large file. Validate the completed files against
// the same pinned digests used during an installation.
func TestReadOnlyLiveInstallSources(t *testing.T) {
	dir := os.Getenv("POB_TEST_DOWNLOADS_LIVE")
	if dir == "" {
		t.Skip("set POB_TEST_DOWNLOADS_LIVE to an originals directory")
	}
	files, _ := materialsFor("both")
	for _, s := range files {
		for _, site := range s.origins() {
			u, err := url.Parse(site.url)
			if err != nil {
				t.Fatal(err)
			}
			t.Run(s.name+"/"+u.Hostname(), func(t *testing.T) {
				f, err := lockDownload(filepath.Join(t.TempDir(), "test.part"))
				if err != nil {
					t.Fatal(err)
				}
				defer f.Close()
				if s.limit > 5<<20 {
					original, err := openMaterial(filepath.Join(dir, s.name))
					if err != nil {
						t.Fatal(err)
					}
					defer original.Close()
					if _, err = io.CopyN(f, original, s.limit-(256<<10)); err != nil {
						t.Fatal(err)
					}
				}
				d := installerDownload
				d.attempts = 1
				d.origins = func(source) []origin { return []origin{site} }
				if err := d.fill(s, f, false); err != nil {
					t.Fatal(err)
				}
			})
		}
	}
}
