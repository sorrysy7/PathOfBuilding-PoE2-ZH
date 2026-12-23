package main

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
)

const materialsFolder = "PoB2-Sources"

// The Mac build also uses the portable archive for the engine and data.
func materialsFor(platform string) ([]source, error) {
	if platform != "windows" && platform != "mac" && platform != "both" {
		return nil, fmt.Errorf("-prepare 请选择 windows、mac 或 both")
	}
	var files []source
	for _, key := range catalogOrder {
		files = append(files, catalog(key))
	}
	files = append(files, portable)
	if platform != "windows" {
		files = append(files, macDMG)
	}
	return files, nil
}

func prepareSources(dir, platform string, offline bool) error {
	if platform == "menu" {
		fmt.Println("为哪台电脑准备离线安装文件？")
		fmt.Println("1. Windows（约 426 MB）")
		fmt.Println("2. Mac（约 713 MB）")
		fmt.Println("3. 两个平台（共约 713 MB）")
		fmt.Print("请输入 1、2 或 3 后按回车，输入 0 退出。")
		var choice string
		if _, err := fmt.Scanln(&choice); err != nil {
			return fmt.Errorf("未选择平台")
		}
		if choice == "0" {
			return nil
		}
		platform = map[string]string{"1": "windows", "2": "mac", "3": "both"}[choice]
		if platform == "" {
			return fmt.Errorf("请选择 1、2 或 3")
		}
	}
	files, err := materialsFor(platform)
	if err != nil {
		return err
	}
	if err := stageMaterials(dir, files, offline); err != nil {
		return err
	}
	fmt.Printf("已校验 %d 份原件，保存在 %s。\n", len(files), filepath.Join(dir, materialsFolder))
	fmt.Println("把", materialsFolder, "文件夹复制到目标电脑同版本、对应平台的安装器旁，即可离线安装。")
	return nil
}

func stageMaterials(dir string, files []source, offline bool) error {
	if info, err := os.Lstat(dir); err != nil || !info.IsDir() {
		return fmt.Errorf("请从实际文件夹运行安装器：%s", dir)
	}
	dest := filepath.Join(dir, materialsFolder)
	if err := os.Mkdir(dest, 0700); err != nil && !os.IsExist(err) {
		return err
	}
	folder, err := os.Lstat(dest)
	if err != nil || !folder.IsDir() {
		return fmt.Errorf("%s 必须是实际文件夹，不能是链接", dest)
	}
	var temp string
	for _, s := range files {
		path := filepath.Join(dest, s.name)
		if f, err := openMaterial(path); err == nil {
			// A previous run may have finished this file. Verify in place so a
			// second run never needs another archive-sized temporary copy.
			fmt.Println("校验已有原件", s.name)
			err = s.stream(f, io.Discard)
			f.Close()
			if err != nil {
				return fmt.Errorf("请先移走 %s，已有文件未改动：%w", path, err)
			}
			continue
		} else if !os.IsNotExist(err) {
			return err
		}
		if temp == "" {
			temp, err = os.MkdirTemp(dir, ".pob2-prepare-")
			if err != nil {
				return err
			}
			defer os.RemoveAll(temp)
		}
		staged, err := s.materialize(dir, temp, offline)
		if err != nil {
			return err
		}
		// Downloads can take minutes. Check the directory again before publishing.
		if current, err := os.Lstat(dest); err != nil || !current.IsDir() || !os.SameFile(folder, current) {
			return fmt.Errorf("准备期间文件夹发生变化：%s", dest)
		}
		if err := publishMaterial(staged, path, s); err != nil {
			return err
		}
		if err := os.Remove(staged); err != nil {
			return err
		}
	}
	return nil
}

func openMaterial(path string) (*os.File, error) {
	expected, err := os.Lstat(path)
	if err != nil {
		return nil, err
	}
	if !expected.Mode().IsRegular() {
		return nil, fmt.Errorf("仅支持普通文件：%s", path)
	}
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	if info, err := f.Stat(); err != nil || !os.SameFile(expected, info) {
		f.Close()
		return nil, fmt.Errorf("校验期间文件发生变化：%s", path)
	}
	return f, nil
}

func publishMaterial(staged, path string, s source) error {
	// Link the private, verified copy, never a shared cache file. Unlike
	// Rename, Link fails if another process creates the destination first.
	if err := os.Link(staged, path); err == nil || os.IsExist(err) {
		return err
	}
	// Removable media such as exFAT may not support hard links.
	f, err := openMaterial(staged)
	if err != nil {
		return err
	}
	defer f.Close()
	out, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if err != nil {
		return err
	}
	own, err := out.Stat()
	if err == nil {
		err = s.stream(f, out)
	}
	if closeErr := out.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		if current, e := os.Lstat(path); e == nil && os.SameFile(own, current) {
			os.Remove(path)
		}
	}
	return err
}
