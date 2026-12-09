// DewLock: a macOS 26/27-style lock screen for Quickshell on Niri / lniri, matching DewShell's Liquid Glass.
//
//   qs -c DewLock                         lock now (one-shot)
//   DEWLOCK_DAEMON=1 qs -c DewLock        start unlocked for an IPC-triggered lock
//   DEWLOCK_PREVIEW=1 qs -c DewLock       draw it as an overlay window instead of a real lock (for tweaking)
//
// Runs as its own process on purpose: a DewShell crash can never take the lock with it.
// Password check: PAM (/etc/pam.d/login by default, or $DEWLOCK_PAM).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam

ShellRoot {
    // the UI font ("Open Runde") ships with DewLock: registered first, so every Text below can use it
    FontLoader { id: uiFontLoader; source: Qt.resolvedUrl("fonts/OpenRunde-Regular.otf") }
    FontLoader { id: uiBoldFontLoader; source: Qt.resolvedUrl("fonts/OpenRunde-Semibold.otf") }

    // never hot-reload while holding the session lock: a half-edited config must not touch a live lock
    settings.watchFiles: false
    id: root
    readonly property bool preview: Quickshell.env("DEWLOCK_PREVIEW") === "1"
    readonly property bool daemonMode: Quickshell.env("DEWLOCK_DAEMON") === "1"
    // Default launch keeps the original behavior and locks immediately. In daemon mode, wait for IPC.
    property bool lockRequested: !daemonMode
    function requestLock() {
        if (!preview) lockRequested = true;
    }
    IpcHandler {
        target: "lockscreen"
        function state(): string {
            if (lock.wasSecure) return lock.secure ? "busy" : "stopping";
            return root.lockRequested ? "busy" : "ready";
        }
        function lock(): void { root.requestLock(); }
    }

    // the monitor that was focused when the lock started gets the full layout
    property string primary: ""
    Process {
        id: niriPrimaryProc
        command: ["sh", "-c", "niri msg -j focused-output 2>/dev/null | jq -r '.name // empty'"]
        stdout: StdioCollector {
            onStreamFinished: {
                var n = text.trim();
                if (root.primary === "" && n !== "") root.primary = n;
            }
        }
    }
    function pickPrimary() {
        if (primary !== "") return;
        if (!niriPrimaryProc.running) niriPrimaryProc.running = true;
    }
    Component.onCompleted: pickPrimary()
    // Fall back to the first screen if niri msg doesn't reply in time
    Timer {
        interval: 400; running: true
        onTriggered: if (root.primary === "" && Quickshell.screens.length > 0) root.primary = Quickshell.screens[0].name
    }

    QtObject {
        id: lockState
        property var now: new Date()
        property string wallpaper: ""
        property string wallpaperVideo: ""      // animated wallpaper set in DewShell (~/.config/dew/wallpaper-video)
        property string userName: Quickshell.env("USER") || ""
        property string avatar: ""
        property int wifiLevel: -1          // -1 unknown/hidden, 0 off, 1..3 bars
        property bool ethernet: false       // wired connection up
        property string pass: ""
        property bool busy: false
        property int fails: 0
        property string message: ""
        property bool engaged: false
        property bool unlocking: false
        property string mediaSlot: "top"    // "top" (under the clock) | "bottom" (above the password field)
        property bool capsLock: false
        property bool use24h: true          // DewShell → Menu Bar → "24-hour clock"
        // Settings → Lock Screen → Clock (DEWLOCK_CLOCK='{"f":"serif",...}' overrides it, for previews)
        property var clockCfg: { try { return JSON.parse(Quickshell.env("DEWLOCK_CLOCK") || "{}"); } catch (e) { return {}; } }
        property int avatarSize: 70
        property int passwordWidth: 210
        property int passwordRadius: 18
        property bool artBg: true           // blurred album art behind everything while the cover is enlarged (DewShell setting)
        property bool sounds: false         // DewShell's "Play user interface sound effects" (and not in Game Mode)
        function sound(name) {
            if (sounds) Quickshell.execDetached(["pw-play", "--volume=0.7", Quickshell.env("HOME") + "/.local/share/sounds/dew/" + name + ".wav"]);
        }
        // Now Playing presentation: "" (bubble), "art" (cover floats out, tap the cover) or "lyrics" (lyrics button)
        property string npMode: Quickshell.env("DEWLOCK_NP") || (Quickshell.env("DEWLOCK_ART") === "1" ? "art" : "")

        function setMediaSlot(v) {
            if (v === mediaSlot) return;
            mediaSlot = v;
            saveProc.command = ["sh", "-c", "mkdir -p \"$HOME/.config/dewlock\" && printf '{\\n  \"mediaSlot\": \"%s\"\\n}\\n' \"$1\" > \"$HOME/.config/dewlock/settings.json\"", "sh", v];
            saveProc.running = true;
        }
        function checkCaps() { if (!capsProc.running) capsProc.running = true; }

        function poke() {
            engaged = true;
            idleTimer.restart();
        }
        function submit() {
            if (busy || unlocking || pass.length === 0) return;
            busy = true;
            message = "";
            if (!pam.start()) { busy = false; fail("Couldn't start authentication"); }
        }
        function fail(msg) {
            pass = "";
            message = msg;
            fails++;
            msgTimer.restart();
        }
        function unlock() {
            unlocking = true;
            sound("unlock");
            unlockTimer.start();
        }
    }

    Process { id: saveProc }
    // Caps Lock indicator
    Process {
        id: capsProc
        command: ["sh", "-c", "grep -q '^1$' /sys/class/leds/*capslock*/brightness 2>/dev/null && echo true || echo false"]
        stdout: StdioCollector {
            onStreamFinished: lockState.capsLock = text.trim() === "true"
        }
    }
    Timer { interval: 700; repeat: true; running: true; triggeredOnStart: true; onTriggered: lockState.checkCaps() }

    Timer { interval: 1000; running: true; repeat: true; triggeredOnStart: true; onTriggered: lockState.now = new Date() }
    // preview-only test hook: DEWLOCK_TEST_MORPH=1 flips 12/24-hour every 1.5 s so the clock morph can be checked
    Timer { interval: 1500; repeat: true; running: root.preview && Quickshell.env("DEWLOCK_TEST_MORPH") === "1"; onTriggered: lockState.use24h = !lockState.use24h }
    Timer { id: idleTimer; interval: 9000; onTriggered: if (lockState.pass.length === 0 && !lockState.busy) lockState.engaged = false }
    Timer { id: msgTimer; interval: 3500; onTriggered: lockState.message = "" }
    // let the exit animation play, then drop the lock and quit
    Timer {
        id: unlockTimer
        interval: 430
        onTriggered: {
            if (root.preview) Qt.quit();
            else {
                root.lockRequested = false;
                // A WlSessionLock is single-use in practice: retire this process after unlock so
                // the next IPC launch creates a fresh session-lock object.
                quitTimer.start();
            }
        }
    }
    Timer { id: quitTimer; interval: 150; onTriggered: Qt.quit() }

    PamContext {
        id: pam
        configDirectory: "/etc/pam.d"
        config: Quickshell.env("DEWLOCK_PAM") || "login"
        onPamMessage: {
            if (this.responseRequired) this.respond(lockState.pass);
        }
        onCompleted: result => {
            lockState.busy = false;
            if (result === PamResult.Success) lockState.unlock();
            else lockState.fail(result === PamResult.MaxTries ? "Too many attempts, try again shortly" : "Incorrect password");
        }
        onError: err => {
            lockState.busy = false;
            lockState.fail("Authentication error");
        }
    }

    // Resolve wallpaper paths independently of slower network/profile probes so the lock scene can decode them immediately.
    Process {
        running: true
        command: ["sh", "-c",
            "p=\"${DEWLOCK_WALLPAPER:-}\"; "
            + "[ -f \"$p\" ] || p=$(jq -r '.lockWallpaper // empty' \"$HOME/.config/dewbar/settings.json\" 2>/dev/null); "
            + "[ -f \"$p\" ] || p=$(jq -r '.wallpaperPath // empty' \"$HOME/.config/dewbar/settings.json\" 2>/dev/null); "
            + "[ -f \"$p\" ] || p=$(jq -r '.wallpaperPath // empty' \"$HOME/.config/dewdock/settings.json\" 2>/dev/null); "
            + "[ -f \"$p\" ] || p=$(awww query 2>/dev/null | sed -n 's/.*image: //p' | head -n1); "
            + "printf '%s\\n' \"$p\"; "
            + "v=$(cat \"$HOME/.config/dew/wallpaper-video-play\" 2>/dev/null); [ -f \"$v\" ] || v=$(cat \"$HOME/.config/dew/wallpaper-video\" 2>/dev/null); "
            + "[ -f \"$HOME/.config/dew/wallpaper-video\" ] && [ -f \"$v\" ] && printf '%s' \"$v\"; echo"]
        stdout: StdioCollector {
            onStreamFinished: {
                var l = text.split("\n");
                lockState.wallpaper = (l[0] || "").trim();
                lockState.wallpaperVideo = (l[1] || "").trim();
            }
        }
    }

    onLockRequestedChanged: if (lockRequested && !infoLookupProc.running) infoLookupProc.running = true

    // ── one-shot lookups: real name, avatar, wifi, and other settings
    Process {
        id: infoLookupProc
        running: true
        command: ["sh", "-c",
            "n=$(getent passwd \"$USER\" | cut -d: -f5 | cut -d, -f1); printf '%s\\n' \"${n:-$USER}\"; "
            + "for a in \"$HOME/.face\" \"$HOME/.face.icon\" \"/var/lib/AccountsService/icons/$USER\"; do [ -f \"$a\" ] && { printf '%s' \"$a\"; break; }; done; echo; "
            + "if [ \"$(nmcli radio wifi 2>/dev/null)\" = enabled ]; then s=$(nmcli -t -f ACTIVE,SIGNAL dev wifi 2>/dev/null | grep '^yes' | head -n1 | cut -d: -f2); "
            + "[ -n \"$s\" ] && printf '%s' \"$s\" || printf 0; else printf -- -1; fi; echo; "
            + "nmcli -t -f TYPE,STATE dev 2>/dev/null | grep -q '^ethernet:connected$' && echo eth || echo -; "
            + "jq -r '.mediaSlot // \"top\"' \"$HOME/.config/dewlock/settings.json\" 2>/dev/null || echo top; "
            + "[ \"$(jq -r '.uiSounds' \"$HOME/.config/dewbar/settings.json\" 2>/dev/null)\" != false ] && [ ! -f \"${XDG_RUNTIME_DIR:-/tmp}/dew-gaming.state\" ] && echo snd || echo -; "
            + "jq -r '.lockArtBackground' \"$HOME/.config/dewbar/settings.json\" 2>/dev/null || echo true; "
            + "jq -r '.use24h' \"$HOME/.config/dewbar/settings.json\" 2>/dev/null || echo true; "
            + "jq -r '.language // \"auto\"' \"$HOME/.config/dewbar/settings.json\" 2>/dev/null || echo auto; "
            + "jq -c '{f: .lockClockFont, w: .lockClockWeight, m: .lockClockMaterial, d: .lockClockDate, i: .lockClockIntensity, c: .lockClockTint}' \"$HOME/.config/dewbar/settings.json\" 2>/dev/null || echo '{}'; "
            + "jq -c '{a: (.lockAvatarSize // 70), w: (.lockPasswordWidth // 210), r: (.lockPasswordRadius // 18)}' \"$HOME/.config/dewbar/settings.json\" 2>/dev/null || echo '{}'"]
        stdout: StdioCollector {
            onStreamFinished: {
                var l = text.split("\n");
                if ((l[0] || "").trim() !== "") lockState.userName = l[0].trim();
                lockState.avatar = (l[1] || "").trim();
                var s = parseInt((l[2] || "-1").trim());
                lockState.wifiLevel = isNaN(s) || s < 0 ? -1 : (s === 0 ? 0 : (s > 66 ? 3 : (s > 33 ? 2 : 1)));
                lockState.ethernet = (l[3] || "").trim() === "eth";
                lockState.mediaSlot = (l[4] || "top").trim() === "bottom" ? "bottom" : "top";
                lockState.sounds = (l[5] || "").trim() === "snd";
                lockState.artBg = (l[6] || "true").trim() !== "false";
                lockState.use24h = (l[7] || "true").trim() !== "false";
                var lang = (l[8] || "auto").trim();
                Qt.uiLanguage = (lang === "auto" || lang === "null") ? "" : lang;
                if (!Quickshell.env("DEWLOCK_CLOCK")) { try { lockState.clockCfg = JSON.parse((l[9] || "{}").trim() || "{}"); } catch (e) { } }
                var uiRaw = Quickshell.env("DEWLOCK_UI") || (l[10] || "{}");
                try {
                    var ui = JSON.parse(uiRaw.trim() || "{}");
                    if (typeof ui.a === "number" && ui.a >= 40) lockState.avatarSize = Math.round(ui.a);
                    if (typeof ui.w === "number" && ui.w >= 120) lockState.passwordWidth = Math.round(ui.w);
                    if (typeof ui.r === "number" && ui.r >= 0) lockState.passwordRadius = Math.round(ui.r);
                } catch (e) { }
                if (!root.preview) lockState.sound("lock");
            }
        }
    }

    // ═════════════ the real lock ═════════════
    WlSessionLock {
        id: lock
        locked: root.lockRequested && !root.preview
        // If this instance ever stops holding the lock without unlocking itself (another locker took over, the
        // compositor ended it, …), quit: a leftover instance keeps dewlock.sh's one-locker guard and every later
        // lock attempt would silently do nothing.
        property bool wasSecure: false
        onSecureChanged: {
            if (secure) { wasSecure = true; return; }
            if (wasSecure && !root.preview && root.lockRequested) { console.log("[dewlock] lost the session lock: quitting"); quitTimer.start(); }
        }

        WlSessionLockSurface {
            id: surf
            // transparent surface: the lock fades in over the desktop and fades out to it
            color: "transparent"
            LockScreen {
                anchors.fill: parent
                st: lockState
                isPrimary: root.primary === "" || surf.screen === null || surf.screen.name === root.primary
            }
        }
    }

    // ═════════════ preview window ═════════════
    Variants {
        model: root.preview ? Quickshell.screens : []
        PanelWindow {
            id: pw
            required property var modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "dewlock-preview"
            WlrLayershell.keyboardFocus: Quickshell.env("DEWLOCK_PREVIEW_KB") === "1" && modelData.name === root.primary ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            LockScreen {
                anchors.fill: parent
                st: lockState
                isPrimary: root.primary === "" || pw.modelData.name === root.primary
            }
        }
    }
}
