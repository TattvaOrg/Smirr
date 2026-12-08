package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestFormatVersion(t *testing.T) {
	tests := []struct {
		name string
		st   map[string]string
		want string
	}{
		{
			name: "release channel",
			st:   map[string]string{"channel": "release", "channel_pref": "release", "installed": "v0.0.2", "installed_version": "0.0.2"},
			want: "DewShell 0.0.2 (release)",
		},
		{
			name: "rolling main channel",
			st:   map[string]string{"channel": "commit", "channel_pref": "main", "installed": "d2d2c28abcdef1234567890", "installed_version": "0.5.3"},
			want: "DewShell rolling main (d2d2c28)",
		},
		{
			name: "local fallback",
			st:   map[string]string{"channel": "local", "installed": "local", "installed_version": "0.5.3"},
			want: "DewShell 0.5.3 (local)",
		},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			if got := formatVersion(tc.st); got != tc.want {
				t.Fatalf("formatVersion() = %q, want %q", got, tc.want)
			}
		})
	}
}

func TestMakeSounds(t *testing.T) {
	dir := t.TempDir()
	if code := cmdMakeSounds(dir); code != 0 {
		t.Fatalf("cmdMakeSounds() = %d, want 0", code)
	}
	expected := []string{"alarm", "charge", "glass", "lock", "pop", "shutter", "timer", "tink", "trash", "unlock"}
	for _, name := range expected {
		fi, err := os.Stat(filepath.Join(dir, name+".wav"))
		if err != nil {
			t.Fatalf("missing %s.wav: %v", name, err)
		}
		if fi.Size() <= 44 {
			t.Fatalf("%s.wav too small: %d", name, fi.Size())
		}
	}
}

func TestJSONMerge(t *testing.T) {
	dir := t.TempDir()
	fp := filepath.Join(dir, "settings.json")
	if err := os.WriteFile(fp, []byte(`{"existing": true, "barStyle": "glass"}`), 0o644); err != nil {
		t.Fatal(err)
	}
	if code := cmdJSONMerge(fp, `{"barStyle": "blur", "windowCapture": false}`); code != 0 {
		t.Fatalf("cmdJSONMerge() = %d, want 0", code)
	}
	data, err := os.ReadFile(fp)
	if err != nil {
		t.Fatal(err)
	}
	s := string(data)
	for _, sub := range []string{`"existing": true`, `"barStyle": "blur"`, `"windowCapture": false`} {
		if !contains(s, sub) {
			t.Fatalf("merged JSON %q missing %q", s, sub)
		}
	}
}

func TestSaveConfigBundle(t *testing.T) {
	dir := t.TempDir()
	replacePath := filepath.Join(dir, "nested", "dewdock", "settings.json")
	mergePath := filepath.Join(dir, "nested", "dewlock", "settings.json")

	if err := os.MkdirAll(filepath.Dir(mergePath), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(mergePath, []byte(`{"existing": "keep", "mediaSlot": "top"}`), 0o644); err != nil {
		t.Fatal(err)
	}

	payload := `{"files":[` +
		`{"path":"` + replacePath + `","data":{"darkMode":true,"accent":"#0a84ff"},"merge":false},` +
		`{"path":"` + mergePath + `","data":{"mediaSlot":"bottom"},"merge":true}` +
		`]}`
	if code := cmdSaveConfig([]string{payload}); code != 0 {
		t.Fatalf("cmdSaveConfig() = %d, want 0", code)
	}

	gotReplace, err := os.ReadFile(replacePath)
	if err != nil {
		t.Fatal(err)
	}
	for _, sub := range []string{`"darkMode": true`, `"accent": "#0a84ff"`} {
		if !contains(string(gotReplace), sub) {
			t.Fatalf("replace file %q missing %q", string(gotReplace), sub)
		}
	}

	gotMerge, err := os.ReadFile(mergePath)
	if err != nil {
		t.Fatal(err)
	}
	for _, sub := range []string{`"existing": "keep"`, `"mediaSlot": "bottom"`} {
		if !contains(string(gotMerge), sub) {
			t.Fatalf("merge file %q missing %q", string(gotMerge), sub)
		}
	}

	if code := cmdSaveConfig([]string{`{"files":[{"path":"` + replacePath + `","data":`}); code == 0 {
		t.Fatalf("expected non-zero exit code for invalid JSON")
	}
}

func TestTrackIDAndCleanTitle(t *testing.T) {
	if got := getTrackID("spotify:track:4uLU6hMCjMI75M1A2tKUQC"); got != "4uLU6hMCjMI75M1A2tKUQC" {
		t.Fatalf("getTrackID colon = %q", got)
	}
	if got := getTrackID("https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC?si=123"); got != "4uLU6hMCjMI75M1A2tKUQC" {
		t.Fatalf("getTrackID url = %q", got)
	}
	if got := cleanTitle("Song Name (feat. Artist) [Remastered] - Live"); got != "Song Name" {
		t.Fatalf("cleanTitle = %q", got)
	}
}

func TestCleanMediaMetaBrowserYouTube(t *testing.T) {
	tests := []struct {
		rawArtist string
		rawTitle  string
		wantA     string
		wantT     string
	}{
		{"T-Series", "Arijit Singh - Tum Hi Ho (Full Video) - YouTube", "Arijit Singh", "Tum Hi Ho"},
		{"The Weeknd - Topic", "Blinding Lights (Official Audio) - YouTube Music", "The Weeknd", "Blinding Lights"},
		{"DrakeVEVO", "God's Plan [Official Video] | YouTube", "Drake", "God's Plan"},
		{"", "Coldplay - Viva La Vida (Official Video) - YouTube", "Coldplay", "Viva La Vida"},
		{"Linkin Park", "Numb - Official Music Video", "Linkin Park", "Numb"},
	}
	for _, tc := range tests {
		a, title := cleanMediaMeta(tc.rawArtist, tc.rawTitle)
		if a != tc.wantA || title != tc.wantT {
			t.Fatalf("cleanMediaMeta(%q, %q) = (%q, %q), want (%q, %q)", tc.rawArtist, tc.rawTitle, a, title, tc.wantA, tc.wantT)
		}
	}
}

func contains(s, sub string) bool {
	return len(s) >= len(sub) && (s == sub || len(sub) == 0 || indexStr(s, sub) >= 0)
}

func indexStr(s, sub string) int {
	for i := 0; i <= len(s)-len(sub); i++ {
		if s[i:i+len(sub)] == sub {
			return i
		}
	}
	return -1
}
