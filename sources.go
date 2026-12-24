package main

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
)

type source struct {
	name, url, checksum string
	limit               int64
}

var portable = source{"PathOfBuildingCommunity-PoE2-Portable.zip",
	"https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/download/v0.28.0/PathOfBuildingCommunity-PoE2-Portable.zip",
	"c16c5187a75c4ebab14875ec69bd3e67941423b14cc9077f838d424d90a71d60", 495745946}
var macDMG = source{"PathOfBuilding-Mac-PoE2.dmg",
	"https://github.com/stevschmid/PathOfBuilding-Mac/releases/download/mac-v0.1.4/PathOfBuilding-Mac-PoE2.dmg",
	"6a2dd58ee842969d830fafd447bf3e95b5cb0845eea6c8b6e52877bbddd9d676", 286598962}

const translationRev = "8bca2c7351c7f18cd8eb4b5ba345e0b49f3c11ed"
const translationPath = "/locale/zh_TW/LC_MESSAGES/"
const translationURL = "https://raw.githubusercontent.com/woolkingx/PathOfBuilding-PoE2-i18n/" + translationRev + translationPath

var catalogOrder = []string{"stats", "items", "passives", "skills", "pob"}
var catalogHashes = map[string]string{
	"pob":      "da05971a619cef18f63e8ca71bcf59b573a73d2f26ecbea8bfbe5595464d5719",
	"stats":    "ce6a596ed0c91a9be713ffaedbd9246c27267a5eb27e4a994725708c2376b612",
	"skills":   "b1575f28cc4bec0ab4e88b6bde90b5824cc9bf80ceacc284472c707159420239",
	"passives": "12bd8d18ed815e5a0d865c59d109cb49bd007743cee991e5319184988b538e34",
	"items":    "f3d07d1168f0316d91d2ecaa7386b550ebeba546ed22e11d6a1bda90ad092ac6",
}

// Fixed byte lengths for this commit. A partial response must name the same total.
var catalogSizes = map[string]int64{
	"stats": 3588622, "items": 105362, "passives": 113592, "skills": 57924, "pob": 572747,
}

var errIntegrity = errors.New("长度或 SHA-256 校验失败")

func catalog(k string) source {
	return source{k + ".po", translationURL + k + ".po", catalogHashes[k], catalogSizes[k]}
}

func (s source) stream(from io.Reader, to io.Writer) error {
	h := sha256.New()
	n, err := io.Copy(io.MultiWriter(h, to), io.LimitReader(from, s.limit+1))
	if err != nil {
		return err
	}
	if n != s.limit || hex.EncodeToString(h.Sum(nil)) != s.checksum {
		return fmt.Errorf("%s %w", s.name, errIntegrity)
	}
	return nil
}
