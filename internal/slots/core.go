package slots

import (
	"encoding/xml"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

// CoreReport describes installation metadata, never a runnable candidate.
// Neither a version string nor a matching manifest authenticates its files.
// Runtime selection must always go through Verify / Stage.
type CoreReport struct {
	Status, Declared, Found, Other string
}

func regularDir(path string) bool {
	info, err := os.Lstat(path)
	return err == nil && info.IsDir()
}

func manifestVersion(dir string) (number, hash string) {
	const maxSize = 4 << 20
	if !regularDir(dir) {
		return "", ""
	}
	path := filepath.Join(dir, "manifest.xml")
	meta, err := os.Lstat(path)
	if err != nil || !meta.Mode().IsRegular() || meta.Size() > maxSize {
		return "", ""
	}
	f, err := os.Open(path)
	if err != nil {
		return "", ""
	}
	defer f.Close()
	data, err := io.ReadAll(io.LimitReader(f, maxSize+1))
	var doc struct {
		XMLName  xml.Name `xml:"PoBVersion"`
		Versions []struct {
			Number string `xml:"number,attr"`
		} `xml:"Version"`
	}
	if err != nil || len(data) > maxSize || xml.Unmarshal(data, &doc) != nil ||
		len(doc.Versions) != 1 || !version.MatchString(doc.Versions[0].Number) {
		return "", ""
	}
	return doc.Versions[0].Number, Digest(data)
}

func Newer(a, b string) bool {
	if b == "" {
		return a != ""
	}
	if a == "" {
		return false
	}
	right := strings.Split(b, ".")
	for i, n := range strings.Split(a, ".") {
		x, _ := strconv.Atoi(n)
		y, _ := strconv.Atoi(right[i])
		if x != y {
			return x > y
		}
	}
	return false
}

// InspectCore follows the install layout, even during a rollback to an older
// runtime. Report a second manually placed release separately, never activate it.
func InspectCore(source string, installed Layout) CoreReport {
	if !version.MatchString(installed.Engine) || source == "" {
		return CoreReport{Status: "unknown"}
	}
	report := CoreReport{Status: "missing", Declared: installed.Engine}
	base := filepath.Join(source, "Core")
	if !regularDir(base) {
		return report
	}
	path := filepath.Join(base, installed.Engine)
	n, sum := manifestVersion(path)
	report.Found = n
	switch {
	case n == "":
		if _, err := os.Lstat(filepath.Join(path, "manifest.xml")); !os.IsNotExist(err) {
			report.Status = "invalid"
		}
	case n != installed.Engine:
		report.Status = "different"
	case sum != installed.Files["manifest.xml"]:
		report.Status = "changed"
	default:
		report.Status = "same"
	}
	// Some users unpack the original at Core/ or under a new version.
	// Only inspect bounded, local version directories. Ignore unrelated files.
	if v, _ := manifestVersion(base); v != n {
		report.Other = v
	}
	dir, err := os.Open(base)
	if err != nil {
		return report
	}
	defer dir.Close()
	entries, _ := dir.ReadDir(32)
	for _, entry := range entries {
		name := entry.Name()
		if name == installed.Engine || !entry.IsDir() || !version.MatchString(strings.TrimPrefix(name, "v")) {
			continue
		}
		v, _ := manifestVersion(filepath.Join(base, name))
		if v != n && Newer(v, report.Other) {
			report.Other = v
		}
	}
	return report
}

// ManifestNumber is advisory. Engine updates additionally verify every file.
func ManifestNumber(dir string) string {
	v, _ := manifestVersion(dir)
	return v
}
