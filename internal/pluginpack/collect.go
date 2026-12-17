package pluginpack

import (
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
)

// Collect reads only the permitted source trees. Runtime names, not local
// absolute paths, go into the signed package.
func Collect(root string) (map[string]string, error) {
	for _, dir := range []string{"plugins", "plugins/CalcFixes", "plugins/GearAdvisor", "overlay", "overlay/ZhCN"} {
		fi, err := os.Lstat(filepath.Join(root, dir))
		if err != nil {
			return nil, err
		}
		if !fi.IsDir() {
			return nil, fmt.Errorf("插件目录无效或包含链接 %s", dir)
		}
	}
	names := map[string]bool{}
	for name := range required {
		names[name] = true
	}
	for _, dir := range []string{"CalcFixes", "GearAdvisor"} {
		entries, err := os.ReadDir(filepath.Join(root, "plugins", dir))
		if err != nil {
			return nil, err
		}
		for _, entry := range entries {
			if !strings.EqualFold(filepath.Ext(entry.Name()), ".lua") {
				continue
			}
			name := "Adapter/" + dir + "/" + entry.Name()
			if !allowed(name) {
				return nil, fmt.Errorf("无效的插件模块名 %q", name)
			}
			names[name] = true
		}
	}
	files := make(map[string]string, len(names))
	left := MaxSize
	for name := range names {
		path := filepath.Join(root, "overlay", name)
		if strings.HasPrefix(name, "Adapter/") {
			path = filepath.Join(root, "plugins", strings.TrimPrefix(name, "Adapter/"))
		}
		fi, err := os.Lstat(path)
		if err != nil {
			return nil, err
		}
		if !fi.Mode().IsRegular() {
			return nil, fmt.Errorf("插件模块不是普通文件 %s", name)
		}
		f, err := os.Open(path)
		if err != nil {
			return nil, err
		}
		data, err := io.ReadAll(io.LimitReader(f, int64(left)+1))
		closeErr := f.Close()
		if err != nil {
			return nil, err
		}
		if closeErr != nil {
			return nil, closeErr
		}
		left -= len(data)
		if left < 0 {
			return nil, errors.New("插件内容过大")
		}
		files[name] = string(data)
	}
	if err := validateFiles(files); err != nil {
		return nil, err
	}
	return files, nil
}
