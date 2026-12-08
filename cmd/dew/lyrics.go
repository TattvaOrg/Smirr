package main

import (
	"context"
	"encoding/json"
	"fmt"
	"html"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"time"
)

type lyricLine struct {
	T    int    `json:"t"`
	Text string `json:"text"`
}

type lyricsResult struct {
	Plain  string      `json:"plain"`
	Lines  []lyricLine `json:"lines"`
	Source string      `json:"source"`
}

type lrclibEntry struct {
	SyncedLyrics string  `json:"syncedLyrics"`
	PlainLyrics  string  `json:"plainLyrics"`
	Instrumental bool    `json:"instrumental"`
	Duration     float64 `json:"duration"`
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

func lyricsCacheDir(cacheDir string) string {
	if cacheDir != "" {
		return cacheDir
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(envOr("XDG_CACHE_HOME", filepath.Join(home, ".cache")), "dew", "lyrics")
}

func lyricsCacheKey(artist, title string) string {
	key := reNonAlnum.ReplaceAllString(strings.ToLower(artist+"_"+title), "_")
	if len(key) > 48 {
		key = key[:48]
	}
	return key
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

func fetchGeniusLyrics(artist, title, cacheDir string) (lyricsResult, bool) {
	artist, title = cleanMediaMeta(artist, title)
	if artist == "" && title == "" {
		return lyricsResult{}, false
	}
	dir := lyricsCacheDir(cacheDir)
	_ = os.MkdirAll(dir, 0o755)
	cacheFile := filepath.Join(dir, "genius_"+lyricsCacheKey(artist, title)+".json")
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
			if diff <= 5 {
				score += 500.0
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

	dir := lyricsCacheDir("")
	_ = os.MkdirAll(dir, 0o755)
	durTag := ""
	if dur > 0 {
		durTag = fmt.Sprintf("_%d", dur/5)
	}
	cacheFile := filepath.Join(dir, "lrclib_"+lyricsCacheKey(cleanArtist, cleanT)+durTag+".json")
	if data, err := os.ReadFile(cacheFile); err == nil && len(data) > 10 {
		var cached lrclibEntry
		if json.Unmarshal(data, &cached) == nil && (cached.SyncedLyrics != "" || cached.PlainLyrics != "" || cached.Instrumental) {
			fmt.Println(string(data))
			return 0
		}
	}

	hdr := map[string]string{"User-Agent": "dew-widgets (quickshell)"}
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()

	type candidate struct {
		priority int
		entry    lrclibEntry
	}
	ch := make(chan candidate, 3)
	var wg sync.WaitGroup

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
		wg.Add(1)
		go func(u string) {
			defer wg.Done()
			if body, err := httpGetBytesCtx(ctx, u, hdr); err == nil {
				var it lrclibEntry
				if json.Unmarshal(body, &it) == nil && (it.SyncedLyrics != "" || it.PlainLyrics != "" || it.Instrumental) {
					ch <- candidate{priority: 3, entry: it}
				}
			}
		}("https://lrclib.net/api/get?" + q.Encode())
	}

	var queries []struct {
		prio int
		q    string
	}
	if cleanArtist != "" && cleanT != "" {
		queries = append(queries, struct {
			prio int
			q    string
		}{2, cleanArtist + " " + cleanT})
	}
	if cleanT != "" {
		queries = append(queries, struct {
			prio int
			q    string
		}{1, cleanT})
	}
	for _, sq := range queries {
		wg.Add(1)
		go func(prio int, qStr string) {
			defer wg.Done()
			u := "https://lrclib.net/api/search?q=" + url.QueryEscape(qStr)
			if body, err := httpGetBytesCtx(ctx, u, hdr); err == nil {
				var items []lrclibEntry
				if json.Unmarshal(body, &items) == nil && len(items) > 0 {
					if picked := pickLRCLibResult(items, dur); picked != nil {
						ch <- candidate{priority: prio, entry: *picked}
					}
				}
			}
		}(sq.prio, sq.q)
	}

	go func() {
		wg.Wait()
		close(ch)
	}()

	var best *candidate
	for c := range ch {
		if best == nil || (c.entry.SyncedLyrics != "" && best.entry.SyncedLyrics == "") || (c.entry.SyncedLyrics != "" && c.priority > best.priority) || (best.entry.SyncedLyrics == "" && c.priority > best.priority) {
			cc := c
			best = &cc
		}
		if best.entry.SyncedLyrics != "" && best.priority >= 2 {
			cancel()
			break
		}
	}

	if best != nil && (best.entry.SyncedLyrics != "" || best.entry.Instrumental) {
		out, _ := json.Marshal(best.entry)
		_ = os.WriteFile(cacheFile, out, 0o644)
		fmt.Println(string(out))
		return 0
	}
	if res, ok := fetchGeniusLyrics(cleanArtist, cleanT, dir); ok && res.Plain != "" {
		out, _ := json.Marshal(map[string]string{"plainLyrics": res.Plain})
		_ = os.WriteFile(cacheFile, out, 0o644)
		fmt.Println(string(out))
		return 0
	}
	if best != nil && best.entry.PlainLyrics != "" {
		out, _ := json.Marshal(best.entry)
		_ = os.WriteFile(cacheFile, out, 0o644)
		fmt.Println(string(out))
		return 0
	}
	fmt.Println("{}")
	return 0
}

func cmdCoverLookup(artist, title string) int {
	cleanArtist, cleanT := cleanMediaMeta(artist, title)
	if cleanT == "" {
		cleanT = strings.TrimSpace(title)
	}
	if cleanArtist == "" && cleanT == "" {
		return 0
	}
	home, _ := os.UserHomeDir()
	cacheDir := filepath.Join(envOr("XDG_CACHE_HOME", filepath.Join(home, ".cache")), "dew", "covers")
	_ = os.MkdirAll(cacheDir, 0o755)
	key := lyricsCacheKey(cleanArtist, cleanT)
	imgPath := filepath.Join(cacheDir, key+".jpg")
	if fi, err := os.Stat(imgPath); err == nil && fi.Size() > 500 {
		fmt.Println(imgPath)
		return 0
	}

	q := strings.TrimSpace(cleanArtist + " " + cleanT)
	u := "https://itunes.apple.com/search?term=" + url.QueryEscape(q) + "&media=music&limit=1"
	hdr := map[string]string{"User-Agent": browserUA}
	body, err := httpGetBytes(u, hdr, 6*time.Second)
	if err != nil {
		return 0
	}
	var resp struct {
		Results []struct {
			ArtworkURL100 string `json:"artworkUrl100"`
		} `json:"results"`
	}
	if json.Unmarshal(body, &resp) != nil || len(resp.Results) == 0 || resp.Results[0].ArtworkURL100 == "" {
		if cleanT != "" && cleanArtist != "" {
			u2 := "https://itunes.apple.com/search?term=" + url.QueryEscape(cleanT) + "&media=music&limit=1"
			if body2, err2 := httpGetBytes(u2, hdr, 6*time.Second); err2 == nil {
				_ = json.Unmarshal(body2, &resp)
			}
		}
	}
	if len(resp.Results) == 0 || resp.Results[0].ArtworkURL100 == "" {
		return 0
	}
	artURL := strings.Replace(resp.Results[0].ArtworkURL100, "100x100bb", "600x600bb", 1)
	imgBytes, err := httpGetBytes(artURL, hdr, 8*time.Second)
	if err != nil || len(imgBytes) < 500 {
		return 0
	}
	tmp := imgPath + ".tmp"
	if os.WriteFile(tmp, imgBytes, 0o644) == nil && os.Rename(tmp, imgPath) == nil {
		fmt.Println(imgPath)
	}
	return 0
}
