package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
)

type configFileEntry struct {
	Path  string          `json:"path"`
	Data  json.RawMessage `json:"data"`
	Merge bool            `json:"merge"`
}

type configBundle struct {
	Files []configFileEntry `json:"files"`
}

func expandHomePath(p string) string {
	p = strings.TrimSpace(p)
	if p == "~" {
		if h, err := os.UserHomeDir(); err == nil && h != "" {
			return h
		}
	} else if strings.HasPrefix(p, "~/") {
		if h, err := os.UserHomeDir(); err == nil && h != "" {
			return filepath.Join(h, p[2:])
		}
	}
	return p
}

func writeFileAtomic(path string, content []byte) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return fmt.Errorf("mkdir %s: %w", dir, err)
	}
	tmp, err := os.CreateTemp(dir, ".dew-tmp-*")
	if err != nil {
		return fmt.Errorf("create temp in %s: %w", dir, err)
	}
	tmpPath := tmp.Name()
	cleanup := true
	defer func() {
		if cleanup {
			_ = os.Remove(tmpPath)
		}
	}()
	if _, err := tmp.Write(content); err != nil {
		_ = tmp.Close()
		return fmt.Errorf("write temp %s: %w", tmpPath, err)
	}
	if err := tmp.Chmod(0o644); err != nil {
		_ = tmp.Close()
		return fmt.Errorf("chmod temp %s: %w", tmpPath, err)
	}
	if err := tmp.Sync(); err != nil {
		_ = tmp.Close()
		return fmt.Errorf("sync temp %s: %w", tmpPath, err)
	}
	if err := tmp.Close(); err != nil {
		return fmt.Errorf("close temp %s: %w", tmpPath, err)
	}
	if err := os.Rename(tmpPath, path); err != nil {
		return fmt.Errorf("rename %s -> %s: %w", tmpPath, path, err)
	}
	cleanup = false
	return nil
}

func saveConfigBundle(raw []byte) error {
	if len(bytes.TrimSpace(raw)) == 0 {
		return fmt.Errorf("empty config bundle")
	}
	var bundle configBundle
	if err := json.Unmarshal(raw, &bundle); err != nil {
		return fmt.Errorf("invalid config bundle JSON: %w", err)
	}
	if len(bundle.Files) == 0 {
		return fmt.Errorf("config bundle has no files")
	}
	for i, entry := range bundle.Files {
		target := expandHomePath(entry.Path)
		if target == "" {
			return fmt.Errorf("file[%d]: empty path", i)
		}
		if len(bytes.TrimSpace(entry.Data)) == 0 {
			return fmt.Errorf("file[%d] (%s): empty data", i, target)
		}
		var out any
		if entry.Merge {
			patch := map[string]any{}
			if err := json.Unmarshal(entry.Data, &patch); err != nil {
				return fmt.Errorf("file[%d] (%s): merge requires JSON object: %w", i, target, err)
			}
			cur := map[string]any{}
			if existing, err := os.ReadFile(target); err == nil && len(bytes.TrimSpace(existing)) > 0 {
				_ = json.Unmarshal(existing, &cur)
			}
			for k, v := range patch {
				cur[k] = v
			}
			out = cur
		} else {
			if err := json.Unmarshal(entry.Data, &out); err != nil {
				return fmt.Errorf("file[%d] (%s): invalid JSON data: %w", i, target, err)
			}
		}
		formatted, err := json.MarshalIndent(out, "", "  ")
		if err != nil {
			return fmt.Errorf("file[%d] (%s): marshal: %w", i, target, err)
		}
		if err := writeFileAtomic(target, append(formatted, '\n')); err != nil {
			return fmt.Errorf("file[%d] (%s): %w", i, target, err)
		}
	}
	return nil
}

func cmdSaveConfig(args []string) int {
	var raw []byte
	if len(args) > 0 && strings.TrimSpace(args[0]) != "" {
		raw = []byte(args[0])
	} else {
		var err error
		raw, err = io.ReadAll(os.Stdin)
		if err != nil {
			fmt.Fprintf(os.Stderr, "dew save-config: read stdin: %v\n", err)
			return 1
		}
	}
	if err := saveConfigBundle(raw); err != nil {
		fmt.Fprintf(os.Stderr, "dew save-config: %v\n", err)
		return 1
	}
	return 0
}
