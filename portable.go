//go:build !darwin

package main

import "errors"

func assembleMac(dmg, stage, root, res string) error { return errors.New("macOS required") }
