// dewbar + dewdock in ONE Quickshell process.
//
// Install (everything together in one config):
//   ~/.config/quickshell/dewbar/shell.qml       (this file)
//   ~/.config/quickshell/dewbar/DewBar.qml      (the menu bar)
//   ~/.config/quickshell/dewbar/DewDock.qml     (the Dock)
//   ~/.config/quickshell/dewbar/liquidglass.frag
// Run:  qs -c dewbar        (remove your separate `qs -c dewdock` autostart)
//
// Settings stay where they were: ~/.config/dewbar/settings.json and ~/.config/dewdock/settings.json (+ pinned.json).
// Layer namespaces are unchanged ("dewbar" / "dewdock"), so your existing layerrule / windowrule lines keep working.
// The Spotlight IPC bind is unchanged:  qs -c DewShell ipc call spotlight toggle
//
// What is shared now (this is where the memory saving comes from):
//   * one Quickshell / Qt process instead of two,
//   * one Niri / lniri compositor-state tracker for both Liquid Glass backdrops,
//   * one wallpaper lookup, and the wallpaper image is decoded once (Qt shares identical images inside a process).

import QtQuick
import Quickshell
import Quickshell.Io
import "CaptureGate.js" as CaptureGate

ShellRoot {
    // The UI font ("Open Runde") ships with DewShell: registered here, first, so every Text below can use it
    // without installing anything. (The installer also copies it to ~/.local/share/fonts.)
    FontLoader { id: uiFontLoader; source: Qt.resolvedUrl("assets/fonts/OpenRunde-Regular.otf") }
    FontLoader { id: uiBoldFontLoader; source: Qt.resolvedUrl("assets/fonts/OpenRunde-Semibold.otf") }

    Scope {
        id: sharedHub

        Compositor {
            id: compositor
            onWindowChurn: { sharedHub.churn = true; churnRelease.restart(); tlDebounce.restart(); }
            onWindowClosed: addr => {
                var cw = {}, a = String(addr).replace(/^0x/, "");
                for (var k in sharedHub.closingWins) cw[k] = true;
                cw[a] = true;
                sharedHub.closingWins = cw;
                closingForget.restart();
            }
            onWorkspaceChanged: wpKick.restart()
            onGeometryChanged: {
                if (compositor.isNiri) {
                    sharedHub.monData = compositor.monData;
                    sharedHub.glassClients = compositor.glassClients;
                    sharedHub.geoHot = true;
                    geoCool.restart();
                    tlDebounce.restart();
                }
            }
        }
        readonly property alias comp: compositor

        property var monData: []
        property var glassClients: []
        property var wallpaperMap: ({})
        readonly property string boldFontFamily: uiBoldFontLoader.status === FontLoader.Ready ? uiBoldFontLoader.name : "Open Runde Semibold"

        // the single settings window lives in DewDock.qml; everything else reaches it through here
        property var bar: dewBar
        property var dock: dewDock
        property var widgets: dewWidgets
        property var desktop: desktopIcons
        property var clock: clockApp
        property var about: aboutApp
        function openSettings(pane) { dewDock.openPrefs(pane); }

        // set by DewBar / DewDock (Binding elements) when their glass needs live data
        property bool barWantsGeo: false
        property bool dockWantsGeo: false
        property bool barWantsWallpaper: false
        property bool dockWantsWallpaper: false
        property bool widgetsWantWallpaper: false

        // ── screen recording / screen sharing: the window captures sit out ──
        // A recorder (wf-recorder, a screen share) and the glass's live ScreencopyViews all pull frames from Hyprland at the same
        // time. With dozens of captures running, the compositor cut the Wayland connection ("invalid object NN") and the shell
        // crashed. While something records, the glass keeps its last frames (and refreshes slowly, only while a popover is open);
        // live capture resumes 1.5 s after the recording ends, spread over 0.6 s.
        property bool captureQuiet: false
        readonly property bool wantQuiet: dewBar.recording || dewBar.recRun || dewBar.privacy.share.length > 0
        onWantQuietChanged: { if (wantQuiet) { quietRelease.stop(); captureQuiet = true; } else quietRelease.restart(); }
        Timer { id: quietRelease; interval: 1500; onTriggered: sharedHub.captureQuiet = false }

        // ── capture hold: the Dock's window PREVIEWS (thumbnails) are not captured while windows are being opened / closed ──
        // (Liquid Glass backdrops are NOT affected: they capture exactly as in the older version, see tlFor below.)
        // Crash: opening / closing many windows quickly ended with
        //   wl_display#1: error 0: invalid object NNN
        // (WAYLAND_DEBUG showed a hyprland_toplevel_export_frame_v1 destroyed by the shell while it was still in flight, i.e. before
        // Hyprland answered ready / failed; the compositor then killed the whole Wayland connection.)
        // Two stages, so an in-flight frame is never aborted:
        //   stage 1 (captureHold): live capture stops, the current frame finishes;
        //   stage 2 (captureCut, 0.5 s later): the capture source is released. A short hold never reaches stage 2.
        // The hold starts on every openwindow / closewindow and ends 1.2 s after the last one; the previews then resume.
        // windowCapture = false (Dock Preferences, or  qs -c <config> ipc call glass captures false) switches the window previews off.
        readonly property bool windowCapture: dewDock.windowCapture      // Dock Preferences -> "Live window capture" (saved in dewdock/settings.json)
        property bool churn: false
        readonly property bool captureHold: churn || !windowCapture || dewBar.gaming
        // Liquid Glass: only stage 1, and only while windows open / close. Live capture pauses (the glass keeps its last frame, the capture
        // source stays attached, so nothing goes blank), then resumes. Not tied to the previews switch, never cut.
        // The glass no longer pauses while windows open / close (that made it lazy when a bunch of tiled terminals were opened / closed:
        // every open or close froze the whole backdrop for 350 ms, and a series of them kept it frozen). Only a close the shell itself is about
        // to send (preClose) and gaming pause it. DEW_CHURNPAUSE=1 (environment) brings the old pause back.
        readonly property bool glassHold: (churn && Quickshell.env("DEW_CHURNPAUSE") !== "0") || storm || preClose || dewBar.gaming
        property bool captureCut: false
        // ── capture storm ──
        // Windows opening / closing / re-tiling make Hyprland fail the frames that are in flight, and every failed capture is a context that is
        // destroyed and rebuilt: the burst of those is what takes the Wayland connection down ("invalid object NN"). When several captures
        // fail within two seconds (CaptureGate.js counts them) every stream and single shot sits out until it has been quiet for 1.2 s.
        property bool storm: false
        Timer {
            interval: 250; repeat: true; running: true
            onTriggered: {
                if (CaptureGate.recentFails(2000) >= 5) { stormEnd.restart(); if (!sharedHub.storm) sharedHub.storm = true; }
            }
        }
        Timer { id: stormEnd; interval: 1200; onTriggered: sharedHub.storm = false }
        // Dock previews no longer pause as a whole while windows open / close (that froze every preview for ~1.5 s):
        // only the CLOSING window's own preview stops its live capture, the moment Hyprland announces the close
        // (before the toplevel is destroyed, so no frame is ever aborted in flight). Everything else keeps running.
        // The menu bar's glass (Control Center, menus, popovers) is the part the person is LOOKING at while windows tile, so it only sits
        // out for a close the shell itself sends and for gaming: no churn pause, no storm pause. Its streams exist only while a popover is open.
        readonly property bool barHold: preClose || dewBar.gaming || (churn && Quickshell.env("DEW_CHURNPAUSE") === "1")
        readonly property bool previewHold: !windowCapture || storm || preClose || dewBar.gaming
        property var closingWins: ({})
        onCaptureHoldChanged: { if (captureHold) cutDelay.restart(); else { cutDelay.stop(); captureCut = false; } }
        Timer { id: cutDelay; interval: 500; onTriggered: sharedHub.captureCut = true }
        Timer { id: closingForget; interval: 3000; onTriggered: sharedHub.closingWins = ({}) }
        // was 1.2 s: the glass froze for over a second after every window that opened or closed. Closing windows are now handled
        // where the crash really was (SafeCapture keeps a capture alive until its in-flight frame is done), so the pause can be short.
        Timer { id: churnRelease; interval: 350; onTriggered: sharedHub.churn = false }

        // ── closing on purpose: go quiet first, then close ──
        // When the person clicks Close / Quit, every live capture stops for ~150 ms BEFORE the close request is sent, so no frame is
        // in flight when the window disappears. (A window that closes by itself is covered by SafeCapture's grace period.)
        property bool preClose: false
        property var preCloseQueue: []
        Timer {
            id: preCloseT
            interval: 150
            onTriggered: {
                var q = sharedHub.preCloseQueue;
                sharedHub.preCloseQueue = [];
                for (var i = 0; i < q.length; i++) { try { q[i](); } catch (err) { console.log("[dew] close:", err); } }
                // stay quiet through the close itself, then let go
                preCloseDone.restart();
            }
        }
        Timer { id: preCloseDone; interval: 250; onTriggered: if (sharedHub.preCloseQueue.length === 0) sharedHub.preClose = false }
        function closeQuietly(fn) {
            preClose = true;
            preCloseDone.stop();
            var q = preCloseQueue.slice();
            q.push(fn);
            preCloseQueue = q;
            preCloseT.restart();
        }
        // forget admission records of windows that no longer exist (the table grew by one entry per window ever opened)
        function tlPrune() {
            var live = {}, k, i;
            var cl = compositor.glassClients || [];
            for (i = 0; i < cl.length; i++) live[String(cl[i].address)] = true;
            for (k in tlState.ready) if (!live[k]) delete tlState.ready[k];
        }

        Timer { id: wpKick; interval: 250; onTriggered: sharedHub.refreshWallpaper() }
        function refreshWallpaper() { if (!wpProc.running) wpProc.running = true; }

        property bool geoHot: true
        property string lastActive: ""
        property string geoLast: ""
        Timer { id: geoCool; interval: 1500; onTriggered: sharedHub.geoHot = false }

        // ── window capture gate (shared by the Menu Bar and the Dock glass) ──
        // A window is only handed to a ScreencopyView 0.2 s after it appeared (shorter than the open animation, so nobody sees it),
        // and windows that appear together (opening a batch of apps, a game launcher...) are admitted ONE EVERY 110 ms instead of
        // all at once. Hyprland answers every live capture with a frame request; starting a dozen of them in the same instant
        // while a screen recorder is also pulling frames is what made the compositor drop frames and the Wayland connection
        // die ("invalid object NN"). Short-lived dialogs that close while their first frame is in flight are covered by the 0.2 s.
        property int tlTick: 0
        property var tlState: ({ ready: {}, last: 0, next: 0 })     // plain bookkeeping: mutated inside bindings WITHOUT notifying (no binding loop)
        Timer { id: tlYoung; onTriggered: { sharedHub.tlState.next = 0; sharedHub.tlTick++; } }
        Timer { id: tlDebounce; interval: 120; onTriggered: { sharedHub.tlPrune(); sharedHub.tlSeed(); sharedHub.tlTick++; } }
        function tlArm() {
            var st = tlState, d = st.next - Date.now();
            tlYoung.interval = Math.max(10, d) + 15;
            tlYoung.restart();
        }
        // Windows are admitted the moment Hyprland first lists them (not the first time their workspace becomes visible), so switching to a
        // workspace whose windows are already open captures them AT ONCE instead of after the 0.2 s "young window" delay.
        function tlSeed() {
            var st = tlState, now = Date.now(), i, a;
            var cl = compositor.glassClients || [];
            for (i = 0; i < cl.length; i++) {
                a = String(cl[i].address);
                if (st.ready[a] === undefined) { st.ready[a] = Math.max(now + 100, st.last + 70); st.last = st.ready[a]; }
            }
        }
        function tlFor(addr) {
            var a = String(addr).replace(/^0x/, "");
            var tl = compositor.toplevelFor(a);
            if (!tl) return null;
            var st = tlState, now = Date.now();
            if (st.ready[a] === undefined) {
                st.ready[a] = Math.max(now + 100, st.last + 70);
                st.last = st.ready[a];
            }
            if (st.ready[a] > now) {
                if (st.next === 0 || st.ready[a] < st.next) { st.next = st.ready[a]; Qt.callLater(tlArm); }
                return null;
            }
            return tl;
        }
        function kickGeo() {
            geoLast = ""; geoHot = true; geoCool.restart(); tlDebounce.restart();
            compositor.refreshOutputs();
        }

        // wallpaper the glass refracts (Noctalia settings.toml -> awww/swww)
        Process {
            id: wpProc
            command: ["sh", "-c",
                ""
                + "out=\"\"\n"
                + "st=\"${XDG_STATE_HOME:-$HOME/.local/state}/noctalia\"; ns=\"${NOCTALIA_STATE_HOME:-/nonexistent}\"\n"
                + "for f in \"$ns/settings.toml\" \"$st/settings.toml\" \"$HOME/.config/noctalia/settings.toml\" \"$HOME/.config/noctalia/config.toml\"; do\n"
                + "  [ -f \"$f\" ] || continue\n"
                + "  out=\"$out$(awk '\n"
                + "    /^[ \\t]*\\[\\[/ { sec = \"\"; next }\n"
                + "    /^[ \\t]*\\[/ { sec = $0; gsub(/[\\[\\] \\t\"]/, \"\", sec); next }\n"
                + "    sec ~ /^wallpaper\\.(default|last|monitors\\..+)$/ && /^[ \\t]*path[ \\t]*=/ {\n"
                + "      v = $0; sub(/^[^=]*=[ \\t]*\"/, \"\", v); sub(/\".*$/, \"\", v); print sec \"\\t\" v\n"
                + "    }' \"$f\")\n"
                + "\"\n"
                + "done\n"
                + "if [ -z \"$(printf %s \"$out\" | tr -d ' \\t\\n')\" ]; then\n"
                + "  p=$(swww query 2>/dev/null | sed -n 's/.*image: //p' | head -n1)\n"
                + "  [ -z \"$p\" ] && p=$(awww query 2>/dev/null | sed -n 's/.*image: //p' | head -n1)\n"
                + "  p=$(printf %s \"$p\" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')\n"
                + "  [ -n \"$p\" ] && out=\"wallpaper.default$(printf '\\t')$p\"\n"
                + "fi\n"
                + "printf '%s' \"$out\"\n"
            ]
            stdout: StdioCollector {
                onStreamFinished: {
                    var m = {}, lines = text.split("\n");
                    for (var i = 0; i < lines.length; i++) {
                        var k = lines[i].indexOf("\t");
                        if (k <= 0) continue;
                        var key = lines[i].substring(0, k).trim(), val = lines[i].substring(k + 1).trim();
                        if (val !== "" && m[key] === undefined) m[key] = val;
                    }
                    if (JSON.stringify(m) !== JSON.stringify(sharedHub.wallpaperMap)) sharedHub.wallpaperMap = m;
                }
            }
        }

        Timer {
            interval: 4000        // was 15 s: a wallpaper change reaches the glass within a few seconds
            repeat: true
            running: sharedHub.barWantsWallpaper || sharedHub.dockWantsWallpaper || sharedHub.widgetsWantWallpaper
            onTriggered: sharedHub.refreshWallpaper()
        }
    }

    DewBar { id: dewBar; hub: sharedHub }
    DewDock { id: dewDock; hub: sharedHub; bar: dewBar }
    // Keep the desktop layer below widgets; desktop placement also reserves each widget's live footprint.
    Desktop { id: desktopIcons; hub: sharedHub }
    DewWidgets { id: dewWidgets; hub: sharedHub }
    // The Settings toggle governs the app; a manual components.json override wins when present.
    ClockApp { id: clockApp; hub: sharedHub; appEnabled: clockApp.manualOverride ? clockApp.manualVal : dewBar.clockAppEnabled }
    AboutApp { id: aboutApp; hub: sharedHub }

    Component.onCompleted: {
        sharedHub.bar = dewBar;
        sharedHub.dock = dewDock;
        sharedHub.widgets = dewWidgets;
        sharedHub.desktop = desktopIcons;
    }

    // reopen settings even when both the Dock and the Menu Bar are disabled:
    //   qs -c DewShell ipc call settings open
    IpcHandler {
        target: "settings"
        function open(): void { dewDock.openPrefs("general"); }
        function toggle(): void { dewDock.togglePrefs("general"); }
        // qs -c DewShell ipc call settings pane wallpaper   (general, dock, menubar, appearance, wallpaper, behavior, apps, about)
        function pane(id: string): void { dewDock.openPrefs(id); }
    }
    // qs -c DewShell ipc call clock open | tab alarms | stop | snooze
    IpcHandler {
        target: "clock"
        function open(): void { clockApp.open(); }
        function tab(name: string): void { clockApp.open(name); }
        function stop(): void { clockApp.stopRing(); }
        function snooze(): void { clockApp.snooze(); }
    }
    // qs -c DewShell ipc call about open | close | toggle      (the Apple menu's "About This Linux")
    IpcHandler {
        target: "about"
        function open(): void { aboutApp.open(); }
        function close(): void { aboutApp.close(); }
        function toggle(): void { aboutApp.toggle(); }
    }
    IpcHandler {
        target: "notifications"
        function open(): void { dewBar.notifPopRequest(true); }
        function close(): void { dewBar.notifPopRequest(false); }
        function clear(): void { dewBar.notifClearAnimated(); }
        // the lock screen: a notification swiped away
        function dismiss(id: int): void { dewBar.notifDelete(id); dewBar.notifUnread = Math.max(0, dewBar.notifUnread - 1); }
    }
    // qs -c DewShell ipc call gaming toggle | on | off
    IpcHandler {
        target: "gaming"
        function toggle(): void { dewBar.gamingMode = !dewBar.gaming; }
        function on(): void { dewBar.gamingMode = true; }
        function off(): void { dewBar.gamingMode = false; dewBar.gamingAutoActive = false; }
    }
    // qs -c <config> ipc call glass captures false   (true to switch window previews back on)
    IpcHandler {
        target: "glass"
        function captures(on: bool): void { dewDock.windowCapture = on; }
    }
}
