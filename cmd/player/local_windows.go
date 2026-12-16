package main

import (
	"os"
	"syscall"
	"unsafe"
)

func lockStore(path string) (*os.File, error) {
	name, e := syscall.UTF16PtrFromString(path)
	if e != nil {
		return nil, e
	}
	h, e := syscall.CreateFile(name, syscall.GENERIC_WRITE, 0, nil, syscall.OPEN_ALWAYS, syscall.FILE_ATTRIBUTE_NORMAL, 0)
	const sharingViolation = syscall.Errno(32) // ERROR_SHARING_VIOLATION
	if e == sharingViolation {
		return nil, errStoreBusy
	}
	if e != nil {
		return nil, e
	}
	return os.NewFile(uintptr(h), path), nil
}

func warning(msg string, buttons uintptr) (uintptr, error) {
	const mbIconWarning = 0x30
	title, _ := syscall.UTF16PtrFromString("PoB2-ZH")
	message, _ := syscall.UTF16PtrFromString(msg)
	result, _, err := syscall.NewLazyDLL("user32.dll").NewProc("MessageBoxW").Call(0, uintptr(unsafe.Pointer(message)), uintptr(unsafe.Pointer(title)), mbIconWarning|buttons)
	if result == 0 {
		return 0, err
	}
	return result, nil
}

func retryLock(msg string) (bool, error) {
	const mbRetryCancel, idRetry = 5, 4
	result, err := warning(msg, mbRetryCancel)
	return result == idRetry, err
}

func showError(msg string) {
	_, _ = warning(msg, 0)
}
