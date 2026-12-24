package main

import (
	"archive/zip"
	"bytes"
	"crypto/sha256"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

func TestNoOverwrite(t *testing.T) {
	for _, mac := range []bool{true, false} {
		d := t.TempDir()
		target := "PoB2-ZH"
		if mac {
			target += ".app"
		}
		test := filepath.Join(d, target, "original")
		if e := write(test, []byte("keep"), 0600); e != nil {
			t.Fatal(e)
		}
		if e := install(d, mac, true); e == nil || !strings.Contains(e.Error(), "目标已存在") {
			t.Fatal(e)
		}
		b, e := os.ReadFile(test)
		if e != nil || string(b) != "keep" {
			t.Fatal(e)
		}
	}
}
func TestHash(t *testing.T) {
	d := t.TempDir()
	for i, payload := range []string{"PoB", "arbitrary", "PoB!"} {
		tmp := t.TempDir()
		if err := os.WriteFile(filepath.Join(d, "test"), []byte(payload), 0600); err != nil {
			t.Fatal(err)
		}
		s := source{"test", "", fmt.Sprintf("%x", sha256.Sum256([]byte("PoB"))), 3}
		if _, err := s.materialize(d, tmp, true); (err == nil) != (i == 0) {
			t.Fatal("wrong hash or size handling", i)
		}
	}
}
func TestRejectUnsafePath(t *testing.T) {
	for _, name := range []string{"../outside", "/absolute", "C:/outside", "a\\..\\outside"} {
		dir := t.TempDir()
		z := filepath.Join(dir, "bad.zip")
		h, e := os.Create(z)
		if e != nil {
			t.Fatal(e)
		}
		w := zip.NewWriter(h)
		if _, e = w.Create(name); e != nil {
			t.Fatal(e)
		}
		if e = w.Close(); e != nil {
			t.Fatal(e)
		}
		if e = h.Close(); e != nil {
			t.Fatal(e)
		}
		if e = unzip(z, filepath.Join(dir, "inner"), ""); e == nil {
			t.Fatal("unsafe path accepted", name)
		}
	}
}
func TestDictionaryInput(t *testing.T) {
	c, e := loadConverter()
	if e != nil {
		t.Fatal(e)
	}
	if got := c.convert("閃電傷害與護甲"); got != "闪电伤害与护甲" {
		t.Fatal(got)
	}
	var b bytes.Buffer
	appendTable(&b, "dict", map[string]string{"A": "中\n\"文\""})
	if !strings.Contains(b.String(), `t["A"]="中\010\"文\""`) {
		t.Fatal(b.String())
	}
	if validStat("increased damage", "减少伤害") {
		t.Fatal("inverted stat")
	}
}
func TestLocalPortable(t *testing.T) {
	// Integration test uses only verified originals, in a fresh output directory.
	d := os.Getenv("POB_TEST_ORIGINALS")
	if d == "" {
		t.Skip("set POB_TEST_ORIGINALS for offline Windows staging")
	}
	if e := install(d, false, true); e != nil {
		t.Fatal(e)
	}
	root := filepath.Join(d, "PoB2-ZH")
	cfg, err := assets.ReadFile("compatibility.json")
	if err != nil {
		t.Fatal(err)
	}
	version, spec, err := slots.Parse(cfg)
	if err != nil {
		t.Fatal(err)
	}
	core, plug := "Core/"+version+"/", "Plugins/"+spec.Plugin+"/"
	for _, name := range []string{
		core + "Path of Building-PoE2.exe", "PoB2-ZH.exe", core + "LICENSE.md", core + "Data/QueryMods.lua",
		plug + "ZhCN/Dict.lua", plug + "Adapter/Classes.lua", plug + "Adapter/Manager.lua", plug + "Adapter/Catalog.lua", plug + "Adapter/WeaponRules.lua",
		plug + "Adapter/CalcFixes/Main.lua", plug + "Adapter/CalcFixes/Rules.lua", plug + "Adapter/CalcFixes/ConditionalGains.lua",
		plug + "Adapter/CalcFixes/ImportRewards.lua", plug + "ZhCN/VersionPanel.lua",
		plug + "Adapter/CalcFixes/SquireMain.lua", plug + "Adapter/CalcFixes/SquireGear.lua",
		plug + "Adapter/CalcFixes/SquireDamage.lua", plug + "Adapter/CalcFixes/CraftRegalia.lua",
		plug + "Adapter/CalcFixes/CraftAnoint.lua", plug + "Adapter/CalcFixes/CraftAugments.lua",
		plug + "Adapter/CalcFixes/HelpMain.lua", plug + "Adapter/CalcFixes/SyncMain.lua",
		plug + "Adapter/CalcFixes/LocalSync.lua", plug + "Adapter/CalcFixes/CnImport.lua", plug + "Adapter/CalcFixes/NinjaImport.lua",
		plug + "Adapter/CalcFixes/Passives.lua", plug + "Adapter/CalcFixes/PassiveOptions.lua", plug + "ZhCN/TreeInput.lua",
		plug + "Adapter/GearAdvisor/Main.lua", plug + "Adapter/GearAdvisor/Session.lua",
		plug + "Adapter/GearAdvisor/Engine.lua", plug + "Adapter/GearAdvisor/Preview.lua",
		plug + "Adapter/GearAdvisor/Affixes.lua", plug + "Adapter/GearAdvisor/Report.lua",
		plug + "Adapter/GearAdvisor/Rankings.lua", plug + "Adapter/GearAdvisor/Overview.lua",
		plug + "Adapter/GearAdvisor/ItemCard.lua", plug + "Adapter/GearAdvisor/Equipment.lua",
	} {
		if _, e := os.Stat(filepath.Join(root, name)); e != nil {
			t.Fatal(e)
		}
	}
}

func TestLocalizedResources(t *testing.T) {
	for _, n := range []string{"ZhCN/Additional.lua", "ZhCN/Rules.lua"} {
		if _, err := assets.ReadFile("overlay/" + n); err != nil {
			t.Fatal(err)
		}
	}
	glyphs, err := assets.ReadFile("overlay/ZhCN/Glyphs.lua")
	if err != nil {
		t.Fatal(err)
	}
	known := map[rune]bool{}
	for _, r := range string(glyphs) {
		known[r] = true
	}
	paths, err := fs.Glob(assets, "overlay/ZhCN/*.lua")
	if err != nil {
		t.Fatal(err)
	}
	if err := fs.WalkDir(assets, "plugins", func(name string, d fs.DirEntry, err error) error {
		if err == nil && !d.IsDir() && strings.HasSuffix(name, ".lua") {
			paths = append(paths, name)
		}
		return err
	}); err != nil {
		t.Fatal(err)
	}
	for _, n := range paths {
		b, err := assets.ReadFile(n)
		if err != nil {
			t.Fatal(err)
		}
		for _, r := range string(b) {
			if r > 127 && !known[r] {
				t.Fatalf("Missing Chinese glyph %q in %s", r, n)
			}
		}
	}
}

func TestReuseWindows(t *testing.T) {
	old := os.Getenv("POB_TEST_REUSE")
	if old == "" {
		t.Skip("set POB_TEST_REUSE to a previously assembled Windows directory")
	}
	dest := os.Getenv("POB_REUSE_DEST")
	if dest == "" {
		dest = t.TempDir()
	}
	if e := installFrom(dest, false, true, old, false); e != nil {
		t.Fatal(e)
	}
}
func TestNoRemoteExecutionInOriginal(t *testing.T) {
	for _, path := range []string{"overlay/Launch.lua", "overlay/Modules/Main.lua", "overlay/Classes/Tooltip.lua"} {
		if _, e := assets.ReadFile(path); e == nil {
			t.Fatal("obsolete overlay in installer", path)
		}
	}
}
