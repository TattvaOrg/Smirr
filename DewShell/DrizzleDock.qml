import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "DrizzleConfig.js" as DC

// Drizzle-inspired multi-bar Dock for DewShell.
// Uses DewShell's native GLSL (dockglass.frag / liquidglass.frag) for Liquid Glass
// and Dew's Blur mode, plus glassicon.frag for Inverse glass icons.
Item {
    id: dRoot

    required property var host
    required property var hub
    required property var bar

    property var config: DC.defaultConfig()
    property int configRev: 0

    // Glass icon shader (.qsb)
    readonly property string glassIconSrc: decodeURIComponent(Qt.resolvedUrl("glassicon.frag").toString().replace("file://", ""))
    readonly property string glassIconOut: (host ? host.configDir : "/tmp") + "/glassicon.frag.qsb"
    property string glassIconState: "idle"
    readonly property url glassIconUrl: glassIconState === "ready"
        ? "file://" + glassIconOut
        : Qt.resolvedUrl("glassicon.frag.qsb")

    Component.onCompleted: {
        if (glassIconState === "idle") {
            glassIconState = "building";
            iconQsbProc.running = true;
        }
    }

    Process {
        id: iconQsbProc
        command: ["sh", "-c",
            "mkdir -p \"$(dirname \"$2\")\"; "
            + "for q in qsb qsb6 qsb-qt6 /usr/lib/qt6/bin/qsb /usr/lib64/qt6/bin/qsb /usr/lib/qt/bin/qsb; do "
            + "  if command -v \"$q\" >/dev/null 2>&1; then \"$q\" --qt6 -o \"$2\" \"$1\" && exit 0; fi; "
            + "done; "
            + "[ -f \"$1.qsb\" ] && cp \"$1.qsb\" \"$2\" && exit 0; "
            + "exit 1",
            "sh", dRoot.glassIconSrc, dRoot.glassIconOut]
        onExited: (code, status) => dRoot.glassIconState = (code === 0 ? "ready" : "failed")
    }

    // Effective bars list and stable ID list (prevents PanelWindow recreation on slider drags)
    readonly property var effectiveBars: {
        var _ = configRev;
        if (!host || !host.settingsReady || !host.dockEnabled) return [];
        var all = DC.effectiveBars(config);
        return all.filter(function(b) { return b && b.enabled !== false; });
    }

    readonly property var enabledBarIds: {
        var list = effectiveBars;
        var ids = [];
        for (var i = 0; i < list.length; i++) ids.push(list[i].id);
        return ids;
    }

    function barById(barId, _rev) {
        var list = effectiveBars;
        for (var i = 0; i < list.length; i++) {
            if (list[i].id === barId) return list[i];
        }
        return DC.defaultBar(barId || "bar-1", "Main Bar");
    }

    // Low-RAM effective feature flags
    readonly property bool lowRam: !!(config && config.low_ram_mode)
    readonly property var lowRamOpts: (config && config.low_ram_options) ? config.low_ram_options : DC.defaultLowRamOptions()
    readonly property bool allowAnimations: !lowRam || !!lowRamOpts.animations
    readonly property bool allowTooltips: !lowRam || !!lowRamOpts.tooltips
    readonly property bool allowApplets: !lowRam || !!lowRamOpts.applets
    readonly property bool allowHighRes: !lowRam || !!lowRamOpts.high_res_icons
    readonly property bool allowGpuGlass: !lowRam || !!lowRamOpts.gpu_glass

    // Launching bounce state (cleared when window opens or after 8 s)
    property var launching: ({})
    function markLaunching(key) {
        if (!key) return;
        var L = {};
        for (var k in launching) L[k] = launching[k];
        L[key] = Date.now();
        launching = L;
        launchPruneTimer.restart();
    }
    Timer {
        id: launchPruneTimer
        interval: 600
        repeat: true
        running: false
        onTriggered: {
            var now = Date.now();
            var tls = ToplevelManager.toplevels ? ToplevelManager.toplevels.values : [];
            var runningKeys = {};
            for (var i = 0; i < tls.length; i++) {
                if (!tls[i]) continue;
                var aid = String(tls[i].appId || "");
                var rk = host && host.normKey ? host.normKey(aid) : aid.toLowerCase();
                runningKeys[rk] = true;
            }
            var L = {};
            var any = false;
            for (var k in dRoot.launching) {
                if (!runningKeys[k] && now - dRoot.launching[k] < 8000) {
                    L[k] = dRoot.launching[k];
                    any = true;
                }
            }
            dRoot.launching = L;
            if (!any) launchPruneTimer.stop();
        }
    }

    // Shared system stats for SystemMonitor applet
    readonly property bool needsSysMon: {
        if (!allowApplets) return false;
        for (var i = 0; i < effectiveBars.length; i++) {
            var apps = effectiveBars[i].applets || [];
            if (apps.indexOf("system-monitor") >= 0) return true;
        }
        return false;
    }
    property int cpuPercent: 0
    property int ramPercent: 0
    property real _prevIdle: 0
    property real _prevTotal: 0

    Timer {
        interval: 2500
        running: dRoot.needsSysMon
        repeat: true
        triggeredOnStart: true
        onTriggered: sysMonProc.running = true
    }

    Process {
        id: sysMonProc
        command: ["sh", "-c", "head -n 1 /proc/stat; awk '/MemTotal|MemAvailable/ {print $1, $2}' /proc/meminfo"]
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = text.trim().split("\n");
                if (lines.length >= 1) {
                    var parts = lines[0].trim().split(/\s+/);
                    if (parts[0] === "cpu" && parts.length >= 5) {
                        var user = Number(parts[1]) || 0;
                        var nice = Number(parts[2]) || 0;
                        var sys = Number(parts[3]) || 0;
                        var idle = Number(parts[4]) || 0;
                        var iowait = Number(parts[5]) || 0;
                        var irq = Number(parts[6]) || 0;
                        var softirq = Number(parts[7]) || 0;
                        var tot = user + nice + sys + idle + iowait + irq + softirq;
                        var dTot = tot - dRoot._prevTotal;
                        var dIdle = (idle + iowait) - dRoot._prevIdle;
                        if (dRoot._prevTotal > 0 && dTot > 0) {
                            dRoot.cpuPercent = Math.max(0, Math.min(100, Math.round((1 - dIdle / dTot) * 100)));
                        }
                        dRoot._prevTotal = tot;
                        dRoot._prevIdle = idle + iowait;
                    }
                }
                var memTot = 0, memAvail = 0;
                for (var i = 1; i < lines.length; i++) {
                    var mp = lines[i].trim().split(/\s+/);
                    if (mp[0] === "MemTotal:") memTot = Number(mp[1]) || 0;
                    if (mp[0] === "MemAvailable:") memAvail = Number(mp[1]) || 0;
                }
                if (memTot > 0) {
                    dRoot.ramPercent = Math.max(0, Math.min(100, Math.round((1 - memAvail / memTot) * 100)));
                }
            }
        }
    }

    // Shared clock string for Clock applet
    readonly property bool needsClock: {
        if (!allowApplets) return false;
        for (var i = 0; i < effectiveBars.length; i++) {
            var apps = effectiveBars[i].applets || [];
            if (apps.indexOf("clock") >= 0) return true;
        }
        return false;
    }
    property string clockTime: Qt.formatTime(new Date(), "hh:mm")
    property string clockDate: Qt.formatDate(new Date(), "ddd d")
    Timer {
        interval: 15000
        running: dRoot.needsClock
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            var now = new Date();
            dRoot.clockTime = Qt.formatTime(now, "hh:mm");
            dRoot.clockDate = Qt.formatDate(now, "ddd d");
        }
    }

    function buildBarItems(barCfg) {
        if (!host || !barCfg) return [];
        var _ = host.rev + dRoot.configRev;
        var pinned = (barCfg.pinned_apps && barCfg.pinned_apps.length > 0)
            ? barCfg.pinned_apps
            : ((dRoot.config && dRoot.config.pinned_apps) ? dRoot.config.pinned_apps : []);
        var tls = ToplevelManager.toplevels ? ToplevelManager.toplevels.values : [];
        var filter = barCfg.filter || "all";
        var grouping = barCfg.window_grouping || "badge";

        var winByKey = {};
        var allWins = [];
        for (var i = 0; i < tls.length; i++) {
            var tl = tls[i];
            if (!tl) continue;
            var appId = String(tl.appId || tl.title || "app");
            var key = host.normKey ? host.normKey(appId) : appId.toLowerCase();
            if (!winByKey[key]) winByKey[key] = [];
            winByKey[key].push(tl);
            allWins.push({ tl: tl, key: key, appId: appId });
        }

        var items = [];
        var seenPinned = {};

        // 1. Pinned apps
        if (filter !== "open-only") {
            for (var p = 0; p < pinned.length; p++) {
                var rawPin = String(pinned[p]);
                var cleanId = rawPin.replace(/\.desktop$/i, "");
                var pk = host.normKey ? host.normKey(cleanId) : cleanId.toLowerCase();
                seenPinned[pk] = true;
                var entry = null;
                try { entry = DesktopEntries.byId(cleanId); } catch (e) {}
                if (!entry && DesktopEntries.heuristicLookup) {
                    try { entry = DesktopEntries.heuristicLookup(cleanId); } catch (e2) {}
                }
                var wins = winByKey[pk] || [];
                if (filter === "workspace-focused" && wins.length === 0) continue;

                if (grouping === "separate" && wins.length > 0) {
                    for (var w = 0; w < wins.length; w++) {
                        items.push({
                            kind: "win",
                            key: pk,
                            appId: cleanId,
                            name: wins[w].title || (entry ? entry.name : cleanId),
                            icon: entry ? entry.icon : cleanId,
                            pinned: true,
                            toplevel: wins[w],
                            wins: [wins[w]],
                            count: 1,
                            active: !!wins[w].activated
                        });
                    }
                } else {
                    items.push({
                        kind: "app",
                        key: pk,
                        appId: cleanId,
                        name: entry ? entry.name : cleanId,
                        icon: entry ? entry.icon : cleanId,
                        pinned: true,
                        toplevel: wins.length > 0 ? wins[0] : null,
                        wins: wins,
                        count: wins.length,
                        active: wins.some(function(x) { return !!x.activated; })
                    });
                }
            }
        }

        // 2. Unpinned running windows
        if (filter !== "pinned-only") {
            if (grouping === "separate") {
                for (var j = 0; j < allWins.length; j++) {
                    var aw = allWins[j];
                    if (seenPinned[aw.key]) continue;
                    var e2 = null;
                    try { e2 = DesktopEntries.byId(aw.appId); } catch (ex) {}
                    if (!e2 && DesktopEntries.heuristicLookup) {
                        try { e2 = DesktopEntries.heuristicLookup(aw.appId); } catch (ex2) {}
                    }
                    items.push({
                        kind: "win",
                        key: aw.key,
                        appId: aw.appId,
                        name: aw.tl.title || (e2 ? e2.name : aw.appId),
                        icon: e2 ? e2.icon : aw.appId,
                        pinned: false,
                        toplevel: aw.tl,
                        wins: [aw.tl],
                        count: 1,
                        active: !!aw.tl.activated
                    });
                }
            } else {
                var unpinnedOrder = [];
                var unpinnedGroups = {};
                for (var k = 0; k < allWins.length; k++) {
                    var uw = allWins[k];
                    if (seenPinned[uw.key]) continue;
                    if (!unpinnedGroups[uw.key]) {
                        unpinnedGroups[uw.key] = [];
                        unpinnedOrder.push(uw.key);
                    }
                    unpinnedGroups[uw.key].push(uw.tl);
                }
                for (var u = 0; u < unpinnedOrder.length; u++) {
                    var uk = unpinnedOrder[u];
                    var uwins = unpinnedGroups[uk];
                    var firstId = String(uwins[0].appId || uk);
                    var ue = null;
                    try { ue = DesktopEntries.byId(firstId); } catch (ex3) {}
                    if (!ue && DesktopEntries.heuristicLookup) {
                        try { ue = DesktopEntries.heuristicLookup(firstId); } catch (ex4) {}
                    }
                    items.push({
                        kind: "app",
                        key: uk,
                        appId: firstId,
                        name: ue ? ue.name : firstId,
                        icon: ue ? ue.icon : firstId,
                        pinned: false,
                        toplevel: uwins[0],
                        wins: uwins,
                        count: uwins.length,
                        active: uwins.some(function(x) { return !!x.activated; })
                    });
                }
            }
        }

        // 3. Minimized windows (Dew's Genie minimize)
        if (host.minimized && host.minimized.length > 0 && filter !== "pinned-only") {
            for (var m = 0; m < host.minimized.length; m++) {
                var minItem = host.minimized[m];
                items.push({
                    kind: "minimized",
                    key: "min-" + m,
                    appId: minItem.appId || "",
                    name: minItem.title || "Minimized",
                    icon: minItem.icon || minItem.appId || "window",
                    pinned: false,
                    toplevel: minItem.tl || null,
                    wins: [],
                    count: 0,
                    active: false,
                    minIndex: m
                });
            }
        }

        // 4. Drizzle Applets
        if (dRoot.allowApplets && Array.isArray(barCfg.applets)) {
            for (var a = 0; a < barCfg.applets.length; a++) {
                var ak = barCfg.applets[a];
                items.push({
                    kind: "applet",
                    appletKind: ak,
                    key: "applet-" + ak,
                    name: ak === "app-launcher" ? "App Launcher"
                        : (ak === "system-monitor" ? "System Monitor" : "Clock"),
                    pinned: false,
                    wins: [],
                    count: 0,
                    active: false
                });
            }
        }

        return items;
    }

    function launchOrFocus(item) {
        if (!item || !host) return;
        if (item.kind === "applet") {
            if (item.appletKind === "app-launcher") {
                if (dRoot.bar && dRoot.bar.toggleLauncher) dRoot.bar.toggleLauncher();
                else Quickshell.execDetached(["qs", "-c", "DewShell", "ipc", "call", "launcher", "toggle"]);
            } else if (item.appletKind === "system-monitor") {
                Quickshell.execDetached(["sh", "-c", "btop || htop || gnome-system-monitor"]);
            } else if (item.appletKind === "clock") {
                host.openPrefs("general");
            }
            return;
        }
        if (item.kind === "minimized") {
            if (host.restoreMinimized) host.restoreMinimized(item.minIndex);
            else if (item.toplevel && item.toplevel.activate) item.toplevel.activate();
            return;
        }
        if (item.toplevel && item.wins && item.wins.length > 0) {
            if (item.toplevel.activate) item.toplevel.activate();
            return;
        }
        var ent = null;
        try { ent = DesktopEntries.byId(item.appId); } catch (e) {}
        if (!ent && DesktopEntries.heuristicLookup) {
            try { ent = DesktopEntries.heuristicLookup(item.appId); } catch (e2) {}
        }
        if (ent && ent.execute) {
            ent.execute();
        } else if (item.appId) {
            Quickshell.execDetached([item.appId]);
        }
    }

    function togglePinForBar(barCfg, item) {
        if (!barCfg || !item || item.kind === "applet" || item.kind === "minimized") return;
        if (!host || !host.updateDrizzleBar) return;
        var list = (barCfg.pinned_apps || []).slice();
        var id = item.appId || item.key;
        var idx = -1;
        for (var i = 0; i < list.length; i++) {
            var norm = host.normKey ? host.normKey(String(list[i]).replace(/\.desktop$/i, "")) : String(list[i]).toLowerCase();
            if (norm === item.key || String(list[i]) === id) { idx = i; break; }
        }
        if (idx >= 0) list.splice(idx, 1);
        else list.push(id);
        host.updateDrizzleBar(barCfg.id, { pinned_apps: list });
    }

    function reorderPinForBar(barCfg, fromAppId, toAppId) {
        if (!barCfg || !host || !host.updateDrizzleBar) return;
        var list = (barCfg.pinned_apps || []).slice();
        var fi = list.indexOf(fromAppId);
        var ti = list.indexOf(toAppId);
        if (fi < 0 || ti < 0 || fi === ti) return;
        var moved = list.splice(fi, 1)[0];
        list.splice(ti, 0, moved);
        host.updateDrizzleBar(barCfg.id, { pinned_apps: list });
    }

    // One PanelWindow per enabled bar ID (stable ID model prevents recreation on slider drags)
    Variants {
        model: dRoot.enabledBarIds

        PanelWindow {
            id: barWin
            required property string modelData
            readonly property var barCfg: dRoot.barById(modelData, dRoot.configRev)
            readonly property bool isVert: barCfg.position === "left" || barCfg.position === "right"
            readonly property bool isTop: barCfg.position === "top"
            readonly property bool isBottom: barCfg.position === "bottom"
            readonly property bool isLeft: barCfg.position === "left"
            readonly property bool isRight: barCfg.position === "right"

            screen: {
                var screens = Quickshell.screens;
                if (dRoot.host && dRoot.host.monitor !== "") {
                    for (var i = 0; i < screens.length; i++) {
                        if (screens[i].name === dRoot.host.monitor) return screens[i];
                    }
                }
                return screens.length > 0 ? screens[0] : null;
            }

            anchors {
                top: !isBottom
                bottom: !isTop
                left: !isRight
                right: !isLeft
            }

            readonly property real iconSz: barCfg.icon_size || 48
            readonly property real spacingPx: barCfg.icon_spacing !== undefined ? barCfg.icon_spacing : 10
            readonly property real marginPx: barCfg.bottom_margin !== undefined ? barCfg.bottom_margin : 10
            readonly property real magScale: (barCfg.magnification_enabled && dRoot.allowAnimations) ? (barCfg.magnification_scale || 1.55) : 1.0
            readonly property real magRad: barCfg.magnification_radius || 88
            readonly property real animMult: dRoot.allowAnimations ? (1.0 / Math.max(0.25, barCfg.animation_speed || 1.0)) : 0.0
            readonly property real dockThickness: iconSz + 18
            readonly property real surfaceBreadth: Math.round(iconSz * magScale + marginPx + 64)

            implicitWidth: isVert ? surfaceBreadth : (screen ? screen.width : 1920)
            implicitHeight: isVert ? (screen ? screen.height : 1080) : surfaceBreadth
            color: "transparent"

            exclusionMode: ExclusionMode.Normal
            exclusiveZone: barCfg.visibility === "always-show" ? (dockThickness + marginPx) : 0

            WlrLayershell.namespace: "dewdock"
            WlrLayershell.layer: WlrLayer.Top

            property bool pointerHovering: false
            property bool edgeHot: false
            property var menuItem: null
            property int hoveredIdx: -1
            property real rawMx: -1
            property real mx: -1
            property real strength: (pointerHovering && barCfg.magnification_enabled && dRoot.allowAnimations) ? 1 : 0
            Behavior on strength {
                enabled: dRoot.allowAnimations
                NumberAnimation { duration: Math.round(140 * barWin.animMult); easing.type: Easing.OutCubic }
            }
            property string dragAppId: ""

            // Smooth pointer interpolation (from DewDock's proven magnification loop)
            FrameAnimation {
                running: dRoot.allowAnimations && (barWin.pointerHovering || barWin.strength > 0.01) && barWin.rawMx >= 0
                onTriggered: {
                    if (barWin.mx < 0) {
                        barWin.mx = barWin.rawMx;
                    } else {
                        var speed = Math.min(0.55, 0.32 * (barCfg.animation_speed || 1.0));
                        barWin.mx += (barWin.rawMx - barWin.mx) * speed;
                    }
                }
            }

            readonly property bool smartShouldHide: {
                if (barCfg.visibility !== "smart-hide") return false;
                var tls = ToplevelManager.toplevels ? ToplevelManager.toplevels.values : [];
                for (var i = 0; i < tls.length; i++) {
                    if (tls[i] && (tls[i].maximized || tls[i].fullscreen)) return true;
                }
                return false;
            }

            readonly property bool tucked: {
                if (menuItem !== null) return false;
                if (pointerHovering || edgeHot) return false;
                if (barCfg.visibility === "auto-hide") return true;
                if (barCfg.visibility === "smart-hide") return smartShouldHide;
                return false;
            }

            Timer {
                id: untuckDelay
                interval: 220
                onTriggered: barWin.edgeHot = false
            }

            mask: Region { item: maskProxy }

            Item {
                id: maskProxy
                x: barWin.tucked ? (barWin.isRight ? barWin.width - 4 : 0) : (menuOverlay.visible ? 0 : dockPill.x - 16)
                y: barWin.tucked ? (barWin.isBottom ? barWin.height - 4 : 0) : (menuOverlay.visible ? 0 : dockPill.y - 16)
                width: barWin.tucked ? (barWin.isVert ? 4 : barWin.width) : (menuOverlay.visible ? barWin.width : dockPill.width + 32)
                height: barWin.tucked ? (barWin.isVert ? barWin.height : 4) : (menuOverlay.visible ? barWin.height : dockPill.height + 32)
            }

            MouseArea {
                anchors.fill: maskProxy
                enabled: barWin.tucked
                hoverEnabled: true
                onEntered: {
                    untuckDelay.stop();
                    barWin.edgeHot = true;
                }
            }

            readonly property var dockItems: dRoot.buildBarItems(barCfg)

            // Main Dock Pill
            Item {
                id: dockPill
                width: barWin.isVert ? barWin.dockThickness : Math.max(barWin.iconSz + 24, itemsGrid.implicitWidth + 24)
                height: barWin.isVert ? Math.max(barWin.iconSz + 24, itemsGrid.implicitHeight + 24) : barWin.dockThickness

                readonly property real edgePad: 16
                x: {
                    if (barWin.isLeft) return barWin.tucked ? -width - 12 : barWin.marginPx;
                    if (barWin.isRight) return barWin.tucked ? barWin.width + 12 : (barWin.width - width - barWin.marginPx);
                    if (barCfg.alignment === "start") return edgePad;
                    if (barCfg.alignment === "end") return barWin.width - width - edgePad;
                    return (barWin.width - width) / 2;
                }
                y: {
                    if (barWin.isTop) return barWin.tucked ? -height - 12 : barWin.marginPx;
                    if (barWin.isBottom) return barWin.tucked ? barWin.height + 12 : (barWin.height - height - barWin.marginPx);
                    if (barCfg.alignment === "start") return edgePad;
                    if (barCfg.alignment === "end") return barWin.height - height - edgePad;
                    return (barWin.height - height) / 2;
                }

                Behavior on x { enabled: dRoot.allowAnimations; NumberAnimation { duration: Math.round(200 * barWin.animMult); easing.type: Easing.OutCubic } }
                Behavior on y { enabled: dRoot.allowAnimations; NumberAnimation { duration: Math.round(200 * barWin.animMult); easing.type: Easing.OutCubic } }

                readonly property bool useGlass: barCfg.theme === "glass" && dRoot.allowGpuGlass && dRoot.host && dRoot.host.glassState === "ready"
                readonly property bool isDark: dRoot.host ? dRoot.host.dockDark : true
                readonly property real cornerR: dRoot.host ? Math.min(dRoot.host.cornerRadius, Math.min(width, height) / 2) : 18

                // Blur / Fallback background
                Rectangle {
                    anchors.fill: parent
                    visible: !dockPill.useGlass
                    radius: dockPill.cornerR
                    color: dockPill.isDark
                        ? Qt.rgba(0.11, 0.11, 0.13, dRoot.host ? Math.max(0.55, dRoot.host.glassOpacity) : 0.72)
                        : Qt.rgba(0.96, 0.96, 0.98, dRoot.host ? Math.max(0.60, dRoot.host.glassOpacity) : 0.75)
                    border.width: 1
                    border.color: dockPill.isDark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(0, 0, 0, 0.12)
                }

                // DewShell's native GLSL Liquid Glass (dockglass.frag / liquidglass.frag)
                Loader {
                    id: glassBgLoader
                    anchors.fill: parent
                    active: dockPill.useGlass && !barWin.tucked
                    sourceComponent: Item {
                        id: dg
                        readonly property real padPx: (dRoot.host && dRoot.host.dockGlassNew) ? 30 : 10
                        readonly property color edgeCol: (dRoot.bar && dRoot.bar.menuBorderColor) ? dRoot.bar.menuBorderColor : "#8A9AB5"
                        readonly property string wallUrl: {
                            if (!dRoot.host || !dRoot.host.wallpaperFor || !dRoot.host.fileUrl) return "";
                            var sName = barWin.screen ? barWin.screen.name : "";
                            return dRoot.host.fileUrl(dRoot.host.wallpaperFor(sName));
                        }

                        // Full-screen backdrop (wallpaper + live windows) with 160 px mirrored edge padding
                        Item {
                            id: flatRoot
                            visible: false
                            width: barWin.screen ? barWin.screen.width : 1920
                            height: barWin.screen ? barWin.screen.height : 1080
                            Rectangle { x: -160; y: -160; width: parent.width + 320; height: parent.height + 320; color: "#000000" }
                            Item {
                                id: bd
                                anchors.fill: parent
                                Image {
                                    anchors.fill: parent
                                    source: dg.wallUrl
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                }
                                Repeater {
                                    model: (dRoot.host && dRoot.host.windowCapture && dRoot.host.glassClients) ? dRoot.host.glassClients : []
                                    delegate: ScreencopyView {
                                        required property var modelData
                                        x: modelData.x || 0
                                        y: modelData.y || 0
                                        width: modelData.w || 0
                                        height: modelData.h || 0
                                        captureSource: (dRoot.hub && dRoot.hub.tlFor) ? dRoot.hub.tlFor(modelData.id) : null
                                        live: true
                                        visible: captureSource !== null && width > 0 && height > 0
                                    }
                                }
                            }
                            ShaderEffectSource { id: flatSrc; anchors.fill: parent; sourceItem: bd; live: true; hideSource: false }
                            ShaderEffectSource { x: flatRoot.width; y: 0; width: 160; height: flatRoot.height; sourceItem: flatSrc; sourceRect: Qt.rect(flatRoot.width - 160, 0, 160, flatRoot.height); textureMirroring: ShaderEffectSource.MirrorHorizontally; live: true; hideSource: false }
                            ShaderEffectSource { x: -160; y: 0; width: 160; height: flatRoot.height; sourceItem: flatSrc; sourceRect: Qt.rect(0, 0, 160, flatRoot.height); textureMirroring: ShaderEffectSource.MirrorHorizontally; live: true; hideSource: false }
                            ShaderEffectSource { x: 0; y: -160; width: flatRoot.width; height: 160; sourceItem: flatSrc; sourceRect: Qt.rect(0, 0, flatRoot.width, 160); textureMirroring: ShaderEffectSource.MirrorVertically; live: true; hideSource: false }
                            ShaderEffectSource { x: 0; y: flatRoot.height; width: flatRoot.width; height: 160; sourceItem: flatSrc; sourceRect: Qt.rect(0, flatRoot.height - 160, flatRoot.width, 160); textureMirroring: ShaderEffectSource.MirrorVertically; live: true; hideSource: false }
                        }

                        readonly property real screenOffX: barWin.isRight && barWin.screen ? (barWin.screen.width - barWin.width) : 0
                        readonly property real screenOffY: barWin.isBottom && barWin.screen ? (barWin.screen.height - barWin.height) : 0

                        ShaderEffectSource {
                            id: bsrc
                            sourceItem: flatRoot
                            visible: false
                            live: true
                            sourceRect: Qt.rect(
                                dg.screenOffX + dockPill.x - dg.padPx,
                                dg.screenOffY + dockPill.y - dg.padPx,
                                Math.max(1, dockPill.width + 2 * dg.padPx),
                                Math.max(1, dockPill.height + 2 * dg.padPx)
                            )
                        }

                        MultiEffect {
                            id: bblurFx
                            source: bsrc
                            width: Math.max(1, dockPill.width + 2 * dg.padPx)
                            height: Math.max(1, dockPill.height + 2 * dg.padPx)
                            blurEnabled: true
                            blurMax: 64
                            blur: Math.min(1.0, ((dRoot.host ? dRoot.host.glassBlur : 5) + 8) / 48.0)
                            autoPaddingEnabled: false
                            visible: false
                        }

                        ShaderEffectSource {
                            id: bblur
                            sourceItem: bblurFx
                            live: true
                            visible: false
                        }

                        ShaderEffect {
                            x: -dg.padPx
                            y: -dg.padPx
                            width: dockPill.width + 2 * dg.padPx
                            height: dockPill.height + 2 * dg.padPx
                            fragmentShader: dRoot.host ? dRoot.host.dockGlassUrl : ""
                            property variant src: bblur
                            property vector4d edgeTint: Qt.vector4d(dg.edgeCol.r, dg.edgeCol.g, dg.edgeCol.b, (dRoot.host && dRoot.host.dockGlassNew) ? 0.5 : 0)
                            property real padPx: dg.padPx
                            property vector2d itemSize: Qt.vector2d(width, height)
                            property vector2d glassSize: Qt.vector2d(dockPill.width, dockPill.height)
                            property vector2d srcSize: Qt.vector2d(width, height)
                            property vector2d srcOffset: Qt.vector2d(0, 0)
                            property real pad: dg.padPx
                            property real radius: dockPill.cornerR
                            property real bezel: Math.min(Math.min(dockPill.width, dockPill.height) * 0.36, 26)
                            property real thickness: 30 * (dRoot.host ? dRoot.host.glassLiquid : 1.0)
                            property real dispersion: 0.06 * (dRoot.host ? dRoot.host.glassLiquid : 1.0)
                            property real magnify: 0.08 * (dRoot.host ? dRoot.host.glassLiquid : 1.0)
                            property real rim: (dRoot.host ? dRoot.host.glassRim : 1.0) * 0.22
                            property real grain: (dRoot.host ? dRoot.host.glassGrain : 0.2) * 0.3
                            property real blurPx: 1.5
                            property real tintMix: (dRoot.host ? dRoot.host.glassOpacity : 0.42) * 0.55
                            property real saturation: 1.25
                            property real dark: dockPill.isDark ? 1 : 0
                            property real debug: 0
                            property real shadowAmt: 0.35
                            property real rimTint: 0
                            property real ringW: 0
                        }
                    }
                }

                // HoverHandler tracks pointer across entire dock pill even over child MouseAreas
                HoverHandler {
                    id: dockHover
                    onHoveredChanged: {
                        if (hovered) {
                            untuckDelay.stop();
                            barWin.pointerHovering = true;
                            barWin.edgeHot = true;
                        } else {
                            barWin.pointerHovering = false;
                            barWin.hoveredIdx = -1;
                            untuckDelay.restart();
                        }
                    }
                    onPointChanged: {
                        if (hovered) {
                            barWin.rawMx = barWin.isVert ? point.position.y : point.position.x;
                            if (barWin.strength < 0.02) barWin.mx = barWin.rawMx;
                        }
                    }
                }

                // Dock items layout (Grid with 1 col when vertical, 999 cols when horizontal)
                Grid {
                    id: itemsGrid
                    anchors.centerIn: parent
                    columns: barWin.isVert ? 1 : 999
                    spacing: barWin.spacingPx

                    Repeater {
                        model: barWin.dockItems
                        delegate: Item {
                            id: iconSlot
                            required property var modelData
                            required property int index

                            readonly property real baseSz: barWin.iconSz
                            readonly property real itemCenter: (barWin.isVert ? (y + height / 2) : (x + width / 2)) + 12
                            readonly property real ptr: barWin.mx
                            readonly property real dist: ptr >= 0 ? Math.abs(ptr - itemCenter) : 9999
                            readonly property real curve: (barWin.strength > 0.001 && ptr >= 0 && dist < barWin.magRad)
                                ? Math.pow(Math.cos((dist / barWin.magRad) * (Math.PI / 2)), 2)
                                : 0
                            readonly property real magFactor: 1.0 + (barWin.magScale - 1.0) * curve * barWin.strength

                            // Expand slot along dock axis so magnified icons glide apart smoothly
                            width: barWin.isVert ? baseSz : (baseSz * magFactor)
                            height: barWin.isVert ? (baseSz * magFactor) : baseSz

                            // macOS launch bounce + settle bounce (from DewDock)
                            property real lift: 0
                            readonly property bool wantBounce: barCfg.bounce_enabled && dRoot.allowAnimations
                                && iconSlot.modelData.kind !== "applet"
                                && dRoot.launching[iconSlot.modelData.key] !== undefined
                            property bool bounceShown: false
                            function bounceStep() {
                                if (barWin.tucked) return;
                                if (wantBounce) {
                                    bounceShown = true;
                                    if (!bounceAnim.running && !settleAnim.running) bounceAnim.start();
                                } else if (bounceShown && !bounceAnim.running && !settleAnim.running) {
                                    bounceShown = false;
                                    settleAnim.start();
                                }
                            }
                            onWantBounceChanged: bounceStep()

                            SequentialAnimation {
                                id: bounceAnim
                                NumberAnimation { target: iconSlot; property: "lift"; to: iconSlot.baseSz * 0.42; duration: Math.round(280 * barWin.animMult); easing.type: Easing.OutCubic }
                                NumberAnimation { target: iconSlot; property: "lift"; to: 0; duration: Math.round(280 * barWin.animMult); easing.type: Easing.InCubic }
                                onFinished: iconSlot.bounceStep()
                            }
                            SequentialAnimation {
                                id: settleAnim
                                NumberAnimation { target: iconSlot; property: "lift"; to: iconSlot.baseSz * 0.16; duration: Math.round(170 * barWin.animMult); easing.type: Easing.OutQuad }
                                NumberAnimation { target: iconSlot; property: "lift"; to: 0; duration: Math.round(170 * barWin.animMult); easing.type: Easing.InQuad }
                                NumberAnimation { target: iconSlot; property: "lift"; to: iconSlot.baseSz * 0.06; duration: Math.round(120 * barWin.animMult); easing.type: Easing.OutQuad }
                                NumberAnimation { target: iconSlot; property: "lift"; to: 0; duration: Math.round(120 * barWin.animMult); easing.type: Easing.InQuad }
                                onFinished: iconSlot.bounceStep()
                            }

                            Item {
                                id: scaledWrap
                                width: Math.max(1, Math.round(iconSlot.baseSz * 0.99 * iconSlot.magFactor))
                                height: width
                                anchors.horizontalCenter: barWin.isVert ? undefined : parent.horizontalCenter
                                anchors.verticalCenter: barWin.isVert ? parent.verticalCenter : undefined
                                anchors.bottom: barWin.isBottom ? parent.bottom : undefined
                                anchors.top: barWin.isTop ? parent.top : undefined
                                anchors.left: barWin.isLeft ? parent.left : undefined
                                anchors.right: barWin.isRight ? parent.right : undefined
                                transform: Translate {
                                    x: barWin.isLeft ? iconSlot.lift : (barWin.isRight ? -iconSlot.lift : 0)
                                    y: barWin.isTop ? iconSlot.lift : (barWin.isBottom ? -iconSlot.lift : 0)
                                }

                                // 1. Regular App / Window / Minimized icon
                                Image {
                                    id: rawIcon
                                    anchors.fill: parent
                                    visible: iconSlot.modelData.kind !== "applet"
                                    opacity: (barCfg.glass_icon_mode === "inverse" && dRoot.allowGpuGlass) ? 0.0 : 1.0
                                    source: (dRoot.host && iconSlot.modelData.icon) ? dRoot.host.iconSrc(iconSlot.modelData.icon) : ""
                                    sourceSize: dRoot.allowHighRes
                                        ? Qt.size(Math.ceil(iconSlot.baseSz * barWin.magScale * 1.25), Math.ceil(iconSlot.baseSz * barWin.magScale * 1.25))
                                        : Qt.size(48, 48)
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    mipmap: dRoot.allowHighRes
                                    asynchronous: true
                                }

                                ShaderEffectSource {
                                    id: iconTex
                                    sourceItem: rawIcon
                                    hideSource: false
                                    live: true
                                    visible: false
                                }

                                // 2. Drizzle Inverse Glass Icon via glassicon.frag.qsb
                                ShaderEffect {
                                    anchors.fill: parent
                                    visible: iconSlot.modelData.kind !== "applet" && barCfg.glass_icon_mode === "inverse" && dRoot.allowGpuGlass
                                    fragmentShader: dRoot.glassIconUrl
                                    property variant source: iconTex
                                    property vector2d itemSize: Qt.vector2d(width, height)
                                    property real glassMode: 2.0
                                    property real darkMode: dockPill.isDark ? 1.0 : 0.0
                                }

                                // 3. Drizzle Applets
                                Rectangle {
                                    anchors.fill: parent
                                    visible: iconSlot.modelData.kind === "applet"
                                    radius: width * 0.24
                                    color: dockPill.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.08)
                                    border.width: 1
                                    border.color: dockPill.isDark ? Qt.rgba(1, 1, 1, 0.24) : Qt.rgba(0, 0, 0, 0.14)

                                    Grid {
                                        visible: iconSlot.modelData.appletKind === "app-launcher"
                                        anchors.centerIn: parent
                                        columns: 3; spacing: Math.max(2, scaledWrap.width * 0.08)
                                        Repeater {
                                            model: 9
                                            Rectangle {
                                                width: Math.max(3, scaledWrap.width * 0.12)
                                                height: width
                                                radius: width * 0.35
                                                color: dockPill.isDark ? "#F2F2F7" : "#1C1C1E"
                                            }
                                        }
                                    }

                                    Column {
                                        visible: iconSlot.modelData.appletKind === "system-monitor"
                                        anchors.centerIn: parent
                                        spacing: 1
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: "CPU " + dRoot.cpuPercent + "%"
                                            font.pixelSize: Math.max(8, Math.round(scaledWrap.width * 0.18))
                                            font.bold: true
                                            color: dockPill.isDark ? "#64D2FF" : "#007AFF"
                                        }
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: "RAM " + dRoot.ramPercent + "%"
                                            font.pixelSize: Math.max(8, Math.round(scaledWrap.width * 0.18))
                                            font.bold: true
                                            color: dockPill.isDark ? "#30D158" : "#248A3D"
                                        }
                                    }

                                    Column {
                                        visible: iconSlot.modelData.appletKind === "clock"
                                        anchors.centerIn: parent
                                        spacing: 0
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: dRoot.clockTime
                                            font.pixelSize: Math.max(9, Math.round(scaledWrap.width * 0.24))
                                            font.bold: true
                                            color: dockPill.isDark ? "#FFFFFF" : "#1C1C1E"
                                        }
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: dRoot.clockDate
                                            font.pixelSize: Math.max(7, Math.round(scaledWrap.width * 0.16))
                                            color: dockPill.isDark ? "#AEAEB2" : "#636366"
                                        }
                                    }
                                }

                                // Window count badge
                                Rectangle {
                                    visible: barCfg.window_grouping === "badge" && iconSlot.modelData.count > 1
                                    width: Math.max(15, scaledWrap.width * 0.32)
                                    height: width
                                    radius: width / 2
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.topMargin: -2
                                    anchors.rightMargin: -2
                                    color: barCfg.badge_color || "#ef4444"
                                    border.width: 1.5
                                    border.color: "#FFFFFF"
                                    Text {
                                        anchors.centerIn: parent
                                        text: iconSlot.modelData.count > 9 ? "9+" : String(iconSlot.modelData.count)
                                        color: "#FFFFFF"
                                        font.pixelSize: Math.max(8, Math.round(parent.height * 0.58))
                                        font.bold: true
                                    }
                                }

                                // Running indicator dot
                                Rectangle {
                                    visible: iconSlot.modelData.count > 0
                                    width: iconSlot.modelData.active ? 8 : 4
                                    height: 4
                                    radius: 2
                                    anchors.horizontalCenter: barWin.isVert ? undefined : parent.horizontalCenter
                                    anchors.verticalCenter: barWin.isVert ? parent.verticalCenter : undefined
                                    anchors.bottom: barWin.isBottom ? parent.bottom : undefined
                                    anchors.top: barWin.isTop ? parent.top : undefined
                                    anchors.left: barWin.isLeft ? parent.left : undefined
                                    anchors.right: barWin.isRight ? parent.right : undefined
                                    anchors.bottomMargin: -6
                                    anchors.topMargin: -6
                                    anchors.leftMargin: -6
                                    anchors.rightMargin: -6
                                    color: iconSlot.modelData.active ? (dRoot.host ? dRoot.host.accent : "#0A84FF") : (dockPill.isDark ? "#EBEBF5" : "#3A3A3C")
                                }

                                // Hover tooltip
                                Rectangle {
                                    visible: dRoot.allowTooltips && barWin.hoveredIdx === iconSlot.index && barWin.menuItem === null
                                    width: tipLbl.implicitWidth + 16
                                    height: 24
                                    radius: 8
                                    color: dockPill.isDark ? Qt.rgba(0.12, 0.12, 0.14, 0.90) : Qt.rgba(0.98, 0.98, 1.0, 0.92)
                                    border.width: 1
                                    border.color: dockPill.isDark ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(0, 0, 0, 0.12)
                                    anchors.horizontalCenter: barWin.isVert ? undefined : parent.horizontalCenter
                                    anchors.verticalCenter: barWin.isVert ? parent.verticalCenter : undefined
                                    anchors.bottom: barWin.isBottom ? parent.top : undefined
                                    anchors.top: barWin.isTop ? parent.bottom : undefined
                                    anchors.left: barWin.isLeft ? parent.right : undefined
                                    anchors.right: barWin.isRight ? parent.left : undefined
                                    anchors.margins: 10
                                    Text {
                                        id: tipLbl
                                        anchors.centerIn: parent
                                        text: iconSlot.modelData.name || ""
                                        font.pixelSize: 12
                                        color: dockPill.isDark ? "#FFFFFF" : "#1C1C1E"
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    onEntered: barWin.hoveredIdx = iconSlot.index
                                    onExited: if (barWin.hoveredIdx === iconSlot.index) barWin.hoveredIdx = -1
                                    onPressed: mouse => {
                                        if (mouse.button === Qt.LeftButton && barCfg.drag_reorder_enabled && iconSlot.modelData.pinned) {
                                            barWin.dragAppId = iconSlot.modelData.appId;
                                        }
                                    }
                                    onReleased: mouse => {
                                        if (barWin.dragAppId !== "" && iconSlot.modelData.pinned && barWin.dragAppId !== iconSlot.modelData.appId) {
                                            dRoot.reorderPinForBar(barCfg, barWin.dragAppId, iconSlot.modelData.appId);
                                        }
                                        barWin.dragAppId = "";
                                    }
                                    onClicked: mouse => {
                                        if (mouse.button === Qt.RightButton) {
                                            barWin.menuItem = iconSlot.modelData;
                                        } else {
                                            if (barCfg.bounce_enabled && dRoot.allowAnimations && iconSlot.modelData.kind !== "applet" && iconSlot.modelData.count === 0) {
                                                dRoot.markLaunching(iconSlot.modelData.key);
                                            }
                                            dRoot.launchOrFocus(iconSlot.modelData);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Right-click context menu overlay
            Item {
                id: menuOverlay
                anchors.fill: parent
                visible: barWin.menuItem !== null

                MouseArea {
                    anchors.fill: parent
                    onClicked: barWin.menuItem = null
                }

                Rectangle {
                    id: ctxMenu
                    width: 190
                    height: ctxCol.implicitHeight + 12
                    radius: 12
                    x: Math.max(12, Math.min(barWin.width - width - 12, dockPill.x + dockPill.width / 2 - width / 2))
                    y: barWin.isTop ? (dockPill.y + dockPill.height + 10) : (dockPill.y - height - 10)
                    color: dockPill.isDark ? Qt.rgba(0.13, 0.13, 0.15, 0.94) : Qt.rgba(0.98, 0.98, 1.0, 0.95)
                    border.width: 1
                    border.color: dockPill.isDark ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(0, 0, 0, 0.12)

                    Column {
                        id: ctxCol
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 2

                        Repeater {
                            model: {
                                var it = barWin.menuItem;
                                if (!it) return [];
                                var list = [];
                                if (it.kind !== "applet" && it.kind !== "minimized") {
                                    list.push({
                                        label: it.pinned ? "Remove from Dock" : "Keep in Dock",
                                        act: function() { dRoot.togglePinForBar(barCfg, it); }
                                    });
                                    list.push({
                                        label: "New Window",
                                        act: function() {
                                            var e = null;
                                            try { e = DesktopEntries.byId(it.appId); } catch (ex) {}
                                            if (e && e.execute) e.execute();
                                        }
                                    });
                                }
                                if (it.wins && it.wins.length > 0) {
                                    list.push({
                                        label: "Close Window",
                                        act: function() {
                                            for (var i = 0; i < it.wins.length; i++) {
                                                if (it.wins[i] && it.wins[i].close) it.wins[i].close();
                                            }
                                        }
                                    });
                                }
                                list.push({
                                    label: "Dock Settings...",
                                    act: function() { if (dRoot.host) dRoot.host.openPrefs("dock"); }
                                });
                                return list;
                            }
                            delegate: Rectangle {
                                required property var modelData
                                width: ctxCol.width
                                height: 28
                                radius: 7
                                color: ma.containsMouse ? (dRoot.host ? dRoot.host.accent : "#0A84FF") : "transparent"
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.leftMargin: 10
                                    text: modelData.label
                                    font.pixelSize: 13
                                    color: ma.containsMouse ? "#FFFFFF" : (dockPill.isDark ? "#F2F2F7" : "#1C1C1E")
                                }
                                MouseArea {
                                    id: ma
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: {
                                        var fn = modelData.act;
                                        barWin.menuItem = null;
                                        if (fn) fn();
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
