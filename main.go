package main

import (
	"archive/zip"
	"bytes"
	"crypto/sha256"
	"embed"
	"flag"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
)

//go:embed overlay licenses NOTICE.txt LICENSE
var assets embed.FS

func write(path string, data []byte, perm fs.FileMode) error {
	if err := os.MkdirAll(filepath.Dir(path), 0755); err != nil {
		return err
	}
	return os.WriteFile(path, data, perm)
}

func installTree(from, to string) error {
	return fs.WalkDir(assets, from, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		data, err := assets.ReadFile(path)
		if err != nil {
			return err
		}
		return write(filepath.Join(to, filepath.FromSlash(strings.TrimPrefix(path, from+"/"))), data, 0644)
	})
}

func unzip(path, root, resources string) error {
	archive, err := zip.OpenReader(path)
	if err != nil {
		return err
	}
	defer archive.Close()
	for _, entry := range archive.File {
		name := strings.ReplaceAll(entry.Name, "\\", "/")
		if entry.FileInfo().IsDir() {
			continue
		}
		rel := filepath.FromSlash(name)
		if !fs.ValidPath(name) || !filepath.IsLocal(rel) || !entry.Mode().IsRegular() || strings.Contains(name, ":") {
			return fmt.Errorf("无效的上游路径 %q", name)
		}
		dest := root
		if resources != "" {
			ext := strings.ToLower(filepath.Ext(rel))
			if ext == ".exe" || ext == ".dll" || ext == ".cfg" {
				continue
			}
			if strings.HasPrefix(name, "SimpleGraphic/") {
				dest = resources
			}
		}
		src, err := entry.Open()
		if err != nil {
			return err
		}
		buf, err := io.ReadAll(src)
		src.Close()
		if err != nil {
			return err
		}
		if resources != "" && name == "manifest.xml" {
			buf = bytes.Replace(buf, []byte(`platform="win32"`), []byte(`platform="macos"`), 1)
		}
		if err = write(filepath.Join(dest, rel), buf, 0644); err != nil {
			return err
		}
		if resources != "" && strings.HasPrefix(name, "lua/") {
			if err = write(filepath.Join(resources, rel), buf, 0644); err != nil {
				return err
			}
		}
	}
	return nil
}
func install(dir string, mac, offline bool) error {
	target := "PoB2-ZH"
	if mac {
		target += ".app"
	}
	final := filepath.Join(dir, target)
	if _, err := os.Lstat(final); !os.IsNotExist(err) {
		return fmt.Errorf("目标已存在或不可访问：%s。请使用新的空目录，旧版本和存档不会被覆盖。", final)
	}
	temp, err := os.MkdirTemp(dir, ".pob2-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(temp)
	stage := filepath.Join(temp, target)
	root, res := stage, ""
	if mac {
		res = filepath.Join(stage, "Contents", "Resources")
		root = filepath.Join(res, "src")
	}
	fmt.Println("正在准备中文词库…")
	catalogs := map[string][]byte{}
	for _, k := range catalogOrder {
		path, e := catalog(k).materialize(dir, temp, offline)
		if e != nil {
			return e
		}
		catalogs[k], e = os.ReadFile(path)
		if e != nil {
			return e
		}
	}
	dictionary, err := buildDictionary(catalogs)
	if err != nil {
		return err
	}
	zipFile, err := portable.materialize(dir, temp, offline)
	if err != nil {
		return err
	}
	fmt.Println("正在解压 PoB2 v0.26.0，应用简中补丁…")
	if err = unzip(zipFile, root, res); err != nil {
		return err
	}
	if err = installTree("overlay", root); err != nil {
		return err
	}
	zh := filepath.Join(root, "ZhCN")
	if err = write(filepath.Join(zh, "Dict.lua"), dictionary, 0644); err != nil {
		return err
	}
	if err = installTree("licenses", filepath.Join(zh, "licenses")); err != nil {
		return err
	}
	for _, n := range []string{"NOTICE.txt", "LICENSE", "licenses/Translations.md"} {
		data, e := assets.ReadFile(n)
		if e != nil {
			return e
		}
		if n == "licenses/Translations.md" {
			n = "LICENSE-Translations.md"
		}
		if err = write(filepath.Join(zh, n), data, 0644); err != nil {
			return err
		}
	}
	if mac {
		dmg, err := macDMG.materialize(dir, temp, offline)
		if err != nil {
			return err
		}
		if err = assembleMac(dmg, stage, root, res); err != nil {
			return err
		}
	} else if _, err = os.Stat(filepath.Join(root, "Path of Building-PoE2.exe")); err != nil {
		return err
	}
	if err = os.Rename(stage, final); err != nil {
		return err
	}
	fmt.Println("安装完成。按 F7 切换简体中文和英文。")
	if mac {
		fmt.Println("请双击", final)
	} else {
		fmt.Println("请双击", filepath.Join(final, "Path of Building-PoE2.exe"))
	}
	return nil
}
func run(offline bool) error {
	exe, e := os.Executable()
	if e != nil {
		return e
	}
	return install(filepath.Dir(exe), runtime.GOOS == "darwin", offline)
}
func main() {
	offline := flag.Bool("offline", false, "仅使用安装器同目录的上游文件")
	batch := flag.Bool("batch", false, "完成后直接退出")
	flag.Parse()
	fmt.Println("PoB2 简体中文 v0.26.0-zh.1  |  非官方社区版")
	fmt.Println("This product isn't affiliated with or endorsed by Grinding Gear Games in any way.")
	fmt.Println("感谢 Openarl、Path of Building Community、Steven Schmid 和社区翻译者。")
	err := run(*offline)
	if err != nil {
		fmt.Fprintln(os.Stderr, "安装未完成。", err)
	}
	if !*batch {
		fmt.Print("按回车键退出。")
		fmt.Scanln()
	}
	if err != nil {
		os.Exit(1)
	}
}
func revision(root string) ([]byte, error) {
	h := sha256.New()
	err := filepath.WalkDir(root, func(p string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		rel, err := filepath.Rel(root, p)
		if err != nil {
			return err
		}
		b, err := os.ReadFile(p)
		if err != nil {
			return err
		}
		fmt.Fprintf(h, "%s\x00", filepath.ToSlash(rel))
		s := sha256.Sum256(b)
		h.Write(s[:])
		return nil
	})
	return []byte(fmt.Sprintf("%x\n", h.Sum(nil)[:16])), err
}
