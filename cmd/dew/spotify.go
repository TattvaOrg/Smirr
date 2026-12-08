package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"time"
)

var (
	reTrackColon = regexp.MustCompile(`spotify:track:([a-zA-Z0-9]{22})`)
	reTrackExact = regexp.MustCompile(`^[a-zA-Z0-9]{22}$`)
	reTrackURL   = regexp.MustCompile(`track/([a-zA-Z0-9]{22})`)
	reMP4URL     = regexp.MustCompile(`https?://[a-zA-Z0-9.\-/_]+\.mp4`)
)

func getTrackID(raw string) string {
	raw = strings.TrimSpace(raw)
	if m := reTrackColon.FindStringSubmatch(raw); len(m) > 1 {
		return m[1]
	}
	if reTrackExact.MatchString(raw) {
		return raw
	}
	if m := reTrackURL.FindStringSubmatch(raw); len(m) > 1 {
		return m[1]
	}
	return ""
}

func discoverSpotifyTrackID() string {
	out, err := exec.Command("playerctl", "-l").Output()
	if err != nil {
		return ""
	}
	for _, player := range strings.Split(string(out), "\n") {
		if !strings.Contains(strings.ToLower(player), "spotify") {
			continue
		}
		meta, err := exec.Command("playerctl", "-p", strings.TrimSpace(player), "metadata", "xesam:url").Output()
		if err != nil {
			continue
		}
		if id := getTrackID(string(meta)); id != "" {
			return id
		}
	}
	return ""
}

func pbVarint(n int) []byte {
	var out []byte
	for {
		b := byte(n & 0x7F)
		n >>= 7
		if n != 0 {
			out = append(out, b|0x80)
		} else {
			out = append(out, b)
			return out
		}
	}
}

func pbLD(tag int, payload []byte) []byte {
	var buf bytes.Buffer
	buf.WriteByte(byte((tag << 3) | 2))
	buf.Write(pbVarint(len(payload)))
	buf.Write(payload)
	return buf.Bytes()
}

func readSpDc(p paths) string {
	if v := strings.TrimSpace(os.Getenv("SP_DC")); v != "" {
		return v
	}
	data, err := os.ReadFile(filepath.Join(p.cfgHome, "dewlock", "sp_dc"))
	if err == nil {
		return strings.TrimSpace(string(data))
	}
	return ""
}

func cmdSpotifyCanvas(p paths, raw, cacheDir string) int {
	trackID := getTrackID(raw)
	if trackID == "" {
		trackID = discoverSpotifyTrackID()
	}
	if trackID == "" {
		return 0
	}
	if cacheDir == "" {
		cacheDir = filepath.Join(envOr("XDG_CACHE_HOME", filepath.Join(p.home, ".cache")), "dewlock", "canvas")
	}
	_ = os.MkdirAll(cacheDir, 0o755)
	videoPath := filepath.Join(cacheDir, trackID+".mp4")
	if fi, err := os.Stat(videoPath); err == nil && fi.Size() > 1000 {
		fmt.Println(videoPath)
		return 0
	}
	missPath := filepath.Join(cacheDir, trackID+".none")
	if fi, err := os.Stat(missPath); err == nil && time.Since(fi.ModTime()) < 7*24*time.Hour {
		return 0
	}

	hdr := map[string]string{
		"User-Agent":   browserUA,
		"App-Platform": "WebPlayer",
		"Accept":       "application/json",
	}
	if spdc := readSpDc(p); spdc != "" {
		hdr["Cookie"] = "sp_dc=" + spdc
	}
	tokBody, err := httpGetBytes("https://open.spotify.com/get_access_token?reason=transport&productType=web_player", hdr, 8*time.Second)
	if err != nil {
		return 0
	}
	var tokResp struct {
		AccessToken string `json:"accessToken"`
	}
	if json.Unmarshal(tokBody, &tokResp) != nil || tokResp.AccessToken == "" {
		return 0
	}

	entity := pbLD(1, []byte("spotify:track:"+trackID))
	payload := pbLD(1, entity)
	req, err := http.NewRequest(http.MethodPost, "https://spclient.wg.spotify.com/canvaz-cache/v0/canvases", bytes.NewReader(payload))
	if err != nil {
		return 0
	}
	req.Header.Set("User-Agent", "Spotify/8.9.0 Android/34 (Pixel 8)")
	req.Header.Set("Content-Type", "application/x-protobuf")
	req.Header.Set("Accept", "application/protobuf")
	req.Header.Set("Authorization", "Bearer "+tokResp.AccessToken)
	client := &http.Client{Timeout: 8 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return 0
	}
	body, _ := io.ReadAll(resp.Body)
	resp.Body.Close()

	canvasURL := reMP4URL.FindString(string(body))
	if canvasURL == "" {
		_ = os.WriteFile(missPath, nil, 0o644)
		return 0
	}

	content, err := httpGetBytes(canvasURL, map[string]string{"User-Agent": browserUA}, 15*time.Second)
	if err != nil || len(content) <= 1000 {
		return 0
	}
	tmp := videoPath + ".tmp"
	if os.WriteFile(tmp, content, 0o644) == nil && os.Rename(tmp, videoPath) == nil {
		fmt.Println(videoPath)
	}
	return 0
}
