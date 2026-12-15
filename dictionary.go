package main

import (
	"bytes"
	"embed"
	"encoding/json"
	"fmt"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"unicode/utf8"
)

//go:embed lang
var language embed.FS

// This parser is deliberately limited to the five pinned catalogs. Never
// interpret translated text as source: all output strings are quoted.
func parsePO(data []byte, add func(string, string)) error {
	var k, v string
	var field *string
	flush := func() {
		if k != "" && v != "" {
			add(strings.TrimSpace(k), strings.TrimSpace(v))
		}
		k, v, field = "", "", nil
	}
	for _, line := range strings.Split(string(data), "\n") {
		s := strings.TrimSpace(line)
		switch {
		case s == "":
			flush()
			continue
		case strings.HasPrefix(s, "#"):
			continue
		case strings.HasPrefix(s, "msgid "):
			flush()
			field = &k
			s = s[6:]
		case strings.HasPrefix(s, "msgstr "):
			field = &v
			s = s[7:]
		case !strings.HasPrefix(s, "\"") || field == nil:
			return fmt.Errorf("无法识别的 PO 行: %.70s", s)
		}
		t, err := strconv.Unquote(s)
		if err != nil {
			return fmt.Errorf("无法解码 PO: %.70s (%w)", s, err)
		}
		*field += t
	}
	flush()
	return nil
}

type converter struct {
	words map[string]string
	max   int
}

func loadConverter() (*converter, error) {
	c := &converter{words: map[string]string{}}
	for _, file := range []string{"lang/TSCharacters.txt", "lang/TSPhrases.txt"} {
		b, e := language.ReadFile(file)
		if e != nil {
			return nil, e
		}
		for _, s := range strings.Split(string(b), "\n") {
			f := strings.Fields(s)
			if len(f) < 2 || strings.HasPrefix(f[0], "#") {
				continue
			}
			c.words[f[0]] = f[1]
			c.max = max(c.max, utf8.RuneCountInString(f[0]))
		}
	}
	return c, nil
}

var terms = strings.NewReplacer("意志上限", "精魂上限", "最大意志", "最大精魂", "机率", "几率", "暴击伤害倍率", "暴击伤害加成", "物品栏位", "物品栏", "盛怒", "怒气", "法力", "魔力", "冰冷伤害", "冰霜伤害", "冰冷抗性", "冰霜抗性", "点意志", "点精魂", "範围", "范围", "曝晒", "曝露")

func (c *converter) convert(s string) string {
	r := []rune(s)
	var b strings.Builder
	for len(r) > 0 {
		n := min(len(r), c.max)
		for n > 0 {
			if word, ok := c.words[string(r[:n])]; ok {
				b.WriteString(word)
				break
			}
			n--
		}
		if n == 0 {
			b.WriteRune(r[0])
			n = 1
		}
		r = r[n:]
	}
	return terms.Replace(b.String())
}

var (
	numbers     = regexp.MustCompile(`[+-]?[0-9]+(\.[0-9]+)?`)
	english     = regexp.MustCompile(`[a-zA-Z]`)
	chinese     = regexp.MustCompile(`[一-鿿㐀-䶿]`)
	placeholder = regexp.MustCompile(`\{[0-9]+\}`)
	signed      = regexp.MustCompile(`[+-]\{`)
	controls    = regexp.MustCompile(`[\x00-\x08\x0b\x0c\x0e-\x1f]`)
	format      = regexp.MustCompile(`%[-0-9.]*[sdfg]`)
	increased   = regexp.MustCompile(`提高|增加|提升|上升|增大`)
	reduced     = regexp.MustCompile(`降低|减少|减低|下降|缩短`)
	ranks       = regexp.MustCompile(`^(.+) (I{1,3}|IV|V|VI)$`)
)

func tokens(re *regexp.Regexp, s string) string { return strings.Join(re.FindAllString(s, -1), ",") }
func validStat(k, v string) bool {
	if float64(utf8.RuneCountInString(v)) < float64(utf8.RuneCountInString(k))*.175 {
		return false
	}
	lower := strings.ToLower(k)
	for _, pair := range [][2]string{{"damage", "伤害"}, {"resistance", "抗性"}, {"speed", "速度"}, {"mana", "魔力"}, {"life", "生命"}, {"spirit", "精魂"}, {"energy shield", "能量护盾"}, {"lightning", "闪电"}, {"chaos", "混沌"}, {"physical", "物理"}} {
		if strings.Contains(lower, pair[0]) && !strings.Contains(v, pair[1]) {
			return false
		}
	}
	if strings.Contains(lower, "increased") && !increased.MatchString(v) {
		return false
	}
	if strings.Contains(lower, "reduced") && !reduced.MatchString(v) {
		return false
	}
	return true
}
func luaQuote(s string) string {
	// Keep UTF-8 bytes and use Lua 5.1 decimal escapes for control bytes.
	var b strings.Builder
	b.WriteByte('"')
	for i := 0; i < len(s); i++ {
		c := s[i]
		switch {
		case c == '"' || c == '\\':
			b.WriteByte('\\')
			b.WriteByte(c)
		case c < 32 || c == 127:
			fmt.Fprintf(&b, "\\%03d", c)
		default:
			b.WriteByte(c)
		}
	}
	b.WriteByte('"')
	return b.String()
}
func appendTable(out *bytes.Buffer, name string, table map[string]string) {
	keys := make([]string, 0, len(table))
	for key := range table {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	// Split below LuaJIT's per-function constant limit.
	for i, k := range keys {
		if i%2600 == 0 {
			out.WriteString("do local function part(t)\n")
		}
		fmt.Fprintf(out, "t[%s]=%s\n", luaQuote(k), luaQuote(table[k]))
		if (i+1)%2600 == 0 || i == len(keys)-1 {
			fmt.Fprintf(out, "end part(%s) end\n", name)
		}
	}
}
func loadTerms(file string) (map[string]string, error) {
	var d map[string]string
	b, err := language.ReadFile("lang/" + file + ".json")
	if err != nil {
		return nil, err
	}
	err = json.Unmarshal(b, &d)
	return d, err
}
func buildDictionary(catalogs map[string][]byte) ([]byte, error) {
	c, err := loadConverter()
	if err != nil {
		return nil, err
	}
	d := map[string]string{}
	templates := map[string]string{}
	conflict := map[string]bool{}
	for _, group := range catalogOrder {
		err = parsePO(catalogs[group], func(k, v string) {
			if k == "" || v == "" || controls.MatchString(k+v) || strings.Count(k, "%") != strings.Count(v, "%") {
				return
			}
			v = c.convert(v)
			if group == "stats" {
				if !validStat(k, v) {
					return
				}
				if strings.Contains(k, "{") {
					if !placeholder.MatchString(k) || tokens(placeholder, k) != tokens(placeholder, v) || tokens(signed, k) != tokens(signed, v) {
						return
					}
					seen := map[string]bool{}
					for _, p := range placeholder.FindAllString(k, -1) {
						if seen[p] {
							return
						}
						seen[p] = true
					}
					a, b := placeholder.ReplaceAllString(k, "@"), placeholder.ReplaceAllString(v, "@")
					if strings.ContainsAny(a+b, "{}^") || strings.Contains(k+v, "@") || numbers.MatchString(a+b) || len(k) >= 400 || strings.Contains(v, "<") {
						return
					}
					if old, ok := templates[a]; ok && old != b {
						conflict[a] = true
					}
					templates[a] = b
					return
				}
			}
			if len(k) > 650 || !english.MatchString(k) || !chinese.MatchString(v) || k == v || strings.ContainsAny(k+v, "^{") || strings.Contains(k, "http") || format.MatchString(k) || tokens(numbers, k) != tokens(numbers, v) {
				return
			}
			d[k] = v
		})
		if err != nil {
			return nil, fmt.Errorf("%s.po: %w", group, err)
		}
	}
	for k := range conflict {
		delete(templates, k)
	}
	ui, err := loadTerms("ui")
	if err != nil {
		return nil, err
	}
	manual, err := loadTerms("manual")
	if err != nil {
		return nil, err
	}
	for k, v := range ui {
		d[k] = v
	}
	for k, v := range manual {
		d[k] = v
	}
	for k := range d {
		if m := ranks.FindStringSubmatch(k); m != nil && manual[m[1]] != "" {
			d[k] = manual[m[1]] + " " + m[2]
		}
		if len(k) == 1 && english.MatchString(k) {
			delete(d, k)
		}
	}
	for _, k := range []string{"Rapid Attacks", "Living Lightning", "Rage", "Prolonged Duration", "Magnified Area", "Galvanising Blades", "Ancestral Call", "Charge Profusion", "Efficiency", "Precision", "Vitality", "Close Combat"} {
		if v := manual[k]; v != "" {
			for _, s := range []string{" I", " II", " III"} {
				d[k+s] = v + s
			}
		}
	}
	for k := range d {
		if base, ok := strings.CutSuffix(k, ":"); ok && d[base] != "" {
			d[k] = d[base] + ":"
		}
	}
	if len(d) < 15000 || len(templates) < 10000 {
		return nil, fmt.Errorf("词库不完整：%d / %d", len(d), len(templates))
	}
	fmt.Printf("生成 %d 条译文和 %d 条数值模板。\n", len(d), len(templates))
	var out bytes.Buffer
	out.WriteString("-- Local display strings. See ZhCN/NOTICE.txt for attribution.\nlocal dict,templates={},{}\n")
	appendTable(&out, "dict", d)
	appendTable(&out, "templates", templates)
	out.WriteString("return {dict=dict, templates=templates}\n")
	return out.Bytes(), nil
}
