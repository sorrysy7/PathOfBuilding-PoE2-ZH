package slots

import (
	"encoding/json"
	"testing"
)

func TestReleaseAndLegacyLayout(t *testing.T) {
	// The old layout has no Release key. Its exact bytes determine the
	// existing slot ID and profile, so it must not be rewritten on read.
	var l Layout
	if err := json.Unmarshal([]byte(`{"Engine":"0.26.0","Plugin":"1.7.0","ABI":"pob2-sg-1","Channel":"0.26.0-zh.3","Files":{"Launch.lua":"example"}}`), &l); err != nil {
		t.Fatal(err)
	}
	if !l.Valid() || l.Release != "" || l.DisplayVersion() != "1.7.0" {
		t.Fatal("legacy layout lost the original host display version")
	}
	l.Release = ClientVersion
	if !l.Valid() || l.DisplayVersion() != "1.8.0" || l.Plugin != "1.7.0" ||
		sourceName(l, "Launch.lua") != "Plugins/1.7.0/Bootstrap.lua" {
		t.Fatal("release changed the signed plugin directory or displayed the wrong version")
	}
	for _, invalid := range []string{"1.7.1-preview", "1.7", "../../1.7.1", "1.7.1\n"} {
		l.Release = invalid
		if l.Valid() {
			t.Errorf("accepted invalid release %q", invalid)
		}
	}
}
