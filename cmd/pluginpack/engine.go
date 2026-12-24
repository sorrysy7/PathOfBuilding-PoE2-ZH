package main

import (
	"crypto/ed25519"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/enginepack"
	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/pluginpack"
	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

// Only export the adapter, never a copy of the upstream archive. Build a
// complete runtime from that archive before signing, just as clients will.
func engine(args []string, out io.Writer) error {
	flags := flag.NewFlagSet("engine", flag.ContinueOnError)
	from := flags.String("from", "", "当前原版版本")
	platform := flags.String("platform", "", "目标平台 darwin-arm64 或 windows-amd64")
	source := flags.String("source", "", "已通过测试的安装目录，Mac 选择 .app/Contents/Resources")
	archive := flags.String("archive", "", "原版 Portable.zip")
	folder := flags.String("out", "", "适配包输出目录")
	path := flags.String("key", "", "发行签名私钥路径")
	if err := flags.Parse(args); err != nil {
		return err
	}
	if flags.NArg() != 0 || *from == "" || *platform == "" || *source == "" || *archive == "" || *folder == "" {
		return errors.New("请指定 -from、-platform、-source、-archive 和 -out")
	}
	t, err := target()
	if err != nil {
		return err
	}
	b, err := reviewEngine(*source, *archive, *from, *platform, t.Contract)
	if err != nil {
		return err
	}
	if *path == "" {
		*path, err = defaultKey()
		if err != nil {
			return err
		}
	}
	key, err := signingKey(*path)
	if err != nil {
		return err
	}
	pub := pluginpack.PublicKey()
	if !key.Public().(ed25519.PublicKey).Equal(pub) {
		return errors.New("签名私钥与当前内嵌公钥不匹配")
	}
	raw, err := enginepack.Sign(b, key)
	if err != nil {
		return err
	}
	if _, err = enginepack.Verify(raw, *platform, pub); err != nil {
		return err
	}
	name := enginepack.Name(*from, *platform)
	if err = export(filepath.Join(*folder, name), raw); err != nil {
		return err
	}
	return json.NewEncoder(out).Encode(map[string]any{"file": name, "engine": t.Engine, "host": t.Host, "layout": b.Layout, "bytes": len(raw), "sha256": slots.Digest(raw)})
}

func reviewEngine(source, archive, from, platform, contract string) (*enginepack.Bundle, error) {
	f, err := os.Open(archive)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	info, err := f.Stat()
	if err != nil {
		return nil, err
	}
	if !info.Mode().IsRegular() {
		return nil, enginepack.ErrInvalid
	}
	b, err := enginepack.Collect(source, from, platform, info.Size())
	if err != nil {
		return nil, err
	}
	_, spec, err := b.Target()
	if err != nil || contract != slots.Digest(b.Compatibility) {
		return nil, enginepack.ErrInvalid
	}
	h := sha256.New()
	if _, err = io.Copy(h, f); err != nil {
		return nil, err
	}
	if fmt.Sprintf("%x", h.Sum(nil)) != spec.SHA256 {
		return nil, errors.New("原版 ZIP 与兼容清单不匹配")
	}
	tmp, err := os.MkdirTemp("", "pob-engine-review-")
	if err != nil {
		return nil, err
	}
	defer os.RemoveAll(tmp)
	if err = b.Stage(tmp, archive, "", source); err != nil {
		return nil, err
	}
	if _, err = slots.Verify(tmp, b.Layout); err != nil {
		return nil, err
	}
	return b, nil
}
