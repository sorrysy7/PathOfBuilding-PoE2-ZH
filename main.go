package main

import (
	"archive/zip"
	"embed"
	"flag"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

//go:embed overlay/ZhCN plugins licenses NOTICE.txt LICENSE compatibility.json generated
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
func install(dir string, mac, offline bool) error { return installFrom(dir, mac, offline, "", false) }
func installFrom(dir string, mac, offline bool, reuse string, detect bool) error {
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
	cfg, err := assets.ReadFile("compatibility.json")
	if err != nil {
		return err
	}
	core, spec, err := slots.Parse(cfg)
	if err != nil {
		return err
	}
	if spec.SHA256 != portable.checksum || !strings.Contains(portable.url, "/v"+core+"/") {
		return fmt.Errorf("上游版本与兼容清单不匹配")
	}
	payload, res := stage, ""
	if mac {
		res = filepath.Join(stage, "Contents", "Resources")
		payload = res
	}
	root := filepath.Join(payload, "Core", core)
	plugin := filepath.Join(payload, "Plugins", spec.Plugin)
	var dictionary []byte
	var dmg string
	if detect && reuse == "" && !offline {
		_, local := os.Lstat(filepath.Join(dir, portable.name))
		_, prepared := os.Lstat(filepath.Join(dir, materialsFolder, portable.name))
		if os.IsNotExist(local) && os.IsNotExist(prepared) {
			reuse = priorInstallation(core)
		}
	}
	if reuse != "" {
		if mac && filepath.Ext(reuse) == ".app" {
			reuse = filepath.Join(reuse, "Contents", "Resources")
		}
		fmt.Println("正在校验本机原版、运行库和基础词表…")
		dictionary, err = reuseCore(reuse, core, root, res, spec)
		if err != nil {
			return fmt.Errorf("%w。可加 -full 从原始包全新安装", err)
		}
	} else {
		fmt.Println("正在准备中文词库…")
		catalogs := map[string][]byte{}
		for _, k := range catalogOrder {
			path, e := catalog(k).installSource(dir, temp, offline)
			if e != nil {
				return e
			}
			catalogs[k], e = os.ReadFile(path)
			if e != nil {
				return e
			}
		}
		dictionary, err = buildDictionary(catalogs)
		if err != nil {
			return err
		}
		zipFile, err := portable.installSource(dir, temp, offline)
		if err != nil {
			return err
		}
		// Finish all network work before expanding the archive. A DMG
		// interruption should never leave an expanded engine to rebuild.
		if mac {
			dmg, err = macDMG.installSource(dir, temp, offline)
			if err != nil {
				return err
			}
		}
		fmt.Println("正在安装独立组件，原版", core, "中文插件", spec.Plugin)
		if err = unzip(zipFile, root, res); err != nil {
			return err
		}
		os.Remove(zipFile) // Only the private staging file, never the cached original.
	}
	if err = write(filepath.Join(payload, "compatibility.json"), cfg, 0644); err != nil {
		return err
	}
	if err = installTree("plugins", filepath.Join(plugin, "Adapter")); err != nil {
		return err
	}
	if err = os.Rename(filepath.Join(plugin, "Adapter", "Bootstrap.lua"), filepath.Join(plugin, "Bootstrap.lua")); err != nil {
		return err
	}
	if err = installTree("overlay/ZhCN", filepath.Join(plugin, "ZhCN")); err != nil {
		return err
	}
	zh := filepath.Join(plugin, "ZhCN")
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
	if err = slots.Build(payload, core, spec, slots.ClientVersion); err != nil {
		return err
	}
	manager, targetExe := "player-windows", filepath.Join(stage, "PoB2-ZH.exe")
	if mac {
		manager, targetExe = "player-darwin", filepath.Join(stage, "Contents", "MacOS", "PoB2-ZH")
	}
	bin, e := assets.ReadFile("generated/" + manager)
	if e != nil {
		return fmt.Errorf("请先执行 tools/package.py 生成启动器: %w", e)
	}
	if err = write(targetExe, bin, 0755); err != nil {
		return err
	}
	if mac {
		if err = assembleMac(dmg, stage, reuse, res); err != nil {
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
		fmt.Println("请双击", filepath.Join(final, "PoB2-ZH.exe"))
	}
	return nil
}
func (s source) installSource(dir, temp string, offline bool) (string, error) {
	path, err := s.materialize(dir, temp, offline)
	if err != nil {
		return "", fmt.Errorf("%w\n也可在网络通畅的电脑运行 Prepare-Offline，把 %s 文件夹复制到此安装器旁。", err, materialsFolder)
	}
	return path, nil
}

func run(offline bool, reuse string, full bool, prepare string) error {
	exe, e := os.Executable()
	if e != nil {
		return e
	}
	if prepare != "" {
		if reuse != "" || full {
			return fmt.Errorf("-prepare 不能和 -reuse 或 -full 同时使用")
		}
		return prepareSources(filepath.Dir(exe), prepare, offline)
	}
	return installFrom(filepath.Dir(exe), runtime.GOOS == "darwin", offline, reuse, !full)
}
func main() {
	offline := flag.Bool("offline", false, "仅使用安装器旁、PoB2-Sources 或本机缓存中的原件")
	var prepare string
	flag.Func("prepare", "准备离线安装文件，选择 windows、mac 或 both", func(target string) error {
		if target == "" {
			return fmt.Errorf("请指定目标平台")
		}
		prepare = target
		return nil
	})
	batch := flag.Bool("batch", false, "完成后直接退出")
	reuse := flag.String("reuse", "", "指定已有的独立版应用或文件夹，离线复用经过校验的原版")
	full := flag.Bool("full", false, "不自动复用上次安装的原版")
	flag.Parse()
	fmt.Println("PoB2 简体中文 v" + slots.ClientVersion + "  |  非官方社区版")
	fmt.Println("This product isn't affiliated with or endorsed by Grinding Gear Games in any way.")
	fmt.Println("感谢 Openarl、Path of Building Community、Steven Schmid 和社区翻译者。")
	if *reuse == "" {
		if cache, err := downloadCacheDir(); err == nil {
			fmt.Println("下载缓存：", cache)
		}
	}
	err := run(*offline, *reuse, *full, prepare)
	if err != nil {
		message := "安装未完成。"
		if prepare != "" {
			message = "离线文件准备未完成。"
		}
		fmt.Fprintln(os.Stderr, message, err)
	}
	if !*batch {
		fmt.Print("按回车键退出。")
		fmt.Scanln()
	}
	if err != nil {
		os.Exit(1)
	}
}
