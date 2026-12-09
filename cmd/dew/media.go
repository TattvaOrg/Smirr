package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

const browserUA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36"

func httpGetBytesCtx(ctx context.Context, reqURL string, headers map[string]string) ([]byte, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, reqURL, nil)
	if err != nil {
		return nil, err
	}
	for k, v := range headers {
		req.Header.Set(k, v)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 400 {
		return nil, fmt.Errorf("http %d", resp.StatusCode)
	}
	return io.ReadAll(resp.Body)
}

func httpGetBytes(reqURL string, headers map[string]string, timeout time.Duration) ([]byte, error) {
	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	defer cancel()
	return httpGetBytesCtx(ctx, reqURL, headers)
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
		shCmd := fmt.Sprintf("mkdir -p /var/lib/dew-greeter/sddm && chmod 0777 /var/lib/dew-greeter/sddm && cp -f %q %q && chmod 644 %q", imgPath, sddmDst, sddmDst)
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
