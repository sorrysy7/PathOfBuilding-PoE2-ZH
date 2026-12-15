package main

import (
	"crypto/sha256"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

// A plugin-only upgrade can reuse a locally generated app, even offline.
// Treat every path as untrusted: copy only regular files to a fresh private
// stage, then require the complete reviewed tree digest before promotion.
func copyVerifiedTree(src, dst, want string) error {
	var files []string
	err := filepath.WalkDir(src, func(path string, d fs.DirEntry, e error) error {
		if e != nil || d.IsDir() {
			return e
		}
		if !d.Type().IsRegular() {
			return fmt.Errorf("原版包含特殊文件 %s", d.Name())
		}
		rel, e := filepath.Rel(src, path)
		if e != nil {
			return e
		}
		if d.Name() == ".DS_Store" || d.Name() == "Thumbs.db" {
			return nil
		}
		if !filepath.IsLocal(rel) || strings.Contains(rel, ":") {
			return fmt.Errorf("无效路径 %s", rel)
		}
		files = append(files, filepath.ToSlash(rel))
		return nil
	})
	if err != nil {
		return err
	}
	sort.Strings(files)
	h := sha256.New()
	for _, name := range files {
		b, e := os.ReadFile(filepath.Join(src, filepath.FromSlash(name)))
		if e != nil {
			return e
		}
		h.Write([]byte(name + "\x00"))
		sum := sha256.Sum256(b)
		h.Write(sum[:])
		if e = write(filepath.Join(dst, filepath.FromSlash(name)), b, 0644); e != nil {
			return e
		}
	}
	if fmt.Sprintf("%x", h.Sum(nil)) != want {
		return fmt.Errorf("原有组件摘要不符，请使用完整安装模式")
	}
	return nil
}
func reuseCore(old, engine, root, res string, spec slots.Spec) ([]byte, error) {
	layout, _, err := slots.Read(old, "")
	if err != nil {
		return nil, err
	}
	if layout.Engine != engine {
		return nil, fmt.Errorf("旧组件不兼容")
	}
	mac := res != ""
	platform := "windows"
	if mac {
		platform = "darwin"
	}
	if err = copyVerifiedTree(filepath.Join(old, "Core", engine), root, spec.Reuse[platform]); err != nil {
		return nil, err
	}
	if mac {
		if err = copyVerifiedTree(filepath.Join(old, "SimpleGraphic"), filepath.Join(res, "SimpleGraphic"), spec.Reuse["fonts"]); err != nil {
			return nil, err
		}
		if err = os.CopyFS(filepath.Join(res, "lua"), os.DirFS(filepath.Join(root, "lua"))); err != nil {
			return nil, err
		}
	}
	dict, err := os.ReadFile(filepath.Join(old, "Plugins", layout.Plugin, "ZhCN", "Dict.lua"))
	if err != nil {
		return nil, err
	}
	if slots.Digest(dict) != spec.Reuse["dictionary"] {
		return nil, fmt.Errorf("基础词表已变化，请使用完整安装模式")
	}
	return dict, nil
}
func priorInstallation(engine string) string {
	root, err := slots.UserRoot()
	if err != nil {
		return ""
	}
	path, err := os.ReadFile(filepath.Join(root, "source.txt"))
	if err != nil || len(path) > 8192 {
		return ""
	}
	prev := string(path)
	if !filepath.IsAbs(prev) || strings.HasPrefix(prev, "\\\\") || strings.HasPrefix(prev, "//") {
		return ""
	}
	if l, _, err := slots.Read(prev, ""); err == nil && l.Engine == engine {
		return prev
	}
	return ""
}
