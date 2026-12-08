package main

import "testing"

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
