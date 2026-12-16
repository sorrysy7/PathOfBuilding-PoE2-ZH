package main

import (
	"os"
	"os/exec"
	"strings"
	"syscall"
)

func lockStore(path string) (*os.File, error) {
	f, e := os.OpenFile(path, os.O_RDWR|os.O_CREATE, 0600)
	if e != nil {
		return nil, e
	}
	if e = syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); e != nil {
		f.Close()
		if e == syscall.EWOULDBLOCK {
			return nil, errStoreBusy
		}
		return nil, e
	}
	return f, nil
}

func retryLock(msg string) (bool, error) {
	const script = `on run argv
		try
			set answer to display alert "PoB2-ZH" message (item 1 of argv) as warning buttons {"取消", "重试"} default button "重试" cancel button "取消"
			return (button returned of answer) is "重试"
		on error number -128
			return false
		end try
	end run`
	out, err := exec.Command("/usr/bin/osascript", "-e", script, "--", msg).Output()
	return strings.TrimSpace(string(out)) == "true", err
}

func showError(msg string) {
	_ = exec.Command("/usr/bin/osascript", "-e", "on run argv", "-e", "display alert \"PoB2-ZH\" message (item 1 of argv) as warning", "-e", "end run", "--", msg).Run()
}
