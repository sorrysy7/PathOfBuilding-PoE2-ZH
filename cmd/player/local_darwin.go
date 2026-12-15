package main

import (
	"os"
	"os/exec"
	"syscall"
)

func lockStore(path string) (*os.File, error) {
	f, e := os.OpenFile(path, os.O_RDWR|os.O_CREATE, 0600)
	if e != nil {
		return nil, e
	}
	if e = syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); e != nil {
		f.Close()
		return nil, e
	}
	return f, nil
}
func showError(msg string) {
	_ = exec.Command("/usr/bin/osascript", "-e", "on run argv", "-e", "display alert \"PoB2-ZH\" message (item 1 of argv) as warning", "-e", "end run", "--", msg).Run()
}
