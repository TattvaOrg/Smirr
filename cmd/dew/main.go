// Command dew is the CLI and session supervisor for DewShell on Niri / lniri.
package main

import (
	"bufio"
	"fmt"
	"io"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"
)

const serviceName = "dewshell.service"

type paths struct {
	home      string
	cfgHome   string
	dataHome  string
	stateHome string
	stateFile string
	logDir    string
	autoEnv   string
	userEnv   string
	linkDir   string
}

func resolvePaths() paths {
	home, _ := os.UserHomeDir()
	cfg := envOr("XDG_CONFIG_HOME", filepath.Join(home, ".config"))
	data := envOr("XDG_DATA_HOME", filepath.Join(home, ".local", "share"))
	state := envOr("XDG_STATE_HOME", filepath.Join(home, ".local", "state"))
	dewState := filepath.Join(state, "dew")
	return paths{
		home:      home,
		cfgHome:   cfg,
		dataHome:  data,
		stateHome: state,
		stateFile: filepath.Join(data, "dew", "state.env"),
		logDir:    dewState,
		autoEnv:   filepath.Join(dewState, "auto-env"),
		userEnv:   filepath.Join(cfg, "dew", "env"),
		linkDir:   filepath.Join(home, ".local", "bin"),
	}
}

func envOr(key, fallback string) string {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		return v
	}
	return fallback
}

func readEnvFile(path string) map[string]string {
	out := map[string]string{}
	f, err := os.Open(path)
	if err != nil {
		return out
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		line = strings.TrimPrefix(line, "export ")
		idx := strings.IndexByte(line, '=')
		if idx <= 0 {
			continue
		}
		k := strings.TrimSpace(line[:idx])
		v := strings.TrimSpace(line[idx+1:])
		v = strings.Trim(v, `"'`)
		out[k] = v
	}
	return out
}

func formatVersion(st map[string]string) string {
	if len(st) == 0 {
		return ""
	}
	ch := st["channel"]
	pref := st["channel_pref"]
	inst := st["installed"]
	ver := st["installed_version"]
	short := inst
	if len(short) > 7 {
		short = short[:7]
	}
	mode := pref
	if mode == "" {
		mode = ch
	}
	switch mode {
	case "main", "rolling":
		if short != "" {
			return fmt.Sprintf("DewShell rolling main (%s)", short)
		}
		return "DewShell rolling main"
	case "release":
		r := strings.TrimPrefix(inst, "v")
		if r == "" {
			r = ver
		}
		if r == "" {
			r = "unknown"
		}
		return fmt.Sprintf("DewShell %s (release)", r)
	default:
		v := ver
		if v == "" {
			v = short
		}
		if v == "" {
			v = "unknown"
		}
		if mode == "" {
			mode = "local"
		}
		return fmt.Sprintf("DewShell %s (%s)", v, mode)
	}
}

func cmdVersion(p paths) int {
	st := readEnvFile(p.stateFile)
	if len(st) == 0 {
		fmt.Fprintf(os.Stderr, "DewShell: not installed (missing %s)\n", p.stateFile)
		return 1
	}
	fmt.Println(formatVersion(st))
	return 0
}

func systemdAvailable() bool {
	if _, err := exec.LookPath("systemctl"); err != nil {
		return false
	}
	return exec.Command("systemctl", "--user", "show-environment").Run() == nil
}

func serviceExists(p paths) bool {
	unit := filepath.Join(p.cfgHome, "systemd", "user", serviceName)
	_, err := os.Stat(unit)
	return err == nil
}

func isRunning(cfgName string) bool {
	pattern := fmt.Sprintf(`(^|/)(qs|quickshell)( .*)? (-c|--config) %s( |$)`, cfgName)
	return exec.Command("pgrep", "-u", strconv.Itoa(os.Getuid()), "-f", pattern).Run() == nil
}

func runtimeDir() string {
	return envOr("XDG_RUNTIME_DIR", fmt.Sprintf("/run/user/%d", os.Getuid()))
}

func discoverSockets() (wayland, niri string) {
	rt := runtimeDir()
	wayland = os.Getenv("WAYLAND_DISPLAY")
	niri = os.Getenv("NIRI_SOCKET")
	if wayland == "" {
		if matches, _ := filepath.Glob(filepath.Join(rt, "wayland-*")); len(matches) > 0 {
			sort.Strings(matches)
			for _, m := range matches {
				if !strings.HasSuffix(m, ".lock") {
					wayland = filepath.Base(m)
					break
				}
			}
		}
	}
	if niri == "" {
		if matches, _ := filepath.Glob(filepath.Join(rt, "niri.*.sock")); len(matches) > 0 {
			sort.Strings(matches)
			niri = matches[0]
		}
	}
	return wayland, niri
}

func waitForWayland(timeout time.Duration) (string, string) {
	rt := runtimeDir()
	deadline := time.Now().Add(timeout)
	for {
		wd, ns := discoverSockets()
		if wd != "" {
			if fi, err := os.Stat(filepath.Join(rt, wd)); err == nil && fi.Mode()&os.ModeSocket != 0 {
				return wd, ns
			}
		}
		if time.Now().After(deadline) {
			return wd, ns
		}
		time.Sleep(200 * time.Millisecond)
	}
}

func detectIconTheme(p paths) string {
	for _, f := range []string{
		filepath.Join(p.cfgHome, "gtk-3.0", "settings.ini"),
		filepath.Join(p.cfgHome, "gtk-4.0", "settings.ini"),
	} {
		data, err := os.ReadFile(f)
		if err != nil {
			continue
		}
		for _, line := range strings.Split(string(data), "\n") {
			line = strings.TrimSpace(line)
			if strings.HasPrefix(line, "gtk-icon-theme-name") {
				if idx := strings.IndexByte(line, '='); idx > 0 {
					theme := strings.TrimSpace(line[idx+1:])
					if hasIconTheme(p, theme) {
						return theme
					}
				}
			}
		}
	}
	for _, c := range []string{"Papirus-Dark", "Papirus", "WhiteSur-dark", "WhiteSur", "Tela", "Adwaita", "breeze", "Numix"} {
		if hasIconTheme(p, c) {
			return c
		}
	}
	return ""
}

func hasIconTheme(p paths, name string) bool {
	if name == "" {
		return false
	}
	for _, base := range []string{
		"/usr/share/icons",
		filepath.Join(p.dataHome, "icons"),
		filepath.Join(p.home, ".icons"),
	} {
		if _, err := os.Stat(filepath.Join(base, name, "index.theme")); err == nil {
			return true
		}
	}
	return false
}

func rotateLog(logPath string) {
	fi, err := os.Stat(logPath)
	if err == nil && fi.Size() > 1048576 {
		_ = os.Rename(logPath, logPath+".old")
	}
}

func appendLog(logPath, msg string) {
	f, err := os.OpenFile(logPath, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
	if err != nil {
		return
	}
	defer f.Close()
	_, _ = fmt.Fprintf(f, "%s dew: %s\n", time.Now().Format("2006-01-02 15:04:05"), msg)
}

func buildShellEnv(p paths, wd, ns string, extra map[string]string) []string {
	envMap := map[string]string{}
	for _, e := range os.Environ() {
		if idx := strings.IndexByte(e, '='); idx > 0 {
			envMap[e[:idx]] = e[idx+1:]
		}
	}
	envMap["PATH"] = p.linkDir + ":/usr/local/bin:/usr/bin:/bin:" + envMap["PATH"]
	if wd != "" {
		envMap["WAYLAND_DISPLAY"] = wd
	}
	if ns != "" {
		envMap["NIRI_SOCKET"] = ns
	}
	if envMap["XDG_SESSION_TYPE"] == "" {
		envMap["XDG_SESSION_TYPE"] = "wayland"
	}
	if envMap["XDG_CURRENT_DESKTOP"] == "" {
		envMap["XDG_CURRENT_DESKTOP"] = "niri"
	}
	if envMap["XDG_SESSION_DESKTOP"] == "" {
		envMap["XDG_SESSION_DESKTOP"] = "niri"
	}
	if envMap["QT_QPA_PLATFORM"] == "" {
		envMap["QT_QPA_PLATFORM"] = "wayland"
	}
	for k, v := range readEnvFile(p.autoEnv) {
		envMap[k] = v
	}
	for k, v := range readEnvFile(p.userEnv) {
		envMap[k] = v
	}
	if envMap["QS_ICON_THEME"] == "" && envMap["QT_QPA_PLATFORMTHEME"] == "" {
		if t := detectIconTheme(p); t != "" {
			envMap["QS_ICON_THEME"] = t
		}
	}
	for k, v := range extra {
		envMap[k] = v
	}
	out := make([]string, 0, len(envMap))
	for k, v := range envMap {
		out = append(out, k+"="+v)
	}
	sort.Strings(out)
	return out
}

func cmdRun(p paths, cfgName string) int {
	if _, err := exec.LookPath("qs"); err != nil {
		fmt.Fprintln(os.Stderr, "dew: qs (quickshell) not found in PATH")
		return 1
	}
	_ = os.MkdirAll(p.logDir, 0o755)
	logPath := filepath.Join(p.logDir, cfgName+".log")
	rotateLog(logPath)

	wd, ns := waitForWayland(20 * time.Second)
	if wd == "" {
		appendLog(logPath, "WAYLAND_DISPLAY not found after 20s; attempting start anyway")
	}
	if isRunning(cfgName) {
		return 0
	}

	sigCh := make(chan os.Signal, 2)
	signal.Notify(sigCh, syscall.SIGTERM, syscall.SIGINT)
	defer signal.Stop(sigCh)

	fallbacks := []map[string]string{
		nil,
		{"QSG_RHI_BACKEND": "opengl"},
		{"QSG_RHI_BACKEND": "opengl", "QSG_RENDER_LOOP": "basic"},
		{"QSG_RHI_BACKEND": "opengl", "QSG_RENDER_LOOP": "basic", "QT_QUICK_BACKEND": "software"},
	}

	for attempt, fb := range fallbacks {
		if attempt > 0 {
			appendLog(logPath, fmt.Sprintf("retrying %s with fallback graphics settings (attempt %d)", cfgName, attempt+1))
		} else {
			appendLog(logPath, fmt.Sprintf("starting qs -c %s", cfgName))
		}

		logFile, err := os.OpenFile(logPath, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
		if err != nil {
			fmt.Fprintf(os.Stderr, "dew: cannot open log %s: %v\n", logPath, err)
			return 1
		}

		cmd := exec.Command("qs", "-c", cfgName)
		cmd.Env = buildShellEnv(p, wd, ns, fb)
		cmd.Stdout = io.MultiWriter(os.Stdout, logFile)
		cmd.Stderr = io.MultiWriter(os.Stderr, logFile)

		start := time.Now()
		if err := cmd.Start(); err != nil {
			_ = logFile.Close()
			appendLog(logPath, fmt.Sprintf("failed to launch qs: %v", err))
			return 1
		}

		doneCh := make(chan error, 1)
		go func() { doneCh <- cmd.Wait() }()

		select {
		case sig := <-sigCh:
			_ = cmd.Process.Signal(sig)
			<-doneCh
			_ = logFile.Close()
			return 0
		case waitErr := <-doneCh:
			_ = logFile.Close()
			if waitErr == nil {
				return 0
			}
			elapsed := time.Since(start)
			appendLog(logPath, fmt.Sprintf("qs exited after %s: %v", elapsed.Round(time.Second), waitErr))
			// Only try graphics fallbacks if qs died quickly and user didn't force custom env.
			if elapsed > 10*time.Second {
				return 1
			}
			time.Sleep(800 * time.Millisecond)
		}
	}
	appendLog(logPath, fmt.Sprintf("giving up: %s kept crashing on startup (see %s)", cfgName, logPath))
	return 1
}

func syncSystemdEnv() {
	if !systemdAvailable() {
		return
	}
	vars := []string{"WAYLAND_DISPLAY", "NIRI_SOCKET", "XDG_CURRENT_DESKTOP", "XDG_SESSION_DESKTOP", "XDG_SESSION_TYPE", "DISPLAY"}
	args := []string{"--user", "import-environment"}
	hasAny := false
	for _, v := range vars {
		if os.Getenv(v) != "" {
			args = append(args, v)
			hasAny = true
		}
	}
	if hasAny {
		_ = exec.Command("systemctl", args...).Run()
	}
}

func cmdStart(p paths, cfgName string) int {
	if isRunning(cfgName) {
		fmt.Printf("%s is already running\n", cfgName)
		return 0
	}
	if systemdAvailable() && serviceExists(p) && cfgName == "DewShell" {
		syncSystemdEnv()
		if err := exec.Command("systemctl", "--user", "start", serviceName).Run(); err == nil {
			for i := 0; i < 20; i++ {
				if isRunning(cfgName) {
					fmt.Println("DewShell started (dewshell.service)")
					return 0
				}
				time.Sleep(250 * time.Millisecond)
			}
		}
	}
	self, err := os.Executable()
	if err != nil {
		self = filepath.Join(p.linkDir, "dew")
	}
	cmd := exec.Command(self, "run", cfgName)
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := cmd.Start(); err != nil {
		fmt.Fprintf(os.Stderr, "dew: failed to start %s: %v\n", cfgName, err)
		return 1
	}
	for i := 0; i < 24; i++ {
		if isRunning(cfgName) {
			fmt.Printf("%s is running\n", cfgName)
			return 0
		}
		time.Sleep(250 * time.Millisecond)
	}
	fmt.Fprintf(os.Stderr, "dew: %s did not stay up (check %s/%s.log)\n", cfgName, p.logDir, cfgName)
	return 1
}

func cmdStop(p paths, cfgName string) int {
	if systemdAvailable() && serviceExists(p) && cfgName == "DewShell" {
		_ = exec.Command("systemctl", "--user", "stop", serviceName).Run()
	}
	pattern := fmt.Sprintf(`(^|/)(qs|quickshell)( .*)? (-c|--config) %s( |$)`, cfgName)
	_ = exec.Command("pkill", "-u", strconv.Itoa(os.Getuid()), "-f", pattern).Run()
	fmt.Printf("%s stopped\n", cfgName)
	return 0
}

func cmdStatus(p paths, cfgName string) int {
	running := isRunning(cfgName)
	svcState := "not installed"
	if systemdAvailable() && serviceExists(p) {
		out, err := exec.Command("systemctl", "--user", "is-active", serviceName).Output()
		if err == nil {
			svcState = strings.TrimSpace(string(out))
		} else if len(out) > 0 {
			svcState = strings.TrimSpace(string(out))
		} else {
			svcState = "inactive"
		}
	}
	ver := formatVersion(readEnvFile(p.stateFile))
	if ver == "" {
		ver = "not installed"
	}
	fmt.Printf("Version:  %s\n", ver)
	fmt.Printf("Service:  %s (%s)\n", serviceName, svcState)
	if running {
		fmt.Printf("Process:  running (%s)\n", cfgName)
		return 0
	}
	fmt.Printf("Process:  not running (%s)\n", cfgName)
	return 1
}

func cmdLogs(p paths, cfgName string) int {
	logPath := filepath.Join(p.logDir, cfgName+".log")
	data, err := os.ReadFile(logPath)
	if err != nil {
		fmt.Fprintf(os.Stderr, "dew: no log file at %s\n", logPath)
		return 1
	}
	lines := strings.Split(strings.TrimRight(string(data), "\n"), "\n")
	if len(lines) > 60 {
		lines = lines[len(lines)-60:]
	}
	fmt.Println(strings.Join(lines, "\n"))
	return 0
}

func runInstaller(p paths, args ...string) int {
	inst := filepath.Join(p.linkDir, "dew-install")
	cmd := exec.Command(inst, args...)
	cmd.Stdin = os.Stdin
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if err := cmd.Run(); err != nil {
		if ee, ok := err.(*exec.ExitError); ok {
			return ee.ExitCode()
		}
		fmt.Fprintf(os.Stderr, "dew: failed to run %s: %v\n", inst, err)
		return 1
	}
	return 0
}

func printHelp() {
	fmt.Print(`Usage: dew <command>

Commands:
  -v, --version    Show installed DewShell version and channel (release or rolling main)
  start            Start DewShell (via dewshell.service when systemd is active)
  stop             Stop DewShell
  restart          Restart DewShell
  status           Show version, systemd service state, and process state
  logs             Show recent DewShell logs
  doctor           Run full setup diagnostics
  settings         Open Dew Settings window
  update                Update DewShell
  uninstall             Uninstall DewShell
  login-window          Switch display manager to SDDM & apply Dew theme
  remove-login-window   Remove Dew SDDM theme & restore previous DM
  run              Run DewShell in foreground (used by dewshell.service)
`)
}

func main() {
	p := resolvePaths()
	arg := ""
	if len(os.Args) > 1 {
		arg = os.Args[1]
	}
	cfgName := "DewShell"
	if len(os.Args) > 2 && os.Args[2] != "" && !strings.HasPrefix(os.Args[2], "-") {
		cfgName = os.Args[2]
	}

	switch arg {
	case "-v", "--version", "version":
		os.Exit(cmdVersion(p))
	case "run":
		os.Exit(cmdRun(p, cfgName))
	case "start":
		os.Exit(cmdStart(p, cfgName))
	case "stop":
		os.Exit(cmdStop(p, cfgName))
	case "restart":
		_ = cmdStop(p, cfgName)
		time.Sleep(300 * time.Millisecond)
		os.Exit(cmdStart(p, cfgName))
	case "status":
		os.Exit(cmdStatus(p, cfgName))
	case "logs":
		os.Exit(cmdLogs(p, cfgName))
	case "doctor":
		os.Exit(runInstaller(p, "--doctor"))
	case "settings":
		if !isRunning("DewShell") {
			if code := cmdStart(p, "DewShell"); code != 0 {
				os.Exit(code)
			}
			time.Sleep(400 * time.Millisecond)
		}
		if err := exec.Command("qs", "-c", "DewShell", "ipc", "call", "settings", "open").Run(); err != nil {
			if err2 := exec.Command("qs", "-c", "DewShell", "ipc", "call", "settings", "toggle").Run(); err2 != nil {
				os.Exit(1)
			}
		}
		os.Exit(0)
	case "update":
		os.Exit(runInstaller(p, os.Args[2:]...))
	case "uninstall":
		os.Exit(runInstaller(p, "--uninstall"))
	case "login-screen", "login-window":
		os.Exit(runInstaller(p, "--login-window"))
	case "remove-login-screen", "remove-login-window":
		os.Exit(runInstaller(p, "--remove-login-window"))
	case "make-sounds":
		outDir := ""
		if len(os.Args) > 2 {
			outDir = os.Args[2]
		}
		os.Exit(cmdMakeSounds(outDir))
	case "lyrics":
		artist, title, cacheDir := "", "", ""
		if len(os.Args) > 2 {
			artist = os.Args[2]
		}
		if len(os.Args) > 3 {
			title = os.Args[3]
		}
		if len(os.Args) > 4 {
			cacheDir = os.Args[4]
		}
		os.Exit(cmdLyrics(artist, title, cacheDir))
	case "spotify-canvas":
		raw, cacheDir := "", ""
		if len(os.Args) > 2 {
			raw = os.Args[2]
		}
		if len(os.Args) > 3 {
			cacheDir = os.Args[3]
		}
		os.Exit(cmdSpotifyCanvas(p, raw, cacheDir))
	case "json-merge":
		fp, pj := "", ""
		if len(os.Args) > 2 {
			fp = os.Args[2]
		}
		if len(os.Args) > 3 {
			pj = os.Args[3]
		}
		os.Exit(cmdJSONMerge(fp, pj))
	case "save-config":
		os.Exit(cmdSaveConfig(os.Args[2:]))
	case "set-login-wallpaper":
		wp := ""
		if len(os.Args) > 2 {
			wp = os.Args[2]
		}
		os.Exit(cmdSetLoginWallpaper(p, wp))
	case "get-login-wallpaper":
		os.Exit(cmdGetLoginWallpaper(p))
	case "settings":
		os.Exit(cmdSettings(os.Args[2:]))
	case "-h", "--help", "help", "":
		printHelp()
	default:
		fmt.Fprintf(os.Stderr, "Unknown command: %s (try: dew --help)\n", arg)
		os.Exit(1)
	}
}

func cmdSettings(args []string) int {
	if _, err := exec.LookPath("qs"); err != nil {
		fmt.Fprintln(os.Stderr, "dew: qs (quickshell) not found in PATH")
		return 1
	}
	ipcArgs := []string{"-c", "DewShell", "ipc", "call", "settings", "open"}
	if len(args) > 0 && strings.TrimSpace(args[0]) != "" {
		ipcArgs = []string{"-c", "DewShell", "ipc", "call", "settings", "pane", strings.TrimSpace(args[0])}
	}
	cmd := exec.Command("qs", ipcArgs...)
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if err := cmd.Run(); err != nil {
		return 1
	}
	return 0
}
