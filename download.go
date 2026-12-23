package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"strings"
	"time"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

type origin struct{ url, accept string }

func (s source) origins() []origin {
	const binary = "application/octet-stream"
	list := []origin{{s.url, binary}}
	switch s {
	case portable:
		list = append(list,
			origin{"https://api.github.com/repos/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/assets/878573921", binary},
			origin{"https://downloads.sourceforge.net/project/path-building-poe2.mirror/v0.26.0/" + s.name, binary})
	case macDMG:
		list = append(list, origin{"https://api.github.com/repos/stevschmid/PathOfBuilding-Mac/releases/assets/538250553", binary})
	default:
		if strings.HasPrefix(s.url, translationURL) {
			list[0].accept = "*/*"
			list = append(list,
				origin{"https://cdn.jsdelivr.net/gh/woolkingx/PathOfBuilding-PoE2-i18n@" + translationRev + translationPath + s.name, "*/*"},
				origin{"https://api.github.com/repos/woolkingx/PathOfBuilding-PoE2-i18n/contents" + translationPath + s.name + "?ref=" + translationRev, "application/vnd.github.raw+json"})
		}
	}
	return list
}

func checkRedirect(req *http.Request, via []*http.Request) error {
	if len(via) > 8 || req.URL.Scheme != "https" || req.URL.User != nil {
		return errors.New("拒绝不安全或过多的重定向")
	}
	switch host := req.URL.Hostname(); host {
	case "github.com", "api.github.com", "cdn.jsdelivr.net", "downloads.sourceforge.net":
		return nil
	default:
		if strings.HasSuffix(host, ".githubusercontent.com") || strings.HasSuffix(host, ".dl.sourceforge.net") {
			return nil
		}
		return errors.New("下载地址不在允许的站点中")
	}
}

type downloader struct {
	client      *http.Client
	attempts    int
	delay, idle time.Duration
	origins     func(source) []origin
}

var errNoRange = errors.New("服务器拒绝续传请求（HTTP 416）")

var installerDownload = downloader{
	client:   &http.Client{CheckRedirect: checkRedirect, Timeout: 90 * time.Minute},
	attempts: 6, delay: time.Second, idle: 35 * time.Second, origins: source.origins,
}

// A crash may leave a complete .part file. A bad prefix cannot be detected
// until all bytes arrive. Only then discard it and request a clean file.
func (d downloader) fill(s source, f *os.File, offline bool) error {
	sites := d.origins(s)
	noRange := make(map[origin]bool)
	var last error
	for attempt := 0; ; attempt++ {
		size, err := f.Seek(0, io.SeekEnd)
		if err != nil {
			return err
		}
		if size >= s.limit {
			if _, err = f.Seek(0, io.SeekStart); err != nil {
				return err
			}
			if err = s.stream(f, io.Discard); err == nil {
				return f.Sync()
			}
			if !errors.Is(err, errIntegrity) || offline {
				return err
			}
			last = err
			fmt.Println("下载内容与指定版本不符，丢弃损坏的缓存。")
			if err = f.Truncate(0); err != nil {
				return err
			}
			size = 0
		}
		if offline {
			return fmt.Errorf("离线安装缺少完整的 %s", s.name)
		}
		if attempt >= d.attempts {
			return fmt.Errorf("已保留 %d / %d 字节。重新运行即可继续。上次失败原因 %w", size, s.limit, last)
		}
		if attempt > 0 {
			fmt.Printf("  %v，正在重试（%d/%d）…\n", last, attempt+1, d.attempts)
			time.Sleep(time.Duration(attempt) * d.delay)
		}
		site := sites[attempt%len(sites)]
		last = d.receive(s, site, f, size, !noRange[site])
		if errors.Is(last, errNoRange) {
			noRange[site] = true
		}
		// A disk or permissions failure needs user action, not another server.
		var disk *os.PathError
		if errors.As(last, &disk) {
			return last
		}
	}
}

func responseSize(resp *http.Response, offset, total int64) (int64, error) {
	if enc := resp.Header.Get("Content-Encoding"); enc != "" && !strings.EqualFold(enc, "identity") {
		return 0, errors.New("下载内容被额外编码")
	}
	if strings.HasPrefix(strings.ToLower(resp.Header.Get("Content-Type")), "text/html") {
		return 0, errors.New("收到网页而非安装文件")
	}
	length := total
	switch resp.StatusCode {
	case http.StatusRequestedRangeNotSatisfiable:
		return 0, errNoRange
	case http.StatusPartialContent:
		var start, end, size int64
		value := resp.Header.Get("Content-Range")
		_, e := fmt.Sscanf(value, "bytes %d-%d/%d", &start, &end, &size)
		if e != nil || value != fmt.Sprintf("bytes %d-%d/%d", start, end, size) || start != offset || end < start || end >= total || size != total {
			return 0, errors.New("服务器返回的续传位置或总长度不符")
		}
		length = end - start + 1
	case http.StatusOK:
		if resp.Header.Get("Content-Range") != "" {
			return 0, errors.New("完整响应带有无效范围")
		}
	default:
		return 0, fmt.Errorf("HTTP %d", resp.StatusCode)
	}
	if resp.ContentLength >= 0 && resp.ContentLength != length {
		return 0, errors.New("服务器返回的文件长度不符")
	}
	return length, nil
}

type downloadProgress struct {
	timer             *time.Timer
	idle              time.Duration
	read, total, next int64
	reportAt          time.Time
}

func (p *downloadProgress) Write(buf []byte) (int, error) {
	p.timer.Reset(p.idle)
	p.read += int64(len(buf))
	if p.read >= p.next || p.read == p.total || time.Now().After(p.reportAt) {
		fmt.Printf("  已接收 %.1f / %.1f MiB（%.1f%%）\n", float64(p.read)/(1<<20), float64(p.total)/(1<<20), 100*float64(p.read)/float64(p.total))
		p.next = p.read + (16 << 20)
		p.reportAt = time.Now().Add(4 * time.Second)
	}
	return len(buf), nil
}

func (d downloader) receive(s source, site origin, f *os.File, offset int64, allowRange bool) error {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, site.url, nil)
	if err != nil || req.URL.Scheme != "https" || req.URL.User != nil {
		return errors.New("无效的下载地址")
	}
	req.Header.Set("User-Agent", "PoB2-ZH-Installer/"+slots.ClientVersion)
	req.Header.Set("Accept-Encoding", "identity")
	req.Header.Set("Accept", site.accept)
	if offset > 0 && allowRange {
		req.Header.Set("Range", fmt.Sprintf("bytes=%d-", offset))
		fmt.Printf("续传 %s（%.1f%%）  %s\n", s.name, 100*float64(offset)/float64(s.limit), req.URL.Hostname())
	} else {
		fmt.Println("下载", s.name, req.URL.Hostname())
	}
	timer := time.AfterFunc(min(d.idle, 15*time.Second), cancel)
	defer timer.Stop()
	resp, err := d.client.Do(req)
	if err != nil {
		if ctx.Err() != nil {
			return errors.New("连接超时")
		}
		// Redirect URLs can contain temporary signed query strings.
		return fmt.Errorf("无法连接 %s", req.URL.Hostname())
	}
	defer resp.Body.Close()
	expected, err := responseSize(resp, offset, s.limit)
	if err != nil {
		return err
	}
	timer.Reset(d.idle)
	progress := &downloadProgress{timer: timer, idle: d.idle, total: s.limit, next: offset + (16 << 20), reportAt: time.Now().Add(4 * time.Second)}
	body := io.TeeReader(io.LimitReader(resp.Body, expected+1), progress)
	if resp.StatusCode == http.StatusOK && offset != 0 {
		// A server ignoring Range sends byte zero again. Never append the
		// duplicate prefix or drop a good partial if this request breaks.
		fmt.Println("  此来源不支持续传，重新接收并跳过已有部分。")
		if _, err = io.CopyN(io.Discard, body, offset); err != nil {
			return errors.New("重新接收时连接中断")
		}
		expected -= offset
	} else {
		progress.read = offset
	}
	if _, err = f.Seek(offset, io.SeekStart); err != nil {
		return err
	}
	n, err := io.Copy(struct{ io.Writer }{f}, body)
	if n > expected {
		if e := f.Truncate(offset); e != nil {
			return e
		}
		return errors.New("服务器返回多余数据")
	}
	var disk *os.PathError
	if errors.As(err, &disk) {
		return err
	}
	if ctx.Err() != nil {
		return errors.New("下载长时间无响应")
	}
	if err != nil || n < expected {
		return fmt.Errorf("连接中断，本次收到 %d 字节", n)
	}
	if n+offset < s.limit {
		return errors.New("服务器仅提供部分数据")
	}
	return nil
}
