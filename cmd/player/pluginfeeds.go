package main

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"encoding/json"
	"io"
	"net/http"
	"time"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/pluginpack"
	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

const (
	giteePluginFeed    = "https://gitee.com/api/v5/repos/seanqinrhonin/PathOfBuilding-PoE2-ZH/contents/"
	githubPluginFeed   = "https://raw.githubusercontent.com/sorrysy7/PathOfBuilding-PoE2-ZH/refs/heads/plugin-updates/"
	jsDelivrPluginFeed = "https://cdn.jsdelivr.net/gh/sorrysy7/PathOfBuilding-PoE2-ZH@plugin-updates/"
	stableContract     = "5bb0d59f0af37975d971b2041d09c26748a0fe022fddf38f2b00cbaf40033eeb"
	stableR3           = "41bc5f4474677fb4d8b06c3579f8bf9ee88ed16c729128f8e49311d14ef82f2d"
)

// An offline installation bundles the r3 sources without creating a user
// update history. Never install an older download over them. This floor
// supplements Highest; it does not affect local rollback or recovery.
func downloadFloor(target pluginpack.Target, key ed25519.PublicKey, r revision) string {
	if target != (pluginpack.Target{Engine: "0.26.0", Host: "1.7.0", ABI: slots.ABI, Contract: stableContract}) || !key.Equal(pluginpack.PublicKey()) {
		return ""
	}
	if r.Number < 3 {
		return "old"
	}
	if r.Number == 3 && r.Hash != stableR3 {
		return "conflict"
	}
	return ""
}

// No endpoint is supplied by a server. Gitee's download_url and other
// metadata are ignored. The exact decoded bytes must pass pluginpack.Verify.
func readPluginFeed(ctx context.Context, rt http.RoundTripper, name, feed string) ([]byte, string) {
	url, limit := feed+name, int64(pluginpack.MaxSize)
	switch feed {
	case giteePluginFeed:
		url += "?ref=plugin-updates"
		limit = 6 << 20 // base64 and the bounded file metadata
	case githubPluginFeed, jsDelivrPluginFeed:
	default:
		return nil, "invalid"
	}
	client := http.Client{Transport: rt, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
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
	if resp.ContentLength > limit {
		return nil, "invalid"
	}
	b, err := io.ReadAll(io.LimitReader(resp.Body, limit+1))
	if err != nil {
		return nil, "network"
	}
	if int64(len(b)) > limit {
		return nil, "invalid"
	}
	if feed == giteePluginFeed {
		// Gitee also returns HTTP 200 and an empty directory listing when a
		// new engine/host pair has no published plugin snapshot yet.
		if bytes.Equal(bytes.TrimSpace(b), []byte("[]")) {
			return nil, "missing"
		}
		var file struct {
			Type, Encoding, Name, Path string
			Size                       int
			Content                    []byte
		}
		if json.Unmarshal(b, &file) != nil || file.Type != "file" || file.Encoding != "base64" ||
			file.Name != name || file.Path != name ||
			file.Size != len(file.Content) || file.Size > pluginpack.MaxSize || file.Size <= 0 {
			return nil, "invalid"
		}
		b = file.Content
	}
	return b, ""
}

func (a *addons) downloadPlugins(ctx context.Context, name string) ([]byte, string) {
	return a.selectPluginFeed(ctx, name, nil)
}

// A still-valid mirror can be stale. Check the primary upstream with a
// shorter deadline after a valid mirror result. Reserve time for jsDelivr
// only if both sources fail to supply a usable revision. The main loop
// rechecks the selected candidate and local revision guard in accept.
func (a *addons) selectPluginFeed(ctx context.Context, name string, rt http.RoundTripper) ([]byte, string) {
	if name != a.target.Engine+"-"+a.target.Host+".json" {
		return nil, "invalid"
	}
	deadline, cancel := context.WithTimeout(ctx, 25*time.Second)
	defer cancel()
	var chosen []byte
	var best revision
	highest := a.state.Highest
	issue := ""
	failure := "missing"
	for _, feed := range []string{giteePluginFeed, githubPluginFeed, jsDelivrPluginFeed} {
		if ctx.Err() != nil {
			return nil, "network"
		}
		timeout := 25 * time.Second
		switch feed {
		case giteePluginFeed:
			timeout = 8 * time.Second
		case githubPluginFeed:
			timeout = 9 * time.Second
			if chosen != nil && issue == "" {
				timeout = 4 * time.Second
			}
		}
		// A signed conflict is terminal. A stale revision can still be
		// replaced with a newer, independently verified CDN response.
		if feed == jsDelivrPluginFeed && chosen != nil && issue != "old" {
			break
		}
		attempt, stop := context.WithTimeout(deadline, timeout)
		data, status := readPluginFeed(attempt, rt, name, feed)
		stop()
		if ctx.Err() != nil {
			return nil, "network"
		}
		if status != "" {
			if status == "invalid" || failure == "missing" {
				failure = status
			}
			continue
		}
		if chosen != nil && bytes.Equal(chosen, data) {
			continue
		}
		b, err := pluginpack.Verify(data, a.target, a.key)
		if err != nil {
			failure = "invalid"
			continue
		}
		if b.Revision == best.Number {
			return nil, "conflict"
		}
		if b.Revision > best.Number {
			chosen, best = data, revision{b.Revision, slots.Digest(data)}
			issue = downloadFloor(a.target, a.key, best)
			if issue == "" && best.Number < highest.Number {
				issue = "old"
			} else if best.Number == highest.Number && best.Hash != highest.Hash {
				issue = "conflict"
			}
		}
	}
	if chosen != nil {
		if issue != "" {
			return nil, issue
		}
		return chosen, ""
	}
	return nil, failure
}
