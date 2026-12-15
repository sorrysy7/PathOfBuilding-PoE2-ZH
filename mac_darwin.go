package main

import (
	"crypto/sha256"
	"embed"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

//go:embed mac/launcher mac/Info.plist mac/start.cpp
var macAssets embed.FS

// The exact mac-v0.1.4 image has a GPT/HFS+ payload. Only read these nine
// contiguous extents from its UDTO representation. Verify the complete image
// before conversion and each result individually. No volume is mounted.
var nativeFiles = []struct {
	path   string
	offset int64
	size   int
	sum    string
}{
	{"MacOS/lcurl.dylib", 84508672, 7301264, "b91d09718dbe9d8f66a295fe6d434211177b3504020c07abdf304440c85b9223"},
	{"MacOS/libEGL.dylib", 70303744, 84656, "3c4b5882eff138327dd0fd1ca9f75a13beecf2d77a273680e9b57823da803aa0"},
	{"MacOS/libGLESv2.dylib", 77316096, 7088592, "f04ffb531adc6644aac7e87cd252f444e27e6e91c527d412a163d95d7319786b"},
	{"MacOS/libSimpleGraphic.dylib", 71921664, 4684208, "26404aa7757d912bcc5decc69f261708f78026c4fd98a1e625a29f9e606bc5a2"},
	{"MacOS/lua-utf8.dylib", 70389760, 818208, "2d9d50e5de984d768c3e90b9ef09b729517ce5bddca7a5dff00d79aed891ccdb"},
	{"MacOS/lzip.dylib", 76607488, 705456, "318abd2681b0f072f8fbe539b8e8b3b35b586287a349aa4278c8f87fcc5c477f"},
	{"MacOS/socket.dylib", 71208960, 709104, "b2342d41036406e25ada892ea7269ecc8f50a915cbbd9866362e796b97b29030"},
	{"Resources/AppIcon.icns", 98467840, 1481318, "098ae012b72e34b2851c5c4f491a6b5caa6c909077a5712500fec414dc1a0df7"},
	{"Resources/cacert.pem", 100319232, 188900, "f66dff1bdf8f96060b8177976f8b7d9254bc89bc4db933d769f7384d28480bc9"},
}

func command(bin string, args ...string) error {
	out, err := exec.Command(bin, args...).CombinedOutput()
	if err != nil {
		return fmt.Errorf("%s: %w (%s)", bin, err, out)
	}
	return nil
}
func extractNative(dmg, contents string) error {
	cdr := filepath.Join(filepath.Dir(dmg), "native.cdr")
	if err := command("/usr/bin/hdiutil", "convert", dmg, "-format", "UDTO", "-o", cdr); err != nil {
		return err
	}
	f, err := os.Open(cdr)
	if err != nil {
		return err
	}
	defer f.Close()
	for _, item := range nativeFiles {
		b := make([]byte, item.size)
		if _, err = f.ReadAt(b, item.offset); err != nil {
			return err
		}
		if fmt.Sprintf("%x", sha256.Sum256(b)) != item.sum {
			return fmt.Errorf("Mac 运行库内容不符：%s", item.path)
		}
		mode := os.FileMode(0644)
		if strings.HasSuffix(item.path, ".dylib") {
			mode = 0755
		}
		if err = write(filepath.Join(contents, item.path), b, mode); err != nil {
			return err
		}
	}
	return nil
}
func assembleMac(dmg, stage, reuse, res string) error {
	fmt.Println("正在提取并核验 Apple Silicon 运行库…")
	contents := filepath.Join(stage, "Contents")
	if reuse != "" {
		for _, item := range nativeFiles {
			data, e := os.ReadFile(filepath.Join(filepath.Dir(reuse), item.path))
			if e != nil {
				return e
			}
			if len(data) != item.size || fmt.Sprintf("%x", sha256.Sum256(data)) != item.sum {
				return fmt.Errorf("Mac 运行库摘要不匹配 %s", item.path)
			}
			mode := os.FileMode(0644)
			if strings.HasSuffix(item.path, ".dylib") {
				mode = 0755
			}
			if e = write(filepath.Join(contents, item.path), data, mode); e != nil {
				return e
			}
		}
	} else if err := extractNative(dmg, contents); err != nil {
		return err
	}
	for _, f := range []struct {
		from, to string
		mode     os.FileMode
	}{
		{"mac/launcher", "MacOS/Engine", 0755}, {"mac/Info.plist", "Info.plist", 0644},
		{"mac/start.cpp", "Resources/PoB2-ZH-Launcher.cpp", 0644},
	} {
		data, e := macAssets.ReadFile(f.from)
		if e != nil {
			return e
		}
		if e = write(filepath.Join(contents, f.to), data, f.mode); e != nil {
			return e
		}
	}
	for path, dest := range map[string]string{"PathOfBuilding-Mac.txt": "LICENSE-Mac.txt", "SimpleGraphic.txt": "LICENSE-SimpleGraphic.txt"} {
		b, e := assets.ReadFile("licenses/" + path)
		if e != nil {
			return e
		}
		if e = write(filepath.Join(res, dest), b, 0644); e != nil {
			return e
		}
	}
	var err error
	fmt.Println("正在本地签名并检查应用完整性…")
	if err = command("/usr/bin/codesign", "--force", "--timestamp=none", "--sign", "-", stage); err != nil {
		return err
	}
	return command("/usr/bin/codesign", "--verify", "--deep", "--strict", stage)
}
