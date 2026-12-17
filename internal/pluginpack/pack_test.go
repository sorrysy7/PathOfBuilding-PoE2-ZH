package pluginpack

import (
	"bytes"
	"compress/gzip"
	"crypto/ed25519"
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

func fixture() (Bundle, ed25519.PrivateKey, ed25519.PublicKey) {
	k := ed25519.NewKeyFromSeed(make([]byte, ed25519.SeedSize))
	files := map[string]string{}
	for name := range required {
		files[name] = "return { value = '测试' }\n"
	}
	b := Bundle{Target: Target{"0.26.0", "1.7.0", "pob2-sg-1", strings.Repeat("b", 64)}, Revision: 1, Files: files}
	return b, k, k.Public().(ed25519.PublicKey)
}

func sign(t *testing.T, b Bundle, key ed25519.PrivateKey) []byte {
	t.Helper()
	raw, err := Sign(b, key)
	if err != nil {
		t.Fatal(err)
	}
	return raw
}

func TestCollectAndVerify(t *testing.T) {
	b, k, p := fixture()
	files, err := Collect(filepath.Join("..", ".."))
	if err != nil {
		t.Fatal(err)
	}
	if len(files) < 25 || files["Adapter/WeaponRules.lua"] == "" || files["ZhCN/Additional.lua"] == "" {
		t.Fatal("incomplete snapshot")
	}
	for _, forbidden := range []string{"Launch.lua", "Adapter/Bootstrap.lua", "ZhCN/WordUpdate.lua", "ZhCN/VersionPanel.lua", "ZhCN/Dict.lua", "ZhCN/Glyphs.lua"} {
		if _, found := files[forbidden]; found {
			t.Fatalf("bundled protected file %s", forbidden)
		}
	}
	b.Files = files
	raw := sign(t, b, k)
	if !bytes.Equal(raw, sign(t, b, k)) {
		t.Fatal("non-deterministic signature")
	}
	got, err := Verify(raw, b.Target, p)
	if err != nil || !reflect.DeepEqual(got, b) {
		t.Fatal("round trip", err)
	}
	t.Logf("%d modules in %d bytes", len(files), len(raw))
}

func TestRejectUnsignedInvalidOrIncompatible(t *testing.T) {
	b, k, p := fixture()
	raw := sign(t, b, k)
	var e envelope
	if err := json.Unmarshal(raw, &e); err != nil {
		t.Fatal(err)
	}
	modified := func(edit func(*envelope)) []byte {
		var env envelope
		if err := json.Unmarshal(raw, &env); err != nil {
			t.Fatal(err)
		}
		edit(&env)
		out, err := json.Marshal(env)
		if err != nil {
			t.Fatal(err)
		}
		return append(out, '\n')
	}
	for name, bad := range map[string][]byte{
		"empty":              nil,
		"excess":             make([]byte, MaxSize+1),
		"truncated":          raw[:len(raw)/2],
		"missing terminator": raw[:len(raw)-1],
		"extra JSON":         append(bytes.Clone(raw), []byte("{}")...),
		"duplicate":          bytes.Replace(raw, []byte("{"), []byte(`{"format":"fake",`), 1),
		"wrong format":       modified(func(e *envelope) { e.Format = "v2" }),
		"no signature":       modified(func(e *envelope) { e.Signature = nil }),
		"modified signature": modified(func(e *envelope) { e.Signature[2] ^= 1 }),
		"tampered payload":   modified(func(e *envelope) { e.Payload[25] ^= 1 }),
	} {
		t.Run(name, func(t *testing.T) {
			if got, err := Verify(bad, b.Target, p); err == nil || got.Files != nil {
				t.Fatal("accepted invalid bundle")
			}
		})
	}
	for _, wrong := range []ed25519.PublicKey{nil, p[:1], make([]byte, ed25519.PublicKeySize)} {
		if _, err := Verify(raw, b.Target, wrong); err == nil {
			t.Fatal("accepted invalid public key")
		}
	}
	for _, priv := range []ed25519.PrivateKey{nil, k[:1], make([]byte, ed25519.PrivateKeySize)} {
		if _, err := Sign(b, priv); err == nil {
			t.Fatal("accepted invalid private key")
		}
	}
	for _, change := range []func(*Target){
		func(u *Target) { u.Engine = "0.27.0" }, func(u *Target) { u.Host = "1.8.0" },
		func(u *Target) { u.ABI = "pob2-sg-2" }, func(u *Target) { u.Contract = strings.Repeat("a", 64) },
	} {
		target := b.Target
		change(&target)
		if _, err := Verify(raw, target, p); err == nil {
			t.Fatal("ignored contract mismatch")
		}
	}
}

// Also exercise the recipient's validation independently of Sign's checks.
func untrusted(t *testing.T, source []byte, k ed25519.PrivateKey, extra bool) []byte {
	t.Helper()
	var buf bytes.Buffer
	z := gzip.NewWriter(&buf)
	if _, err := z.Write(source); err != nil {
		t.Fatal(err)
	}
	if err := z.Close(); err != nil {
		t.Fatal(err)
	}
	if extra {
		buf.WriteString("appended stream")
	}
	raw, err := json.Marshal(envelope{format, buf.Bytes(), ed25519.Sign(k, message(buf.Bytes()))})
	if err != nil {
		t.Fatal(err)
	}
	return append(raw, '\n')
}

func TestRecipientRechecksData(t *testing.T) {
	b, k, p := fixture()
	src, err := json.Marshal(b)
	if err != nil {
		t.Fatal(err)
	}
	dup := bytes.Replace(src, []byte(`"Revision":1`), []byte(`"Revision":2,"Revision":1`), 1)
	for _, raw := range [][]byte{
		untrusted(t, bytes.Repeat([]byte("a"), MaxSize+1), k, false),
		untrusted(t, dup, k, false),
		untrusted(t, src, k, true),
	} {
		if _, err = Verify(raw, b.Target, p); err == nil {
			t.Fatal("missing decode guard")
		}
	}
	for _, revision := range []int{0, -1} {
		b.Revision = revision
		if _, err = Sign(b, k); err == nil {
			t.Fatal("invalid revision")
		}
	}
	b.Revision = 1
	delete(b.Files, "Adapter/Main.lua")
	if _, err = Sign(b, k); err == nil {
		t.Fatal("missing module")
	}
	src, _ = json.Marshal(b)
	if _, err = Verify(untrusted(t, src, k, false), b.Target, p); err == nil {
		t.Fatal("accepted incomplete signed package")
	}
}

func TestModuleBoundary(t *testing.T) {
	b, k, p := fixture()
	for _, name := range []string{
		"Adapter/GearAdvisor/../Main.lua", "../Adapter/GearAdvisor/Foo.lua", "Adapter/CalcFixes//Extra.lua",
		"Adapter/CalcFixes/foo.lua.lua", "Adapter/GearAdvisor/Foo.dll", "Adapter/CalcFixes/CON.lua",
		"Adapter/GearAdvisor/main.lua", "Adapter/CalcFixes/MAIN.lua", "Adapter/GearAdvisor/Nul.lua", "Adapter/GearAdvisor/COM1.lua",
		"Adapter/GearAdvisor/Ü.lua", "Adapter/GearAdvisor/extra.lua:stream", "Adapter/CalcFixes/Script.LUA",
		"Adapter/GearAdvisor/Script.lua ", "Adapter/CalcFixes/.lua", "Adapter/GearAdvisor/nested/X.lua",
		"Adapter/Bootstrap.lua", "Adapter/PluginUpdate.lua", "Modules/Main.lua", "Launch.lua", "ZhCN/WordUpdate.lua",
		"ZhCN/VersionPanel.lua", "ZhCN/WordRequest.lua", "ZhCN/WordPack.lua", "ZhCN/Glyphs.lua",
		"Adapter\\CalcFixes\\Bad.lua", "/Adapter/GearAdvisor/Foo.lua",
	} {
		b.Files[name] = "return true"
		if _, err := Sign(b, k); err == nil {
			t.Errorf("allowed %q", name)
		}
		src, _ := json.Marshal(b)
		if _, err := Verify(untrusted(t, src, k, false), b.Target, p); err == nil {
			t.Errorf("verified %q", name)
		}
		delete(b.Files, name)
	}
	for _, s := range []string{"", "  ", "a\x00b", "\x1bLJ", "\xff", "\x7f", strings.Repeat("<", MaxSize/2)} {
		b.Files["Adapter/CalcFixes/Helper.lua"] = s
		if _, err := Sign(b, k); err == nil {
			t.Fatal("invalid body accepted")
		}
	}
	b.Files["Adapter/CalcFixes/Helper.lua"] = "return true"
	if _, err := Sign(b, k); err != nil {
		t.Fatal(err)
	}
}

func TestCollectRejectsLinksAndMissingFiles(t *testing.T) {
	root := t.TempDir()
	for name := range required {
		path := filepath.Join(root, "overlay", name)
		if strings.HasPrefix(name, "Adapter/") {
			path = filepath.Join(root, "plugins", strings.TrimPrefix(name, "Adapter/"))
		}
		if err := os.MkdirAll(filepath.Dir(path), 0700); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte("return true"), 0600); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := Collect(root); err != nil {
		t.Fatal(err)
	}
	main := filepath.Join(root, "plugins", "GearAdvisor", "Main.lua")
	if err := os.Remove(main); err != nil {
		t.Fatal(err)
	}
	if _, err := Collect(root); err == nil {
		t.Fatal("missing file accepted")
	}
	if err := os.Symlink(filepath.Join(root, "plugins", "Manager.lua"), main); err != nil {
		t.Skip(err)
	}
	if _, err := Collect(root); err == nil {
		t.Fatal("symlink accepted")
	}
}
