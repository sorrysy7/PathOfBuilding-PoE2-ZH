//go:build !windows

package main

import (
	"fmt"
	"os"
	"syscall"
)

// lockDownload preserves partial contents. Closing the descriptor, including
// on process exit, releases the lock without removing the lock file.
func lockDownload(filename string) (*os.File, error) {
	// Avoid opening devices. O_NOFOLLOW and O_NONBLOCK also protect against
	// a symlink or FIFO appearing between the check and open.
	before, err := os.Lstat(filename)
	if err != nil && !os.IsNotExist(err) {
		return nil, err
	}
	if before != nil && !before.Mode().IsRegular() {
		return nil, fmt.Errorf("下载缓存必须是普通文件：%s", filename)
	}
	f, err := os.OpenFile(filename, os.O_RDWR|os.O_CREATE|syscall.O_NOFOLLOW|syscall.O_NONBLOCK, 0600)
	if err != nil {
		return nil, err
	}
	if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		f.Close()
		return nil, fmt.Errorf("无法独占下载缓存 %s：%w", filename, err)
	}
	info, err := f.Stat()
	if err != nil {
		f.Close()
		return nil, err
	}
	stat, ok := info.Sys().(*syscall.Stat_t)
	current, err := os.Lstat(filename)
	if !info.Mode().IsRegular() || !ok || stat.Nlink != 1 || err != nil ||
		!os.SameFile(info, current) || (before != nil && !os.SameFile(before, info)) {
		f.Close()
		return nil, fmt.Errorf("下载缓存不能是链接或已被替换的文件：%s", filename)
	}
	return f, nil
}
