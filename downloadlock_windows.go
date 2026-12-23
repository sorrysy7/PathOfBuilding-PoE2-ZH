package main

import (
	"fmt"
	"os"
	"syscall"
)

// OPEN_ALWAYS preserves partial contents. A zero share mode holds the file
// exclusively until Close or process exit. Open the reparse point itself so
// even a link substituted during open cannot redirect writes.
func lockDownload(filename string) (*os.File, error) {
	name, err := syscall.UTF16PtrFromString(filename)
	if err != nil {
		return nil, err
	}
	h, err := syscall.CreateFile(name, syscall.GENERIC_READ|syscall.GENERIC_WRITE, 0, nil,
		syscall.OPEN_ALWAYS, syscall.FILE_ATTRIBUTE_NORMAL|syscall.FILE_FLAG_OPEN_REPARSE_POINT, 0)
	if err != nil {
		return nil, fmt.Errorf("无法独占下载缓存 %s：%w", filename, err)
	}
	var info syscall.ByHandleFileInformation
	if err := syscall.GetFileInformationByHandle(h, &info); err != nil {
		syscall.CloseHandle(h)
		return nil, fmt.Errorf("无法检查下载缓存 %s：%w", filename, err)
	}
	kind, err := syscall.GetFileType(h)
	if err != nil || kind != syscall.FILE_TYPE_DISK || info.NumberOfLinks != 1 ||
		info.FileAttributes&(syscall.FILE_ATTRIBUTE_REPARSE_POINT|syscall.FILE_ATTRIBUTE_DIRECTORY) != 0 {
		syscall.CloseHandle(h)
		return nil, fmt.Errorf("下载缓存必须是普通文件，不能是链接：%s", filename)
	}
	return os.NewFile(uintptr(h), filename), nil
}
