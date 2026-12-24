package main

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"net/http"
	"os"
	"testing"
	"time"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/pluginpack"
	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

const testPluginName = "0.26.0-1.7.0.json"

type feedTransport func(*http.Request) (*http.Response, error)

func (f feedTransport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }
func feedReply(status int, body []byte) *http.Response {
	return &http.Response{StatusCode: status, ContentLength: int64(len(body)), Body: io.NopCloser(bytes.NewReader(body)), Header: make(http.Header)}
}
func giteeFile(t *testing.T, body []byte) []byte {
	t.Helper()
	data, err := json.Marshal(map[string]any{"path": testPluginName, "name": testPluginName, "content": body, "encoding": "base64", "type": "file", "size": len(body), "download_url": "https://must-not-follow.invalid/trap"})
	if err != nil {
		t.Fatal(err)
	}
	return data
}
func TestPluginMirrorSelection(t *testing.T) {
	p := newPilot(t)
	first, next, different := p.sign(1, ""), p.sign(2, ""), p.sign(2, "conflict")
	one, two := giteeFile(t, first), giteeFile(t, next)
	corrupt := bytes.Clone(next)
	corrupt[len(corrupt)/2] ^= 1
	for _, tt := range []struct {
		name           string
		mirror, origin []byte
		want           []byte
		status         string
	}{
		{"both", two, next, next, ""},
		{"mirror behind", one, next, next, ""},
		{"origin behind", two, first, next, ""},
		{"mirror unavailable", nil, next, next, ""},
		{"origin unavailable", two, nil, next, ""},
		{"invalid signature mirror", giteeFile(t, corrupt), next, next, ""},
		{"invalid signature primary", two, corrupt, next, ""},
		{"HTML login page", []byte("<html>"), next, next, ""},
		{"bad Gitee path", bytes.ReplaceAll(one, []byte(testPluginName), []byte("other")), next, next, ""},
		{"signed conflict", two, different, nil, "conflict"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			calls := 0
			rt := feedTransport(func(req *http.Request) (*http.Response, error) {
				if req.Method != "GET" || req.Header.Get("Cache-Control") != "no-cache" || req.Header.Get("Authorization") != "" || req.Header.Get("Cookie") != "" {
					t.Fatal("unexpected request")
				}
				calls++
				deadline, ok := req.Context().Deadline()
				if !ok || time.Until(deadline) > 25*time.Second {
					t.Fatal("unbounded request")
				}
				data := tt.origin
				if calls == 1 {
					if req.URL.String() != giteePluginFeed+testPluginName+"?ref=plugin-updates" || time.Until(deadline) > 8*time.Second {
						t.Fatal(req.URL)
					}
					data = tt.mirror
				} else if calls != 2 || req.URL.String() != githubPluginFeed+testPluginName || time.Until(deadline) > 9*time.Second {
					t.Fatal(req.URL)
				}
				if data == nil {
					return nil, context.DeadlineExceeded
				}
				return feedReply(200, data), nil
			})
			got, status := p.selectPluginFeed(context.Background(), testPluginName, rt)
			if !bytes.Equal(got, tt.want) || status != tt.status || calls != 2 || p.state.Pending != nil {
				t.Fatalf("calls=%d status=%q size=%d", calls, status, len(got))
			}
		})
	}
}
func TestPluginCDNFallback(t *testing.T) {
	p := newPilot(t)
	first, next := p.sign(1, ""), p.sign(2, "")
	highest := revision{2, slots.Digest(next)}
	corrupt := bytes.Clone(next)
	corrupt[len(corrupt)/2] ^= 1
	for _, tt := range []struct {
		name                string
		mirror, origin, cdn []byte
		highest             revision
		want                []byte
		status              string
	}{
		{"Gitee 403 and GitHub offline", nil, nil, next, revision{}, next, ""},
		{"corrupt primary sources", corrupt, corrupt, next, revision{}, next, ""},
		{"all invalid", corrupt, corrupt, corrupt, revision{}, nil, "invalid"},
		{"invalid and offline", corrupt, corrupt, nil, revision{}, nil, "invalid"},
		{"offline", nil, nil, nil, revision{}, nil, "network"},
		{"CDN signature", nil, nil, corrupt, revision{}, nil, "invalid"},
		{"both behind local", first, first, next, highest, next, ""},
		{"CDN rollback", nil, nil, first, highest, nil, "old"},
		{"CDN conflict", nil, nil, p.sign(2, "different"), highest, nil, "conflict"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			p.state.Highest = tt.highest
			start := time.Now()
			calls := 0
			rt := feedTransport(func(req *http.Request) (*http.Response, error) {
				calls++
				deadline, ok := req.Context().Deadline()
				if !ok || deadline.After(start.Add(25*time.Second+100*time.Millisecond)) || req.Method != "GET" ||
					req.Header.Get("Cache-Control") != "no-cache" || req.Header.Get("Authorization") != "" || req.Header.Get("Cookie") != "" {
					t.Fatal("unexpected request or deadline")
				}
				switch calls {
				case 1:
					if req.URL.String() != giteePluginFeed+testPluginName+"?ref=plugin-updates" || time.Until(deadline) > 8*time.Second {
						t.Fatal(req.URL)
					}
					if tt.mirror == nil {
						return feedReply(http.StatusForbidden, nil), nil
					}
					return feedReply(200, giteeFile(t, tt.mirror)), nil
				case 2:
					if req.URL.String() != githubPluginFeed+testPluginName || time.Until(deadline) > 9*time.Second {
						t.Fatal(req.URL)
					}
					if tt.origin == nil {
						return nil, context.DeadlineExceeded
					}
					return feedReply(200, tt.origin), nil
				case 3:
					if req.URL.String() != "https://cdn.jsdelivr.net/gh/sorrysy7/PathOfBuilding-PoE2-ZH@plugin-updates/"+testPluginName {
						t.Fatal(req.URL)
					}
					if tt.cdn == nil {
						return nil, context.DeadlineExceeded
					}
					return feedReply(200, tt.cdn), nil
				default:
					t.Fatal("unexpected extra request")
					return nil, context.DeadlineExceeded
				}
			})
			got, status := p.selectPluginFeed(context.Background(), testPluginName, rt)
			if !bytes.Equal(got, tt.want) || status != tt.status || calls != 3 || p.state.Pending != nil || p.state.Highest != tt.highest {
				t.Fatalf("calls=%d status=%q size=%d", calls, status, len(got))
			}
		})
	}
}

func TestPluginMirrorCancelled(t *testing.T) {
	p := newPilot(t)
	calls := 0
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	rt := feedTransport(func(req *http.Request) (*http.Response, error) {
		calls++
		cancel()
		return nil, req.Context().Err()
	})
	if _, status := p.selectPluginFeed(ctx, "../bad", rt); status != "invalid" || calls != 0 {
		t.Fatal("unexpected update path accepted")
	}
	for range 2 {
		if _, status := p.selectPluginFeed(ctx, testPluginName, rt); status != "network" || calls != 1 {
			t.Fatal("retried cancelled request")
		}
	}
}

func TestUnpublishedPluginChannel(t *testing.T) {
	rt := feedTransport(func(r *http.Request) (*http.Response, error) {
		if r.URL.Host == "gitee.com" {
			return feedReply(200, []byte("[]\n")), nil
		}
		return feedReply(404, nil), nil
	})
	p := newPilot(t)
	if _, status := p.selectPluginFeed(context.Background(), testPluginName, rt); status != "missing" {
		t.Fatal(status)
	}
}

func TestPluginMirrorRejectsInvalidFiles(t *testing.T) {
	file := giteeFile(t, []byte("x"))
	for _, body := range [][]byte{
		bytes.ReplaceAll(file, []byte(`"size":1`), []byte(`"size":2`)),
		bytes.ReplaceAll(file, []byte(`"file"`), []byte(`"dir"`)),
		bytes.ReplaceAll(file, []byte(`"eA=="`), []byte(`"??=="`)),
		bytes.ReplaceAll(file, []byte(`"base64"`), []byte(`"utf8"`)),
		giteeFile(t, make([]byte, pluginpack.MaxSize+1)),
	} {
		rt := feedTransport(func(r *http.Request) (*http.Response, error) { return feedReply(200, body), nil })
		if _, s := readPluginFeed(context.Background(), rt, testPluginName, giteePluginFeed); s != "invalid" {
			t.Fatalf("accepted malformed file, status %q", s)
		}
	}
	for _, feed := range []string{giteePluginFeed, githubPluginFeed, jsDelivrPluginFeed} {
		calls := 0
		rt := feedTransport(func(r *http.Request) (*http.Response, error) {
			calls++
			resp := feedReply(http.StatusFound, nil)
			resp.Header.Set("Location", "https://must-not-follow.invalid/trap")
			return resp, nil
		})
		if _, s := readPluginFeed(context.Background(), rt, testPluginName, feed); s != "network" || calls != 1 {
			t.Fatal("redirect followed")
		}
		rt = func(r *http.Request) (*http.Response, error) { return feedReply(404, nil), nil }
		if _, s := readPluginFeed(context.Background(), rt, testPluginName, feed); s != "missing" {
			t.Fatal("missing")
		}
		rt = func(r *http.Request) (*http.Response, error) {
			resp := feedReply(200, nil)
			resp.ContentLength = 7 << 20
			return resp, nil
		}
		if _, s := readPluginFeed(context.Background(), rt, testPluginName, feed); s != "invalid" {
			t.Fatal("size limit ignored")
		}
	}
}
func TestPluginMirrorFloor(t *testing.T) {
	p := newPilot(t)
	target := pluginpack.Target{Engine: "0.26.0", Host: "1.7.0", ABI: slots.ABI, Contract: stableContract}
	public := pluginpack.PublicKey()
	if downloadFloor(target, public, revision{2, ""}) != "old" || downloadFloor(target, public, revision{3, "other"}) != "conflict" ||
		downloadFloor(target, public, revision{3, stableR3}) != "" || downloadFloor(target, public, revision{4, "next"}) != "" ||
		downloadFloor(target, p.addons.key, revision{2, ""}) != "" {
		t.Fatal("incorrect r3 floor")
	}
	target.Host = "1.8.0"
	if downloadFloor(target, public, revision{2, ""}) != "" {
		t.Fatal("floor escaped its channel")
	}
}

// Optional smoke check of both public HTTPS endpoints. No account or profile.
func TestReadOnlyLivePluginFeeds(t *testing.T) {
	if os.Getenv("POB_TEST_MIRROR_LIVE") != "1" {
		t.Skip("opt-in read-only network check")
	}
	checkLivePluginFeeds(t, giteePluginFeed, githubPluginFeed)
}

func TestReadOnlyLivePluginCDN(t *testing.T) {
	if os.Getenv("POB_TEST_CDN_LIVE") != "1" {
		t.Skip("opt-in read-only network check")
	}
	checkLivePluginFeeds(t, jsDelivrPluginFeed, githubPluginFeed)
}

func checkLivePluginFeeds(t *testing.T, feeds ...string) {
	t.Helper()
	cfg, err := os.ReadFile("../../compatibility.json")
	if err != nil {
		t.Fatal(err)
	}
	engine, spec, err := slots.Parse(cfg)
	if err != nil {
		t.Fatal(err)
	}
	target := pluginpack.Target{Engine: engine, Host: spec.Plugin, ABI: slots.ABI, Contract: slots.Digest(cfg)}
	// The first installer for an engine ships before that engine's first
	// hotfix. Always verify the published r4 channel as well and reject any
	// difference between the two sites, including a one-sided 404.
	legacy := pluginpack.Target{Engine: "0.26.0", Host: "1.7.0", ABI: slots.ABI, Contract: stableContract}
	checkLiveTarget(t, legacy, false, feeds...)
	if legacy != target {
		checkLiveTarget(t, target, true, feeds...)
	}
}

func checkLiveTarget(t *testing.T, target pluginpack.Target, allowEmpty bool, feeds ...string) {
	t.Helper()
	key := pluginpack.PublicKey()
	var prior []byte
	missing := 0
	name := target.Engine + "-" + target.Host + ".json"
	for _, feed := range feeds {
		ctx, cancel := context.WithTimeout(context.Background(), 25*time.Second)
		body, status := readPluginFeed(ctx, nil, name, feed)
		cancel()
		if allowEmpty && status == "missing" {
			missing++
			continue
		}
		if status != "" {
			t.Fatalf("feed=%s: %s", feed, status)
		}
		b, err := pluginpack.Verify(body, target, key)
		if err != nil {
			t.Fatal(err)
		}
		digest := slots.Digest(body)
		if issue := downloadFloor(target, key, revision{b.Revision, digest}); issue != "" {
			t.Fatal(issue)
		}
		t.Logf("feed=%s verified r%d, %d modules, %d bytes, SHA-256 %s", feed, b.Revision, len(b.Files), len(body), digest)
		if prior != nil && !bytes.Equal(prior, body) {
			t.Fatal("feeds differ")
		}
		prior = body
	}
	if missing > 0 {
		if missing != len(feeds) {
			t.Fatalf("%s: missing on %d of %d sites", name, missing, len(feeds))
		}
		t.Logf("%s not published on either site, using built-in plugins", name)
	}
}
