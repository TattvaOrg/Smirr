package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"html"
	"io"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"time"
)

const browserUA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36"

type lyricLine struct {
	T    int    `json:"t"`
	Text string `json:"text"`
}

type lyricsResult struct {
	Plain  string      `json:"plain"`
	Lines  []lyricLine `json:"lines"`
	Source string      `json:"source"`
}

var (
	reParens       = regexp.MustCompile(`[\(\[][^\)\]]*[\)\]]`)
	reDashSuffix   = regexp.MustCompile(` - .*$`)
	rePipeSuffix   = regexp.MustCompile(`\s*\|\s*.*$`)
	reBrowserTitle = regexp.MustCompile(`(?i)\s*(?:-|—|–|\|)\s*(?:youtube\s*music|youtube)\s*$`)
	reTopicArtist  = regexp.MustCompile(`(?i)\s*-\s*topic\s*$`)
	reMultiSpace   = regexp.MustCompile(`\s+`)
	reNonAlnum     = regexp.MustCompile(`[^a-zA-Z0-9]`)
	reBr           = regexp.MustCompile(`(?i)<br\s*/?>`)
	reBlockEnd     = regexp.MustCompile(`(?i)</?(p|div)[^>]*>`)
	reTag          = regexp.MustCompile(`<[^>]+>`)
	reContainer    = regexp.MustCompile(`(?is)<div[^>]*(?:data-lyrics-container="true"|class="[^"]*Lyrics__Container[^"]*")[^>]*>(.*?)</div>`)
	reTrackColon   = regexp.MustCompile(`spotify:track:([a-zA-Z0-9]{22})`)
	reTrackExact   = regexp.MustCompile(`^[a-zA-Z0-9]{22}$`)
	reTrackURL     = regexp.MustCompile(`track/([a-zA-Z0-9]{22})`)
	reMP4URL       = regexp.MustCompile(`https?://[a-zA-Z0-9.\-/_]+\.mp4`)
)

func isTitleNoiseSuffix(s string) bool {
	l := strings.ToLower(strings.TrimSpace(s))
	if l == "" {
		return true
	}
	for _, kw := range []string{
		"live", "remaster", "official", "audio", "video", "lyric", "hd", "4k",
		"full", "acoustic", "instrumental", "karaoke", "remix", "cover",
		"sped up", "slowed", "reverb", "version", "edit", "explicit", "clean",
	} {
		if strings.Contains(l, kw) {
			return true
		}
	}
	return false
}

func cleanMediaMeta(rawArtist, rawTitle string) (string, string) {
	artist := strings.TrimSpace(rawArtist)
	artist = reTopicArtist.ReplaceAllString(artist, "")
	artist = strings.TrimSpace(artist)
	if strings.EqualFold(artist, "YouTube") || strings.EqualFold(artist, "YouTube Music") || strings.EqualFold(artist, "Unknown Artist") {
		artist = ""
	}
	if strings.HasSuffix(artist, "VEVO") && len(artist) > 4 {
		artist = strings.TrimSpace(strings.TrimSuffix(artist, "VEVO"))
	}

	title := strings.TrimSpace(rawTitle)
	title = reBrowserTitle.ReplaceAllString(title, "")
	title = reParens.ReplaceAllString(title, "")
	title = rePipeSuffix.ReplaceAllString(title, "")
	title = reMultiSpace.ReplaceAllString(strings.TrimSpace(title), " ")

	for _, sep := range []string{" - ", " – ", " — "} {
		if left, right, ok := strings.Cut(title, sep); ok {
			left = strings.TrimSpace(left)
			right = strings.TrimSpace(right)
			if isTitleNoiseSuffix(right) {
				title = left
			} else if left != "" && right != "" {
				artist = left
				title = right
			}
			break
		}
	}
	return strings.TrimSpace(artist), strings.TrimSpace(title)
}

func cleanTitle(title string) string {
	_, t := cleanMediaMeta("", title)
	if t == "" {
		t = reParens.ReplaceAllString(title, "")
		t = reDashSuffix.ReplaceAllString(t, "")
	}
	return strings.TrimSpace(t)
}

func extractLyricsFromHTML(rawHTML string) string {
	matches := reContainer.FindAllStringSubmatch(rawHTML, -1)
	if len(matches) == 0 {
		return ""
	}
	var parts []string
	for _, m := range matches {
		s := reBr.ReplaceAllString(m[1], "\n")
		s = reBlockEnd.ReplaceAllString(s, "\n")
		s = reTag.ReplaceAllString(s, "")
		s = html.UnescapeString(s)
		parts = append(parts, s)
	}
	raw := strings.Join(parts, "\n")
	var cleaned []string
	for _, line := range strings.Split(raw, "\n") {
		line = strings.TrimSpace(line)
		if line != "" {
			cleaned = append(cleaned, line)
		} else if len(cleaned) > 0 && cleaned[len(cleaned)-1] != "" {
			cleaned = append(cleaned, "")
		}
	}
	return strings.TrimSpace(strings.Join(cleaned, "\n"))
}

func httpGetBytes(reqURL string, headers map[string]string, timeout time.Duration) ([]byte, error) {
	req, err := http.NewRequest(http.MethodGet, reqURL, nil)
	if err != nil {
		return nil, err
	}
	for k, v := range headers {
		req.Header.Set(k, v)
	}
	client := &http.Client{Timeout: timeout}
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 400 {
		return nil, fmt.Errorf("http %d", resp.StatusCode)
	}
	return io.ReadAll(resp.Body)
}

func fetchGeniusLyrics(artist, title, cacheDir string) (lyricsResult, bool) {
	artist, title = cleanMediaMeta(artist, title)
	if artist == "" && title == "" {
		return lyricsResult{}, false
	}
	if cacheDir == "" {
		home, _ := os.UserHomeDir()
		cacheDir = filepath.Join(envOr("XDG_CACHE_HOME", filepath.Join(home, ".cache")), "dew", "lyrics")
	}
	_ = os.MkdirAll(cacheDir, 0o755)
	key := reNonAlnum.ReplaceAllString(strings.ToLower(artist+"_"+title), "_")
	if len(key) > 32 {
		key = key[:32]
	}
	cacheFile := filepath.Join(cacheDir, "genius_"+key+".json")
	if data, err := os.ReadFile(cacheFile); err == nil && len(data) > 10 {
		var cached lyricsResult
		if json.Unmarshal(data, &cached) == nil && cached.Plain != "" {
			return cached, true
		}
	}

	query := strings.TrimSpace(artist + " " + title)
	searchURL := "https://genius.com/api/search/multi?q=" + url.QueryEscape(query)
	hdr := map[string]string{"User-Agent": browserUA}

	body, err := httpGetBytes(searchURL, hdr, 7*time.Second)
	if err != nil {
		return lyricsResult{}, false
	}
	var searchResp struct {
		Response struct {
			Sections []struct {
				Type string `json:"type"`
				Hits []struct {
					Result struct {
						Path string `json:"path"`
					} `json:"result"`
				} `json:"hits"`
			} `json:"sections"`
		} `json:"response"`
	}
	if json.Unmarshal(body, &searchResp) != nil {
		return lyricsResult{}, false
	}
	songPath := ""
	for _, sec := range searchResp.Response.Sections {
		if sec.Type == "song" && len(sec.Hits) > 0 {
			songPath = sec.Hits[0].Result.Path
			break
		}
	}
	if songPath == "" {
		return lyricsResult{}, false
	}
	pageHTML, err := httpGetBytes("https://genius.com"+songPath, hdr, 8*time.Second)
	if err != nil {
		return lyricsResult{}, false
	}
	lyricsText := extractLyricsFromHTML(string(pageHTML))
	if len(lyricsText) < 20 {
		return lyricsResult{}, false
	}
	var lines []lyricLine
	for _, l := range strings.Split(lyricsText, "\n") {
		if s := strings.TrimSpace(l); s != "" {
			lines = append(lines, lyricLine{T: -1, Text: s})
		}
	}
	res := lyricsResult{Plain: lyricsText, Lines: lines, Source: "genius"}
	if out, err := json.Marshal(res); err == nil {
		_ = os.WriteFile(cacheFile, out, 0o644)
	}
	return res, true
}

func cmdLyrics(artist, title, cacheDir string) int {
	res, ok := fetchGeniusLyrics(artist, title, cacheDir)
	if !ok {
		fmt.Println("{}")
		return 0
	}
	out, err := json.Marshal(res)
	if err != nil {
		fmt.Println("{}")
		return 0
	}
	fmt.Println(string(out))
	return 0
}

type lrclibEntry struct {
	SyncedLyrics string  `json:"syncedLyrics"`
	PlainLyrics  string  `json:"plainLyrics"`
	Instrumental bool    `json:"instrumental"`
	Duration     float64 `json:"duration"`
}

func pickLRCLibResult(items []lrclibEntry, targetDur int) *lrclibEntry {
	var best *lrclibEntry
	bestScore := -1e9
	for i := range items {
		it := &items[i]
		if it.Instrumental || (it.SyncedLyrics == "" && it.PlainLyrics == "") {
			continue
		}
		score := 0.0
		if it.SyncedLyrics != "" {
			score += 1000.0
		}
		if targetDur > 0 && it.Duration > 0 {
			diff := it.Duration - float64(targetDur)
			if diff < 0 {
				diff = -diff
			}
			score -= diff
		}
		if best == nil || score > bestScore {
			best = it
			bestScore = score
		}
	}
	return best
}

func cmdLyricsLookup(artist, title, album, durStr string) int {
	cleanArtist, cleanT := cleanMediaMeta(artist, title)
	if cleanT == "" {
		cleanT = strings.TrimSpace(title)
	}
	if cleanArtist == "" && cleanT == "" {
		fmt.Println("{}")
		return 0
	}
	dur := 0
	if n, err := fmt.Sscanf(strings.TrimSpace(durStr), "%d", &dur); n != 1 || err != nil || dur < 0 {
		dur = 0
	}
	hdr := map[string]string{"User-Agent": "dew-widgets (quickshell)"}

	if cleanArtist != "" && cleanT != "" {
		q := url.Values{}
		q.Set("track_name", cleanT)
		q.Set("artist_name", cleanArtist)
		if strings.TrimSpace(album) != "" {
			q.Set("album_name", strings.TrimSpace(album))
		}
		if dur > 0 {
			q.Set("duration", fmt.Sprintf("%d", dur))
		}
		if body, err := httpGetBytes("https://lrclib.net/api/get?"+q.Encode(), hdr, 8*time.Second); err == nil {
			var it lrclibEntry
			if json.Unmarshal(body, &it) == nil && (it.SyncedLyrics != "" || it.PlainLyrics != "" || it.Instrumental) {
				fmt.Println(string(body))
				return 0
			}
		}
	}

	queries := []string{}
	if cleanArtist != "" && cleanT != "" {
		queries = append(queries, cleanArtist+" "+cleanT)
	}
	if cleanT != "" {
		queries = append(queries, cleanT)
	}
	var plainFallback *lrclibEntry
	for _, qStr := range queries {
		u := "https://lrclib.net/api/search?q=" + url.QueryEscape(qStr)
		body, err := httpGetBytes(u, hdr, 8*time.Second)
		if err != nil {
			continue
		}
		var items []lrclibEntry
		if json.Unmarshal(body, &items) != nil || len(items) == 0 {
			continue
		}
		if picked := pickLRCLibResult(items, dur); picked != nil {
			if picked.SyncedLyrics != "" {
				out, _ := json.Marshal(picked)
				fmt.Println(string(out))
				return 0
			}
			if plainFallback == nil {
				plainFallback = picked
			}
		}
	}

	if res, ok := fetchGeniusLyrics(cleanArtist, cleanT, ""); ok && res.Plain != "" {
		out, _ := json.Marshal(map[string]string{"plainLyrics": res.Plain})
		fmt.Println(string(out))
		return 0
	}
	if plainFallback != nil {
		out, _ := json.Marshal(plainFallback)
		fmt.Println(string(out))
		return 0
	}
	fmt.Println("{}")
	return 0
}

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

func cmdJSONMerge(filePath, patchJSON string) int {
	if filePath == "" || patchJSON == "" {
		return 1
	}
	cur := map[string]any{}
	if data, err := os.ReadFile(filePath); err == nil && len(bytes.TrimSpace(data)) > 0 {
		_ = json.Unmarshal(data, &cur)
	}
	patch := map[string]any{}
	if err := json.Unmarshal([]byte(patchJSON), &patch); err != nil {
		fmt.Fprintf(os.Stderr, "dew json-merge: invalid JSON patch: %v\n", err)
		return 1
	}
	for k, v := range patch {
		cur[k] = v
	}
	out, err := json.MarshalIndent(cur, "", "  ")
	if err != nil {
		return 1
	}
	_ = os.MkdirAll(filepath.Dir(filePath), 0o755)
	if err := os.WriteFile(filePath, append(out, '\n'), 0o644); err != nil {
		fmt.Fprintf(os.Stderr, "dew json-merge: write failed: %v\n", err)
		return 1
	}
	return 0
}

func copyFileReadable(src, dst string) error {
	data, err := os.ReadFile(src)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(dst), 0o755); err != nil {
		return err
	}
	tmp := dst + ".tmp"
	if err := os.WriteFile(tmp, data, 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, dst)
}

func cmdSetLoginWallpaper(p paths, imgPath string) int {
	imgPath = strings.TrimSpace(imgPath)
	if imgPath == "" {
		fmt.Fprintln(os.Stderr, "dew set-login-wallpaper: missing image path")
		return 1
	}
	if _, err := os.Stat(imgPath); err != nil {
		fmt.Fprintf(os.Stderr, "dew set-login-wallpaper: %v\n", err)
		return 1
	}
	// Remember user selection for Settings preview
	cfgFile := filepath.Join(p.cfgHome, "dew", "login-wallpaper")
	_ = os.MkdirAll(filepath.Dir(cfgFile), 0o755)
	_ = os.WriteFile(cfgFile, []byte(imgPath+"\n"), 0o644)

	// Write world-readable wallpaper directly for SDDM (fast boot load, no user-home traversal)
	sddmDst := "/var/lib/dew-greeter/sddm/wallpaper"
	if err := copyFileReadable(imgPath, sddmDst); err != nil {
		// Fallback via pkexec if /var/lib/dew-greeter/sddm isn't user-writable yet
		shCmd := fmt.Sprintf("mkdir -p /var/lib/dew-greeter/sddm && chmod 1777 /var/lib/dew-greeter/sddm && cp -f %q %q && chmod 644 %q", imgPath, sddmDst, sddmDst)
		if err2 := exec.Command("pkexec", "sh", "-c", shCmd).Run(); err2 != nil {
			fmt.Fprintf(os.Stderr, "dew set-login-wallpaper: %v\n", err)
			return 1
		}
	}
	userDst := filepath.Join("/var/lib/dew-greeter/users", envOr("USER", "user"), "wallpaper")
	_ = copyFileReadable(imgPath, userDst)

	fmt.Println(imgPath)
	return 0
}

func cmdGetLoginWallpaper(p paths) int {
	cfgFile := filepath.Join(p.cfgHome, "dew", "login-wallpaper")
	if data, err := os.ReadFile(cfgFile); err == nil {
		if s := strings.TrimSpace(string(data)); s != "" {
			if _, err := os.Stat(s); err == nil {
				fmt.Println(s)
				return 0
			}
		}
	}
	if _, err := os.Stat("/var/lib/dew-greeter/sddm/wallpaper"); err == nil {
		fmt.Println("/var/lib/dew-greeter/sddm/wallpaper")
	}
	return 0
}
