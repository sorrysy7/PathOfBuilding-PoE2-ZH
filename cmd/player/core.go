package main

import (
	"os"
	"path/filepath"
	"strings"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

// Only the launcher knows the actual installation directory. Never accept a
// file path from Lua and never expose paths or manifest contents to plugins.
func (p *player) reportCore(dir string, installed slots.Layout) error {
	info := slots.InspectCore(p.source, installed)
	parts := []string{info.Status, info.Declared, info.Found, info.Other}
	for i, s := range parts {
		if s == "" {
			parts[i] = "-"
		}
	}
	return replace(dir, "core.txt", []byte(strings.Join(parts, " ")+"\n"))
}

func (p *player) pollCore(dir string, installed slots.Layout) {
	marker := filepath.Join(dir, "core-request.txt")
	if _, err := os.Lstat(marker); err != nil {
		return
	}
	// Acknowledge only after publication. Never relabel stale data as fresh.
	if p.reportCore(dir, installed) != nil {
		_ = os.Remove(filepath.Join(dir, "core.txt"))
	}
	_ = os.Remove(marker)
}
