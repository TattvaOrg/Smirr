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
    property int toplevelRev: 0

    Connections {
        target: ToplevelManager.toplevels
        function onValuesChanged() { dRoot.toplevelRev++; }
    }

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
        if (!host || !host.settingsReady || !host.drizzleReady || !host.dockEnabled) return [];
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

    function buildBarItems(barCfg) {
        if (!host || !barCfg) return [];
        var _ = (host.rev || 0) + dRoot.configRev + dRoot.toplevelRev;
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
        var hasShellWin = false;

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
                    var own = (host.isShellApp && host.isShellApp(aw.appId)) || String(aw.tl.title || "") === "dew Settings";
                    if (own) hasShellWin = true;
                    items.push({
                        kind: "win",
                        key: own ? "dew-settings" : aw.key,
                        appId: own ? "dew-settings" : aw.appId,
                        name: aw.tl.title || (own ? "dew Settings" : (e2 ? e2.name : aw.appId)),
                        icon: own ? host.logoPath : (e2 ? e2.icon : aw.appId),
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
                    var ownU = (host.isShellApp && host.isShellApp(firstId)) || String(uwins[0].title || "") === "dew Settings";
                    if (ownU) hasShellWin = true;
                    items.push({
                        kind: "app",
                        key: ownU ? "dew-settings" : uk,
                        appId: ownU ? "dew-settings" : firstId,
                        name: ownU ? (uwins[0].title || "dew Settings") : (ue ? ue.name : firstId),
                        icon: ownU ? host.logoPath : (ue ? ue.icon : firstId),
                        pinned: false,
                        toplevel: uwins[0],
                        wins: uwins,
                        count: uwins.length,
                        active: uwins.some(function(x) { return !!x.activated; })
                    });
                }
            }
        }

        // 3. Ensure dew Settings appears as a proper app with its logo when open
        if (host.prefsOpen && !hasShellWin && filter !== "pinned-only") {
            items.push({
                kind: "app",
                key: "dew-settings",
                appId: "dew-settings",
                name: "dew Settings",
                icon: host.logoPath,
                pinned: false,
                toplevel: null,
                wins: [],
                count: 1,
                active: true,
                isDewSettings: true
            });
        }

        // 4. Minimized windows (Dew's Genie minimize)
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

        return items;
    }

    function cycleGroupWindow(item, delta) {
        if (!item || !item.wins || item.wins.length === 0) return;
        var wins = item.wins;
        if (wins.length === 1) {
            if (wins[0] && wins[0].activate) wins[0].activate();
            return;
        }
        var cur = -1;
        for (var i = 0; i < wins.length; i++) {
            if (wins[i] && wins[i].activated) { cur = i; break; }
        }
        var nextIdx = cur < 0 ? 0 : ((cur + delta + wins.length) % wins.length);
        if (wins[nextIdx] && wins[nextIdx].activate) wins[nextIdx].activate();
    }

    function launchOrFocus(item) {
        if (!item || !host) return;
        if (item.isDewSettings) {
            if (host.openPrefs) host.openPrefs("dock");
            return;
        }
        if (item.kind === "minimized") {
            if (host.restoreMinimized) host.restoreMinimized(item.minIndex);
            else if (item.toplevel && item.toplevel.activate) item.toplevel.activate();
            return;
        }
        if (item.wins && item.wins.length > 0) {
            cycleGroupWindow(item, 1);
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
            readonly property real marginPx: barCfg.bottom_margin !== undefined ? barCfg.bottom_margin : 4
            readonly property real magScale: (barCfg.magnification_enabled && dRoot.allowAnimations) ? (barCfg.magnification_scale || 1.55) : 1.0
            readonly property real magRad: barCfg.magnification_radius || 88
            readonly property real animMult: dRoot.allowAnimations ? (1.0 / Math.max(0.25, barCfg.animation_speed || 1.0)) : 0.0
            readonly property real dockThickness: iconSz + 18
            readonly property real surfaceBreadth: Math.round(iconSz * magScale + marginPx + 190)

            implicitWidth: isVert ? surfaceBreadth : (screen ? screen.width : 1920)
            implicitHeight: isVert ? (screen ? screen.height : 1080) : surfaceBreadth
            color: "transparent"

            exclusionMode: barCfg.visibility === "always-show" ? ExclusionMode.Normal : ExclusionMode.Ignore
            exclusiveZone: barCfg.visibility === "always-show" ? (dockThickness + marginPx) : 0

            WlrLayershell.namespace: "dewdock"
            WlrLayershell.layer: WlrLayer.Top

            property bool pointerHovering: false
            property bool edgeHot: false
            property var menuItem: null
            property var previewItem: null
            property real previewAnchorCoord: 0
            property bool previewHovered: false
            property int hoveredIdx: -1
            Timer {
                id: previewHideTimer
                interval: 220
                onTriggered: {
                    if (!barWin.previewHovered && !dockHover.hovered) {
                        barWin.previewItem = null;
                        barWin.hoveredIdx = -1;
                    }
                }
            }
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
                var _ = dRoot.toplevelRev + (dRoot.host ? dRoot.host.rev : 0);
                if (barCfg.visibility !== "smart-hide") return false;
                var sName = barWin.screen ? barWin.screen.name : "";
                if (dRoot.host && dRoot.host.busyMonitors && sName !== "") {
                    return !!dRoot.host.busyMonitors[sName];
                }
                var tls = ToplevelManager.toplevels ? ToplevelManager.toplevels.values : [];
                return tls.length > 0;
            }

            readonly property bool tucked: {
                if (menuItem !== null || previewItem !== null) return false;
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
            Timer {
                id: edgeHotTimeout
                interval: 450
                onTriggered: {
                    if (!dockHover.hovered && !barWin.previewHovered && barWin.menuItem === null) {
                        barWin.edgeHot = false;
                    }
                }
            }

            mask: Region { item: maskProxy }

            Item {
                id: maskProxy
                readonly property bool hasPreview: previewPopup.visible
                readonly property real minX: hasPreview ? Math.min(dockPill.x - 16, previewPopup.x - 8) : (dockPill.x - 16)
                readonly property real minY: hasPreview ? Math.min(dockPill.y - 16, previewPopup.y - 8) : (dockPill.y - 16)
                readonly property real maxX: hasPreview ? Math.max(dockPill.x + dockPill.width + 16, previewPopup.x + previewPopup.width + 8) : (dockPill.x + dockPill.width + 16)
                readonly property real maxY: hasPreview ? Math.max(dockPill.y + dockPill.height + 16, previewPopup.y + previewPopup.height + 8) : (dockPill.y + dockPill.height + 16)
                x: barWin.tucked ? (barWin.isRight ? barWin.width - 4 : 0) : (menuOverlay.visible ? 0 : minX)
                y: barWin.tucked ? (barWin.isBottom ? barWin.height - 4 : 0) : (menuOverlay.visible ? 0 : minY)
                width: barWin.tucked ? (barWin.isVert ? 4 : barWin.width) : (menuOverlay.visible ? barWin.width : Math.max(1, maxX - minX))
                height: barWin.tucked ? (barWin.isVert ? barWin.height : 4) : (menuOverlay.visible ? barWin.height : Math.max(1, maxY - minY))
            }

            MouseArea {
                anchors.fill: maskProxy
                enabled: barWin.tucked
                hoverEnabled: true
                onEntered: {
                    untuckDelay.stop();
                    barWin.edgeHot = true;
                    edgeHotTimeout.restart();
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

                readonly property bool isTransparent: barCfg.theme === "transparent"
                readonly property bool useGlass: !isTransparent && barCfg.theme === "glass" && dRoot.allowGpuGlass && dRoot.host && dRoot.host.glassState === "ready"
                readonly property bool isDark: dRoot.host ? dRoot.host.dockDark : true
                readonly property real cornerR: dRoot.host ? Math.min(dRoot.host.cornerRadius, Math.min(width, height) / 2) : 18

                // Blur / Fallback background (hidden in Transparent mode)
                Rectangle {
                    anchors.fill: parent
                    visible: !dockPill.isTransparent && !dockPill.useGlass
                    radius: dockPill.cornerR
                    color: dockPill.isDark
                        ? Qt.rgba(0.11, 0.11, 0.13, dRoot.host ? Math.max(0.55, dRoot.host.glassOpacity) : 0.72)
                        : Qt.rgba(0.96, 0.96, 0.98, dRoot.host ? Math.max(0.60, dRoot.host.glassOpacity) : 0.75)
                    border.width: 1
                    border.color: dockPill.isDark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(0, 0, 0, 0.12)
                }

                // DewShell's native GLSL Liquid Glass (dockglass.frag / liquidglass.frag)
                // Keep active even when tucked so the shader & wallpaper texture stay warm (no black flash on reveal)
                Loader {
                    id: glassBgLoader
                    anchors.fill: parent
                    active: dockPill.useGlass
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
                                    asynchronous: false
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
                                        live: !barWin.tucked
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
                            live: !barWin.tucked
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
                            live: !barWin.tucked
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
                            readonly property real glassStr: barCfg.liquid_glass_strength !== undefined ? barCfg.liquid_glass_strength : 1.0
                            property real thickness: 30 * (dRoot.host ? dRoot.host.glassLiquid : 1.0) * glassStr
                            property real dispersion: 0.06 * (dRoot.host ? dRoot.host.glassLiquid : 1.0) * glassStr
                            property real magnify: 0.08 * (dRoot.host ? dRoot.host.glassLiquid : 1.0) * glassStr
                            property real rim: (dRoot.host ? dRoot.host.glassRim : 1.0) * 0.22 * glassStr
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
                            edgeHotTimeout.stop();
                            barWin.pointerHovering = true;
                            barWin.edgeHot = true;
                        } else {
                            barWin.pointerHovering = false;
                            barWin.hoveredIdx = -1;
                            untuckDelay.restart();
                            if (barWin.previewItem !== null) previewHideTimer.restart();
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
                            width: barWin.isVert ? baseSz : Math.round(baseSz * magFactor)
                            height: barWin.isVert ? Math.round(baseSz * magFactor) : baseSz

                            // macOS launch bounce + settle bounce (from DewDock)
                            property real lift: 0
                            readonly property bool wantBounce: barCfg.bounce_enabled && dRoot.allowAnimations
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
                                width: Math.max(1, Math.round(iconSlot.baseSz * iconSlot.magFactor))
                                height: width
                                // Explicit x/y (never dynamic anchors) so position switches never stretch or glitch
                                x: barWin.isLeft ? 0 : (barWin.isRight ? (parent.width - width) : Math.round((parent.width - width) / 2))
                                y: barWin.isTop ? 0 : (barWin.isBottom ? (parent.height - height) : Math.round((parent.height - height) / 2))
                                transform: Translate {
                                    x: barWin.isLeft ? iconSlot.lift : (barWin.isRight ? -iconSlot.lift : 0)
                                    y: barWin.isTop ? iconSlot.lift : (barWin.isBottom ? -iconSlot.lift : 0)
                                }

                                // 1. Regular App / Window / Minimized icon (fixed high-res sourceSize prevents white boxes/blur)
                                Image {
                                    id: rawIcon
                                    anchors.fill: parent
                                    source: (dRoot.host && iconSlot.modelData.icon) ? dRoot.host.iconSrc(iconSlot.modelData.icon) : ""
                                    sourceSize: dRoot.allowHighRes ? Qt.size(256, 256) : Qt.size(64, 64)
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    mipmap: dRoot.allowHighRes
                                    asynchronous: false
                                }

                                ShaderEffectSource {
                                    id: iconTex
                                    sourceItem: rawIcon
                                    hideSource: barCfg.glass_icon_mode === "inverse" && dRoot.allowGpuGlass
                                    live: true
                                    visible: false
                                }

                                // 2. Drizzle Inverse Glass Icon via glassicon.frag.qsb
                                ShaderEffect {
                                    anchors.fill: parent
                                    visible: barCfg.glass_icon_mode === "inverse" && dRoot.allowGpuGlass && rawIcon.status === Image.Ready
                                    fragmentShader: dRoot.glassIconUrl
                                    property variant source: iconTex
                                    property vector2d itemSize: Qt.vector2d(width, height)
                                    property real glassMode: 2.0
                                    property real darkMode: dockPill.isDark ? 1.0 : 0.0
                                }

                                // Window count badge
                                Rectangle {
                                    visible: barCfg.window_grouping === "badge" && iconSlot.modelData.count > 1
                                    width: Math.max(15, Math.round(scaledWrap.width * 0.32))
                                    height: width
                                    radius: width / 2
                                    x: scaledWrap.width - width + 2
                                    y: -2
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

                                // Running indicator dot (explicit x/y & orientation so switching edges never draws a line)
                                Rectangle {
                                    visible: iconSlot.modelData.count > 0
                                    width: barWin.isVert ? 4 : (iconSlot.modelData.active ? 8 : 4)
                                    height: barWin.isVert ? (iconSlot.modelData.active ? 8 : 4) : 4
                                    radius: 2
                                    x: barWin.isLeft ? -7 : (barWin.isRight ? (scaledWrap.width + 3) : Math.round((scaledWrap.width - width) / 2))
                                    y: barWin.isTop ? -7 : (barWin.isBottom ? (scaledWrap.height + 3) : Math.round((scaledWrap.height - height) / 2))
                                    color: iconSlot.modelData.active ? (dRoot.host ? dRoot.host.accent : "#0A84FF") : (dockPill.isDark ? "#EBEBF5" : "#3A3A3C")
                                }

                                // Hover tooltip (explicit x/y, hidden when multi-window preview strip is active)
                                Rectangle {
                                    visible: dRoot.allowTooltips && barWin.hoveredIdx === iconSlot.index && barWin.menuItem === null && !(barCfg.window_grouping === "badge" && iconSlot.modelData.count > 1)
                                    width: tipLbl.implicitWidth + 16
                                    height: 24
                                    radius: 8
                                    color: dockPill.isDark ? Qt.rgba(0.12, 0.12, 0.14, 0.90) : Qt.rgba(0.98, 0.98, 1.0, 0.92)
                                    border.width: 1
                                    border.color: dockPill.isDark ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(0, 0, 0, 0.12)
                                    x: barWin.isLeft ? (scaledWrap.width + 10) : (barWin.isRight ? (-width - 10) : Math.round((scaledWrap.width - width) / 2))
                                    y: barWin.isTop ? (scaledWrap.height + 10) : (barWin.isBottom ? (-height - 10) : Math.round((scaledWrap.height - height) / 2))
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
                                    onEntered: {
                                        barWin.hoveredIdx = iconSlot.index;
                                        previewHideTimer.stop();
                                        if (barCfg.window_grouping === "badge" && iconSlot.modelData.wins && iconSlot.modelData.wins.length > 1) {
                                            barWin.previewItem = iconSlot.modelData;
                                            barWin.previewAnchorCoord = barWin.isVert
                                                ? (dockPill.y + itemsGrid.y + iconSlot.y + iconSlot.height / 2)
                                                : (dockPill.x + itemsGrid.x + iconSlot.x + iconSlot.width / 2);
                                        } else {
                                            barWin.previewItem = null;
                                        }
                                    }
                                    onExited: {
                                        if (barWin.hoveredIdx === iconSlot.index) barWin.hoveredIdx = -1;
                                        if (barWin.previewItem !== null) previewHideTimer.restart();
                                    }
                                    onWheel: wheel => {
                                        if (iconSlot.modelData.wins && iconSlot.modelData.wins.length > 1) {
                                            var step = wheel.angleDelta.y > 0 ? -1 : 1;
                                            dRoot.cycleGroupWindow(iconSlot.modelData, step);
                                            wheel.accepted = true;
                                        }
                                    }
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
                                            barWin.previewItem = null;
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

            // Multi-window hover preview strip (Badge mode with 2+ windows)
            Rectangle {
                id: previewPopup
                visible: barWin.previewItem !== null && barWin.menuItem === null && barWin.previewItem.wins && barWin.previewItem.wins.length > 1
                width: previewRow.implicitWidth + 16
                height: previewRow.implicitHeight + 16
                radius: 14
                color: dockPill.isDark ? Qt.rgba(0.11, 0.11, 0.13, 0.92) : Qt.rgba(0.97, 0.97, 0.99, 0.94)
                border.width: 1
                border.color: dockPill.isDark ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(0, 0, 0, 0.12)

                x: {
                    if (barWin.isLeft) return dockPill.x + dockPill.width + 10;
                    if (barWin.isRight) return dockPill.x - width - 10;
                    return Math.max(12, Math.min(barWin.width - width - 12, Math.round(barWin.previewAnchorCoord - width / 2)));
                }
                y: {
                    if (barWin.isTop) return dockPill.y + dockPill.height + 10;
                    if (barWin.isBottom) return Math.max(6, dockPill.y - height - 10);
                    return Math.max(12, Math.min(barWin.height - height - 12, Math.round(barWin.previewAnchorCoord - height / 2)));
                }

                HoverHandler {
                    onHoveredChanged: {
                        barWin.previewHovered = hovered;
                        if (hovered) {
                            previewHideTimer.stop();
                            untuckDelay.stop();
                        } else {
                            previewHideTimer.restart();
                        }
                    }
                }

                Grid {
                    id: previewRow
                    anchors.centerIn: parent
                    columns: barWin.isVert ? 1 : 999
                    spacing: 8

                    Repeater {
                        model: (barWin.previewItem && barWin.previewItem.wins) ? barWin.previewItem.wins : []
                        delegate: Rectangle {
                            id: pCard
                            required property var modelData
                            width: 148
                            height: 106
                            radius: 10
                            color: dockPill.isDark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(0, 0, 0, 0.05)
                            border.width: (modelData && modelData.activated) ? 2 : 1
                            border.color: (modelData && modelData.activated)
                                ? (dRoot.host ? dRoot.host.accent : "#0A84FF")
                                : (pCardMa.containsMouse ? (dockPill.isDark ? Qt.rgba(1, 1, 1, 0.35) : Qt.rgba(0, 0, 0, 0.25)) : "transparent")

                            Text {
                                id: pTitle
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: closeBtn.left
                                anchors.topMargin: 6
                                anchors.leftMargin: 8
                                anchors.rightMargin: 4
                                elide: Text.ElideRight
                                text: (pCard.modelData && pCard.modelData.title) ? pCard.modelData.title : (barWin.previewItem ? barWin.previewItem.name : "")
                                font.pixelSize: 11
                                font.bold: !!(pCard.modelData && pCard.modelData.activated)
                                color: dockPill.isDark ? "#F2F2F7" : "#1C1C1E"
                            }

                            Item {
                                anchors.top: pTitle.bottom
                                anchors.bottom: parent.bottom
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.margins: 6
                                clip: true

                                ScreencopyView {
                                    id: pThumb
                                    anchors.fill: parent
                                    visible: !!(dRoot.host && dRoot.host.windowCapture && captureSource !== null)
                                    captureSource: (dRoot.host && dRoot.host.windowCapture && pCard.modelData) ? pCard.modelData : null
                                    live: previewPopup.visible
                                }

                                Image {
                                    anchors.centerIn: parent
                                    width: 36; height: 36
                                    visible: !pThumb.visible
                                    source: (dRoot.host && barWin.previewItem && barWin.previewItem.icon) ? dRoot.host.iconSrc(barWin.previewItem.icon) : ""
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                }
                            }

                            MouseArea {
                                id: pCardMa
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: {
                                    var tl = pCard.modelData;
                                    barWin.previewItem = null;
                                    if (tl && tl.activate) tl.activate();
                                }
                            }

                            Rectangle {
                                id: closeBtn
                                width: 18; height: 18; radius: 9
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.topMargin: 4
                                anchors.rightMargin: 4
                                visible: pCardMa.containsMouse || closeMa.containsMouse
                                color: closeMa.containsMouse ? "#FF453A" : (dockPill.isDark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(0, 0, 0, 0.14))
                                Text {
                                    anchors.centerIn: parent
                                    text: "×"
                                    font.pixelSize: 12
                                    font.bold: true
                                    color: closeMa.containsMouse ? "#FFFFFF" : (dockPill.isDark ? "#FFFFFF" : "#1C1C1E")
                                }
                                MouseArea {
                                    id: closeMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: {
                                        if (pCard.modelData && pCard.modelData.close) pCard.modelData.close();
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
                                if (it.wins && it.wins.length > 1) {
                                    for (var w = 0; w < it.wins.length; w++) {
                                        (function(tl) {
                                            var prefix = (tl && tl.activated) ? "• " : "  ";
                                            var wt = (tl && tl.title) ? tl.title : it.name;
                                            if (wt.length > 26) wt = wt.slice(0, 25) + "…";
                                            list.push({
                                                label: prefix + wt,
                                                act: function() { if (tl && tl.activate) tl.activate(); }
                                            });
                                        })(it.wins[w]);
                                    }
                                }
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
