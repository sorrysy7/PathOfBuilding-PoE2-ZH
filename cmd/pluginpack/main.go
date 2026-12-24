// Command pluginpack signs and verifies one complete plugin snapshot.
// Run from the repository root. This command never connects to the network.
package main

import (
	"crypto/ed25519"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"runtime"
	"strings"

	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/pluginpack"
	"github.com/sorrysy7/PathOfBuilding-PoE2-ZH/internal/slots"
)

const pubFile = "internal/pluginpack/release.pub"

func defaultKey() (string, error) {
	home, err := os.UserHomeDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(home, ".config", "PoB2-ZH", "plugin-signing.key"), nil
}

func readFile(path string, limit int, secret bool) ([]byte, error) {
	info, err := os.Lstat(path)
	if err != nil {
		return nil, err
	}
	if !info.Mode().IsRegular() || info.Size() > int64(limit) {
		return nil, errors.New("输入文件无效、包含链接或过大")
	}
	if secret && runtime.GOOS != "windows" && info.Mode().Perm()&0077 != 0 {
		return nil, errors.New("请把签名私钥权限设为 0600")
	}
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	if now, e := f.Stat(); e != nil || !os.SameFile(info, now) {
		return nil, errors.New("输入文件已变化")
	}
	b, err := io.ReadAll(io.LimitReader(f, int64(limit)+1))
	if len(b) > limit {
		return nil, errors.New("文件超出长度限制")
	}
	return b, err
}

func write(f *os.File, data []byte) error {
	_, err := f.Write(data)
	if err == nil {
		err = f.Sync()
	}
	if closeErr := f.Close(); err == nil {
		err = closeErr
	}
	return err
}

func keygen(keyPath, publicPath string) error {
	// release.pub is checked in as an empty embed placeholder before the
	// first release. Never rotate a pin in an already configured checkout.
	info, err := os.Lstat(publicPath)
	if err != nil {
		return err
	}
	if !info.Mode().IsRegular() || info.Size() != 0 {
		return errors.New("发行公钥已有内容或路径无效，未覆盖")
	}
	if err = os.MkdirAll(filepath.Dir(keyPath), 0700); err != nil {
		return err
	}
	pub, key, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		return err
	}
	f, err := os.OpenFile(keyPath, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if err != nil {
		return fmt.Errorf("未创建私钥，拒绝覆盖已有文件：%w", err)
	}
	if err = write(f, []byte(hex.EncodeToString(key.Seed())+"\n")); err != nil {
		_ = os.Remove(keyPath)
		return err
	}
	pin, err := os.OpenFile(publicPath, os.O_WRONLY, 0)
	if err != nil {
		return err
	}
	if now, e := pin.Stat(); e != nil || !os.SameFile(info, now) || now.Size() != 0 {
		pin.Close()
		return errors.New("发行公钥已变化，未覆盖")
	}
	return write(pin, []byte(hex.EncodeToString(pub)+"\n"))
}

func signingKey(path string) (ed25519.PrivateKey, error) {
	raw, err := readFile(path, 128, true)
	if err != nil {
		return nil, err
	}
	seed, err := hex.DecodeString(strings.TrimSpace(string(raw)))
	if err != nil || len(seed) != ed25519.SeedSize {
		return nil, errors.New("签名私钥格式无效")
	}
	return ed25519.NewKeyFromSeed(seed), nil
}

func target() (pluginpack.Target, error) {
	var empty pluginpack.Target
	b, err := readFile("compatibility.json", 1<<20, false)
	if err != nil {
		return empty, err
	}
	engine, spec, err := slots.Parse(b)
	if err != nil {
		return empty, err
	}
	return pluginpack.Target{Engine: engine, Host: spec.Plugin, ABI: slots.ABI, Contract: slots.Digest(b)}, nil
}

func export(path string, raw []byte) error {
	if err := os.MkdirAll(filepath.Dir(path), 0755); err != nil {
		return err
	}
	f, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0644)
	if err != nil {
		return err
	}
	if err = write(f, raw); err != nil {
		_ = os.Remove(path)
	}
	return err
}

func run(args []string, out io.Writer) error {
	usage := errors.New("用法：pluginpack keygen | pack -revision N -out FILE | verify -in FILE | engine -from VERSION -platform OS-ARCH -source DIR -archive FILE -out DIR")
	if len(args) == 0 {
		return usage
	}
	mode := args[0]
	if mode == "engine" {
		return engine(args[1:], out)
	}
	flags := flag.NewFlagSet(mode, flag.ContinueOnError)
	var keyPath, output, input string
	var revision int
	switch mode {
	case "keygen", "pack":
		flags.StringVar(&keyPath, "key", "", "签名私钥路径，默认 ~/.config/PoB2-ZH/plugin-signing.key")
		if mode == "pack" {
			flags.IntVar(&revision, "revision", 0, "递增的插件修订号")
			flags.StringVar(&output, "out", "", "输出 JSON 文件路径（必须是新文件）")
		}
	case "verify":
		flags.StringVar(&input, "in", "", "待验证的插件包")
	default:
		return usage
	}
	if err := flags.Parse(args[1:]); err != nil {
		return err
	}
	if flags.NArg() != 0 {
		return usage
	}
	if mode != "verify" && keyPath == "" {
		var err error
		if keyPath, err = defaultKey(); err != nil {
			return err
		}
	}
	if mode == "keygen" {
		if err := keygen(keyPath, pubFile); err != nil {
			return err
		}
		_, err := fmt.Fprintf(out, "发行公钥已写入 %s，请妥善保管本机私钥，切勿提交私钥。\n", pubFile)
		return err
	}
	if mode == "pack" && (output == "" || revision < 1 || revision > 2147483647) || mode == "verify" && input == "" {
		return usage
	}
	t, err := target()
	if err != nil {
		return err
	}
	pub := pluginpack.PublicKey()
	if pub == nil {
		return errors.New("没有可用的发行公钥，请先生成密钥并重新编译")
	}
	var raw []byte
	if mode == "pack" {
		key, err := signingKey(keyPath)
		if err != nil {
			return err
		}
		if !key.Public().(ed25519.PublicKey).Equal(pub) {
			return errors.New("签名私钥与当前内嵌公钥不匹配")
		}
		files, err := pluginpack.Collect(".")
		if err != nil {
			return err
		}
		raw, err = pluginpack.Sign(pluginpack.Bundle{Target: t, Revision: revision, Files: files}, key)
		if err != nil {
			return err
		}
	} else {
		raw, err = readFile(input, pluginpack.MaxSize, false)
		if err != nil {
			return err
		}
	}
	b, err := pluginpack.Verify(raw, t, pub)
	if err != nil {
		return err
	}
	if mode == "pack" {
		if err = export(output, raw); err != nil {
			return err
		}
	}
	return json.NewEncoder(out).Encode(map[string]any{
		"engine": b.Engine, "host": b.Host, "revision": b.Revision, "files": len(b.Files), "bytes": len(raw), "sha256": slots.Digest(raw),
	})
}

func main() {
	if err := run(os.Args[1:], os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
