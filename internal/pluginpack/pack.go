// Package pluginpack validates complete, signed Lua updates. The launcher
// and its embedded public key are outside the set of updatable files.
package pluginpack

import (
	"bytes"
	"compress/gzip"
	"crypto/ed25519"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"regexp"
	"strings"
	"unicode/utf8"
)

const MaxSize = 4 << 20
const format = "PoB2-ZH-plugin-v1"

//go:embed release.pub
var releaseKey string

func PublicKey() ed25519.PublicKey {
	key, err := hex.DecodeString(strings.TrimSpace(releaseKey))
	if err != nil || len(key) != ed25519.PublicKeySize {
		return nil
	}
	return ed25519.PublicKey(key)
}

type Target struct{ Engine, Host, ABI, Contract string }

type Bundle struct {
	Target
	Revision int
	Files    map[string]string
}

type envelope struct {
	Format    string `json:"format"`
	Payload   []byte `json:"payload"`
	Signature []byte `json:"signature"`
}

var (
	version = regexp.MustCompile(`^[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}$`)
	abi     = regexp.MustCompile(`^[a-zA-Z0-9][a-zA-Z0-9._-]{0,63}$`)
	digest  = regexp.MustCompile(`^[0-9a-f]{64}$`)
	module  = regexp.MustCompile(`^Adapter/(CalcFixes|GearAdvisor)/([A-Za-z_][A-Za-z0-9_]{0,63})\.lua$`)
	device  = regexp.MustCompile(`(?i)^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])$`)
)

// Only the two feature directories can grow on this host. A snapshot cannot
// remove an existing module or update the bootstrap or the updater itself.
var required = func() map[string]bool {
	files := make(map[string]bool)
	for dir, names := range map[string]string{
		"Adapter":             "Classes Main WeaponRules Catalog Manager",
		"Adapter/CalcFixes":   "ConditionalGains Main PassiveOptions Passives Rules",
		"Adapter/GearAdvisor": "Affixes Engine Equipment ItemCard Main Overview Preview Rankings Report Session",
		"ZhCN":                "Additional Rules TreeInput zh Render",
	} {
		for _, name := range strings.Fields(names) {
			files[dir+"/"+name+".lua"] = true
		}
	}
	return files
}()

func allowed(name string) bool {
	if required[name] {
		return true
	}
	m := module.FindStringSubmatch(name)
	return m != nil && !device.MatchString(m[2])
}

func validateFiles(files map[string]string) error {
	if len(files) > 256 {
		return errors.New("插件文件过多")
	}
	for name := range required {
		if _, ok := files[name]; !ok {
			return fmt.Errorf("缺少插件模块 %s", name)
		}
	}
	seen := map[string]bool{}
	total := 0
	for name, source := range files {
		if !allowed(name) || seen[strings.ToLower(name)] {
			return fmt.Errorf("插件模块名称无效或冲突 %q", name)
		}
		seen[strings.ToLower(name)] = true
		total += len(source)
		if total > MaxSize {
			return errors.New("插件内容过大")
		}
		if !utf8.ValidString(source) || strings.TrimSpace(source) == "" {
			return fmt.Errorf("插件不是有效的 UTF-8 源码 %s", name)
		}
		for _, ch := range source {
			if (ch < 32 && ch != '\n' && ch != '\t' && ch != '\r') || ch == 127 {
				return fmt.Errorf("插件包含非文本数据 %s", name)
			}
		}
	}
	return nil
}

func (b Bundle) validate() error {
	if !version.MatchString(b.Engine) || !version.MatchString(b.Host) || !abi.MatchString(b.ABI) || !digest.MatchString(b.Contract) {
		return errors.New("插件兼容信息无效")
	}
	if b.Revision < 1 || b.Revision > 2147483647 {
		return errors.New("插件修订号无效")
	}
	return validateFiles(b.Files)
}

// Domain separation keeps this key's signatures specific to this format.
func message(payload []byte) []byte {
	return append([]byte(format+"\x00"), payload...)
}

func Sign(b Bundle, private ed25519.PrivateKey) ([]byte, error) {
	if len(private) != ed25519.PrivateKeySize || !ed25519.NewKeyFromSeed(private.Seed()).Equal(private) {
		return nil, errors.New("签名私钥无效")
	}
	if err := b.validate(); err != nil {
		return nil, err
	}
	src, err := json.Marshal(b)
	if err != nil {
		return nil, err
	}
	if len(src) > MaxSize {
		return nil, errors.New("插件解压后超过 4 MiB")
	}
	var buf bytes.Buffer
	w := gzip.NewWriter(&buf)
	if _, err = w.Write(src); err != nil {
		return nil, err
	}
	if err = w.Close(); err != nil {
		return nil, err
	}
	pkg := envelope{format, buf.Bytes(), ed25519.Sign(private, message(buf.Bytes()))}
	raw, err := json.Marshal(pkg)
	if err != nil {
		return nil, err
	}
	if len(raw)+1 > MaxSize {
		return nil, errors.New("插件包超过 4 MiB")
	}
	return append(raw, '\n'), nil
}

// Require exactly the JSON encoding emitted by Sign. This also rejects
// duplicate properties, alternative spellings and ambiguous file maps.
func decode(data []byte, out any) error {
	if err := json.Unmarshal(data, out); err != nil {
		return errors.New("插件包 JSON 无效")
	}
	canonical, err := json.Marshal(out)
	if err != nil || !bytes.Equal(canonical, data) {
		return errors.New("插件包格式不规范")
	}
	return nil
}

// Verify authenticates the compressed bytes before any decompression. Neither
// a network response nor a cached copy may provide its own verification key.
func Verify(raw []byte, target Target, public ed25519.PublicKey) (Bundle, error) {
	var zero Bundle
	if len(public) != ed25519.PublicKeySize {
		return zero, errors.New("未配置有效的发行公钥")
	}
	if len(raw) == 0 || len(raw) > MaxSize || raw[len(raw)-1] != '\n' {
		return zero, errors.New("插件包长度无效")
	}
	var pkg envelope
	if err := decode(raw[:len(raw)-1], &pkg); err != nil {
		return zero, err
	}
	if pkg.Format != format || !ed25519.Verify(public, message(pkg.Payload), pkg.Signature) {
		return zero, errors.New("插件签名校验未通过")
	}
	src := bytes.NewReader(pkg.Payload)
	gz, err := gzip.NewReader(src)
	if err != nil {
		return zero, errors.New("无效的插件压缩格式")
	}
	gz.Multistream(false)
	data, err := io.ReadAll(io.LimitReader(gz, MaxSize+1))
	closeErr := gz.Close()
	if err != nil || closeErr != nil || len(data) > MaxSize || src.Len() != 0 {
		return zero, errors.New("插件包损坏或解压后超过 4 MiB")
	}
	var b Bundle
	if err := decode(data, &b); err != nil {
		return zero, err
	}
	if b.Target != target {
		return zero, errors.New("插件与原版、宿主或兼容清单不匹配")
	}
	if err := b.validate(); err != nil {
		return zero, err
	}
	return b, nil
}
