package main

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
)

func downloadCacheDir() (string, error) {
	root, err := os.UserCacheDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(root, "PoB2-ZH", "Downloads"), nil
}

// Only a private, freshly verified copy is used for extraction or offline export.
func (s source) stage(path, temp string) (string, error) {
	in, err := openMaterial(path)
	if err != nil {
		return "", err
	}
	defer in.Close()
	dest := filepath.Join(temp, s.name)
	out, err := os.OpenFile(dest, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if err != nil {
		return "", err
	}
	err = s.stream(in, out)
	if e := out.Close(); err == nil {
		err = e
	}
	if err != nil {
		os.Remove(dest)
		return "", err
	}
	return dest, nil
}

func (s source) materialize(dir, temp string, offline bool) (string, error) {
	for _, base := range []string{dir, filepath.Join(dir, materialsFolder)} {
		local := filepath.Join(base, s.name)
		if _, err := os.Lstat(local); os.IsNotExist(err) {
			continue
		} else if err != nil {
			return "", err
		}
		fmt.Println("校验本地文件", local)
		staged, err := s.stage(local, temp)
		if err != nil {
			return "", fmt.Errorf("无法使用 %s，请检查或移走后再试。%w", local, err)
		}
		return staged, nil
	}
	root, err := downloadCacheDir()
	if err != nil {
		if offline {
			return "", fmt.Errorf("缺少 %s，无法定位缓存目录。%w", s.name, err)
		}
		fmt.Println("无法定位系统缓存目录，本次下载只在安装过程中保留。")
		root = filepath.Join(temp, "PoB2-ZH", "Downloads")
	}
	return s.cached(root, temp, offline, installerDownload)
}

// The parent of PoB2-ZH is the system's per-user cache (or a private fallback).
func cacheFolder(root, key string) (string, error) {
	if err := os.MkdirAll(filepath.Dir(filepath.Dir(root)), 0700); err != nil {
		return "", err
	}
	for _, dir := range []string{filepath.Dir(root), root, filepath.Join(root, key)} {
		if err := os.Mkdir(dir, 0700); err != nil && !os.IsExist(err) {
			return "", err
		}
		if info, err := os.Lstat(dir); err != nil || !info.IsDir() {
			return "", fmt.Errorf("无效的缓存目录 %s", dir)
		}
	}
	return filepath.Join(root, key), nil
}

func (s source) cached(root, temp string, offline bool, d downloader) (string, error) {
	folder, err := cacheFolder(root, s.checksum)
	if err != nil {
		return "", err
	}
	complete := filepath.Join(folder, s.name)
	// Keep the separate lock across Close and Rename, including on Windows.
	guard, err := lockDownload(complete + ".lock")
	if err != nil {
		return "", fmt.Errorf("缓存正被其他安装器使用或不可写 %s。%w", s.name, err)
	}
	defer guard.Close()
	if _, err := os.Lstat(complete); err == nil {
		fmt.Println("校验下载缓存", s.name)
		staged, err := s.stage(complete, temp)
		if err == nil {
			return staged, nil
		}
		if offline || !errors.Is(err, errIntegrity) {
			return "", err
		}
		fmt.Println("缓存损坏，重新下载", s.name)
		if err := os.Remove(complete); err != nil {
			return "", err
		}
	} else if !os.IsNotExist(err) {
		return "", err
	}
	partial := complete + ".part"
	if offline {
		if info, err := os.Lstat(partial); err != nil || !info.Mode().IsRegular() || info.Size() != s.limit {
			return "", fmt.Errorf("离线安装缺少完整的 %s", s.name)
		}
	}
	f, err := lockDownload(partial)
	if err != nil {
		return "", fmt.Errorf("无法打开下载缓存 %s。%w", s.name, err)
	}
	err = d.fill(s, f, offline)
	if e := f.Close(); err == nil {
		err = e
	}
	if err != nil {
		return "", fmt.Errorf("%s 安装原件未就绪。%w", s.name, err)
	}
	if err := os.Rename(partial, complete); err != nil {
		return "", err
	}
	return s.stage(complete, temp)
}
