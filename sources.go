package main

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"time"
)

type source struct {
	name, url, checksum string
	limit               int64
}

var portable = source{"PathOfBuildingCommunity-PoE2-Portable.zip",
	"https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/download/v0.26.0/PathOfBuildingCommunity-PoE2-Portable.zip",
	"4dfb354faa4be433d7de7b48478b406c591117d24daab57d10a6db9d0ff96358", 421640197}
var macDMG = source{"PathOfBuilding-Mac-PoE2.dmg",
	"https://github.com/stevschmid/PathOfBuilding-Mac/releases/download/mac-v0.1.4/PathOfBuilding-Mac-PoE2.dmg",
	"6a2dd58ee842969d830fafd447bf3e95b5cb0845eea6c8b6e52877bbddd9d676", 286598962}

const translationURL = "https://raw.githubusercontent.com/woolkingx/PathOfBuilding-PoE2-i18n/8bca2c7351c7f18cd8eb4b5ba345e0b49f3c11ed/locale/zh_TW/LC_MESSAGES/"

var catalogOrder = []string{"stats", "items", "passives", "skills", "pob"}
var catalogHashes = map[string]string{
	"pob":      "da05971a619cef18f63e8ca71bcf59b573a73d2f26ecbea8bfbe5595464d5719",
	"stats":    "ce6a596ed0c91a9be713ffaedbd9246c27267a5eb27e4a994725708c2376b612",
	"skills":   "b1575f28cc4bec0ab4e88b6bde90b5824cc9bf80ceacc284472c707159420239",
	"passives": "12bd8d18ed815e5a0d865c59d109cb49bd007743cee991e5319184988b538e34",
	"items":    "f3d07d1168f0316d91d2ecaa7386b550ebeba546ed22e11d6a1bda90ad092ac6",
}

func catalog(k string) source {
	return source{k + ".po", translationURL + k + ".po", catalogHashes[k], 5 << 20}
}

var client = &http.Client{Timeout: 90 * time.Minute, CheckRedirect: func(req *http.Request, via []*http.Request) error {
	if req.URL.Scheme != "https" || len(via) > 8 {
		return fmt.Errorf("拒绝非 HTTPS 或过多重定向")
	}
	return nil
}}

func (s source) stream(from io.Reader, to io.Writer) error {
	h := sha256.New()
	n, err := io.Copy(io.MultiWriter(h, to), io.LimitReader(from, s.limit+1))
	if err != nil {
		return err
	}
	if n > s.limit || hex.EncodeToString(h.Sum(nil)) != s.checksum {
		return fmt.Errorf("%s 的 SHA-256 校验失败，停止安装。请从上游重新取得指定版本。", s.name)
	}
	return nil
}

type progress struct {
	read int64
	next int64
}

func (p *progress) Write(b []byte) (int, error) {
	p.read += int64(len(b))
	if p.read >= p.next {
		fmt.Printf("  已接收 %.0f MiB\n", float64(p.read)/(1<<20))
		p.next += 32 << 20
	}
	return len(b), nil
}
func (s source) materialize(dir, temp string, offline bool) (string, error) {
	// Check supplied originals as strictly as downloaded files. Use only the private staged copy.
	local := filepath.Join(dir, s.name)
	target := filepath.Join(temp, s.name)
	out, err := os.OpenFile(target, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if err != nil {
		return "", err
	}
	defer out.Close()
	input, err := os.Open(local)
	if err == nil {
		defer input.Close()
		fmt.Println("校验本地文件", s.name)
		err = s.stream(input, out)
	} else if !os.IsNotExist(err) || offline {
		return "", fmt.Errorf("缺少或无法读取 %s: %w", s.name, err)
	} else {
		fmt.Println("下载并校验", s.url)
		var last error
		for i := 0; i < 3; i++ {
			if i > 0 {
				fmt.Println("连接中断，正在重试…")
				time.Sleep(time.Duration(i) * time.Second)
				if e := out.Truncate(0); e != nil {
					return "", e
				}
				if _, e := out.Seek(0, io.SeekStart); e != nil {
					return "", e
				}
			}
			resp, e := client.Get(s.url)
			if e != nil {
				last = e
				continue
			}
			if resp.StatusCode != http.StatusOK {
				resp.Body.Close()
				last = fmt.Errorf("HTTP %s", resp.Status)
				if resp.StatusCode < 500 {
					break
				}
				continue
			}
			last = s.stream(io.TeeReader(resp.Body, &progress{next: 32 << 20}), out)
			resp.Body.Close()
			if last == nil {
				break
			}
		}
		err = last
	}
	if err != nil {
		return "", fmt.Errorf("%s: %w", s.name, err)
	}
	if err = out.Close(); err != nil {
		return "", err
	}
	return target, nil
}
