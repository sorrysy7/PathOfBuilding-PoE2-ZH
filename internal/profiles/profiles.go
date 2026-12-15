// Package profiles keeps build XML separate from the engine and plugins.
// Only build files and language preferences migrate. Settings.xml contains
// account information, the old build path and paths to previously open files.
package profiles

import (
	"crypto/rand"
	"crypto/sha256"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"time"
)

var (
	validName = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$`)
	device    = regexp.MustCompile(`(?i)^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)`)
)

func valid(id string) bool {
	return validName.MatchString(id) && !strings.HasSuffix(id, ".") && !device.MatchString(id)
}

// Inspect every component before creating files, including an existing parent
// of a not-yet-created profile. Darwin provides /tmp and /var as system aliases.
func directory(path string, create bool) (bool, error) {
	parent := filepath.Dir(path)
	if parent != path {
		if ok, err := directory(parent, create); !ok || err != nil {
			return false, err
		}
	}
	info, err := os.Lstat(path)
	if os.IsNotExist(err) {
		if !create {
			return false, nil
		}
		if err := os.Mkdir(path, 0700); err != nil && !os.IsExist(err) {
			return false, err
		}
		info, err = os.Lstat(path)
	}
	if err != nil {
		return false, err
	}
	if runtime.GOOS == "darwin" && (path == "/var" || path == "/tmp") {
		if link, err := os.Readlink(path); err == nil && link == "private"+path {
			return true, nil
		}
	}
	if !info.IsDir() || info.Mode()&(os.ModeSymlink|os.ModeIrregular) != 0 {
		return false, fmt.Errorf("存档目录无效或包含链接：%s", path)
	}
	return true, nil
}

func profilePath(root, id string) (string, error) {
	if root == "" || !valid(id) {
		return "", fmt.Errorf("存档根目录或版本标识无效")
	}
	return filepath.Abs(filepath.Join(root, "Profiles", id))
}

// Prepare returns a full profile path, never overwriting an existing profile.
// If there is an earlier installation, freeze a backup before seeding the new one.
func Prepare(root, id, previousID, legacy string) (string, error) {
	dst, err := profilePath(root, id)
	if err != nil {
		return "", err
	}
	if ok, err := directory(dst, false); err != nil {
		return "", err
	} else if ok {
		_, err = directory(filepath.Join(dst, "Builds"), false)
		return dst, err
	}
	src := ""
	if previousID != "" {
		previous, err := profilePath(root, previousID)
		if err != nil {
			return "", err
		}
		if ok, err := directory(previous, false); err != nil {
			return "", err
		} else if ok {
			src = previous
		}
	}
	if src == "" && legacy != "" {
		previous, err := filepath.Abs(legacy)
		if err != nil {
			return "", err
		}
		if ok, err := directory(previous, false); err != nil {
			return "", err
		} else if ok {
			src = previous
		}
	}
	if src == "" {
		return publish("", dst, false)
	}
	backup, err := snapshot(root, src)
	if err != nil {
		return "", err
	}
	return publish(backup, dst, false)
}

// Snapshot returns the absolute path of a new, independent read-only backup.
func Snapshot(root, id string) (string, error) {
	src, err := profilePath(root, id)
	if err != nil {
		return "", err
	}
	return snapshot(root, src)
}

func snapshot(root, src string) (string, error) {
	var suffix [6]byte
	if _, err := rand.Read(suffix[:]); err != nil {
		return "", err
	}
	name := fmt.Sprintf("%s-%x", time.Now().UTC().Format("20060102T150405.000000000Z"), suffix)
	dst, err := filepath.Abs(filepath.Join(root, "Backups", name))
	if err != nil {
		return "", err
	}
	return publish(src, dst, true)
}

// Restore takes the basename returned by filepath.Base(Snapshot(...)) and
// writes to a new profile ID. The current profile and backup remain intact.
func Restore(root, id, backup string) (string, error) {
	dst, err := profilePath(root, id)
	if err != nil || !valid(backup) {
		return "", fmt.Errorf("恢复目标或快照名称无效")
	}
	return publish(filepath.Join(filepath.Dir(filepath.Dir(dst)), "Backups", backup), dst, false)
}

const digestFile = "SHA256.txt"

// The temporary directory and final destination are on the same volume.
// Every published directory contains Builds/, so no directory published by a
// concurrent call can be replaced by renaming another directory over it.
func publish(src, dst string, freeze bool) (string, error) {
	if src != "" {
		if ok, err := directory(src, false); err != nil {
			return "", err
		} else if !ok {
			return "", fmt.Errorf("找不到源档案：%s", src)
		}
	}
	if _, err := directory(filepath.Dir(dst), true); err != nil {
		return "", err
	}
	if _, err := os.Lstat(dst); err == nil || !os.IsNotExist(err) {
		return "", fmt.Errorf("目标已存在或无法访问：%s", dst)
	}
	tmp, err := os.MkdirTemp(filepath.Dir(dst), ".staging-")
	if err != nil {
		return "", err
	}
	defer func() {
		if tmp != "" {
			// Undo read-only flags on this private staging tree if publishing fails.
			if freeze {
				_ = chmodTree(tmp, 0700)
			}
			_ = os.RemoveAll(tmp)
		}
	}()
	if err := os.Mkdir(filepath.Join(tmp, "Builds"), 0700); err != nil {
		return "", err
	}
	if src != "" {
		sum, err := copyData(src, tmp)
		if err != nil {
			return "", err
		}
		if freeze {
			if err := os.WriteFile(filepath.Join(tmp, digestFile), []byte(sum), 0600); err != nil {
				return "", err
			}
			if err := chmodTree(tmp, 0500); err != nil {
				return "", err
			}
		} else {
			file, err := openFile(filepath.Join(src, digestFile))
			if err != nil {
				return "", err
			}
			defer file.Close()
			expected, err := io.ReadAll(io.LimitReader(file, int64(len(sum)+1)))
			if err != nil || string(expected) != sum {
				return "", fmt.Errorf("快照校验失败：%s", src)
			}
		}
	}
	if err := os.Rename(tmp, dst); err != nil {
		return "", err
	}
	tmp = ""
	// Darwin requires write access to the directory being renamed. The
	// contents are already read-only, freeze its top level after the rename.
	if freeze {
		if err := os.Chmod(dst, 0500); err != nil {
			return "", err
		}
	}
	return dst, nil
}

func chmodTree(root string, mode os.FileMode) error {
	return filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || path == root {
			return err
		}
		if entry.IsDir() {
			return os.Chmod(path, mode)
		}
		return os.Chmod(path, mode&0600)
	})
}

func openFile(path string) (*os.File, error) {
	before, err := os.Lstat(path)
	if err != nil {
		return nil, err
	}
	if !before.Mode().IsRegular() {
		return nil, fmt.Errorf("存档不是普通文件：%s", path)
	}
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	after, err := f.Stat()
	if err != nil || !os.SameFile(before, after) || !singleLink(f, after) {
		f.Close()
		return nil, fmt.Errorf("存档已变更或存在硬链接：%s", path)
	}
	return f, nil
}

func copyData(src, dst string) (string, error) {
	tree := sha256.New()
	copyFile := func(rel string) error {
		input, err := openFile(filepath.Join(src, rel))
		if err != nil {
			return err
		}
		defer input.Close()
		output, err := os.OpenFile(filepath.Join(dst, rel), os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
		if err != nil {
			return err
		}
		sum := sha256.New()
		_, err = io.Copy(io.MultiWriter(output, sum), input)
		closeErr := output.Close()
		if err != nil {
			return err
		}
		fmt.Fprintf(tree, "%s\x00%x\n", filepath.ToSlash(rel), sum.Sum(nil))
		return closeErr
	}
	const lang = "PoB2-language.txt"
	if _, err := os.Lstat(filepath.Join(src, lang)); err == nil {
		if err := copyFile(lang); err != nil {
			return "", err
		}
	} else if !os.IsNotExist(err) {
		return "", err
	}
	builds := filepath.Join(src, "Builds")
	if rel, err := filepath.Rel(builds, dst); err == nil && filepath.IsLocal(rel) {
		return "", fmt.Errorf("目标不能放在源构筑目录内")
	}
	ok, err := directory(builds, false)
	if err != nil {
		return "", err
	}
	if ok {
		err = filepath.WalkDir(builds, func(path string, d fs.DirEntry, err error) error {
			if err != nil || path == builds {
				return err
			}
			if d.Type()&(os.ModeSymlink|os.ModeIrregular) != 0 || strings.ContainsAny(d.Name(), "/\\:") {
				return fmt.Errorf("构筑路径无效或包含链接：%s", path)
			}
			rel, err := filepath.Rel(src, path)
			if err != nil {
				return err
			}
			if d.IsDir() {
				return os.Mkdir(filepath.Join(dst, rel), 0700)
			}
			if strings.EqualFold(filepath.Ext(path), ".xml") {
				return copyFile(rel)
			}
			return nil
		})
	}
	return fmt.Sprintf("%x\n", tree.Sum(nil)), err
}
