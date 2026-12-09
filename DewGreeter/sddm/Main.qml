// Dew SDDM Theme (Qt6 / SddmComponents 2.0) — macOS Tahoe-style Liquid Glass login screen,
// matching DewLock/LockScreen.qml and synced Lock Screen settings.
import QtQuick
import QtQuick.Effects
import SddmComponents 2.0

Rectangle {
    id: root
    width: 1920
    height: 1080
    color: "#090b10"

    readonly property real u: Math.max(0.85, Math.min(1.25, height / 1080))

    // Synced Lock Screen settings written by dew-greeter-sync to /var/lib/dew-greeter/sddm/Settings.qml
    Loader {
        id: syncedLoader
        source: "file:///var/lib/dew-greeter/sddm/Settings.qml"
        onLoaded: {
            if (item && item.language && item.language !== "auto" && item.language !== "null") {
                Qt.uiLanguage = String(item.language);
            }
        }
    }
    readonly property var synced: syncedLoader.status === Loader.Ready ? syncedLoader.item : null

    readonly property string wallpaperPath: {
        if (synced && synced.wallpaper) return String(synced.wallpaper);
        return (config && config.wallpaper) ? String(config.wallpaper) : "";
    }
    readonly property string avatarPath: {
        var cur = currentUserName();
        if (synced && synced.avatar && (!synced.user || String(synced.user) === cur))
            return String(synced.avatar);
        return (config && config.avatar) ? String(config.avatar) : "";
    }
    readonly property bool use24h: synced ? Boolean(synced.use24h) : !(config && String(config.use24h) === "false")
    readonly property color accent: (synced && synced.accent) ? String(synced.accent) : ((config && config.accent) ? String(config.accent) : "#0A84FF")
    readonly property real avatarPx: (synced && typeof synced.avatarSize === "number" && synced.avatarSize >= 40) ? synced.avatarSize : 70
    readonly property real pwWidthPx: (synced && typeof synced.passwordWidth === "number" && synced.passwordWidth >= 120) ? synced.passwordWidth : 210
    readonly property real pwRadiusPx: (synced && typeof synced.passwordRadius === "number" && synced.passwordRadius >= 0) ? synced.passwordRadius : 18
    readonly property bool showClock: synced && typeof synced.showClock === "boolean" ? synced.showClock : true
    readonly property real bottomOffsetPx: (synced && typeof synced.bottomOffset === "number" && synced.bottomOffset >= 0) ? synced.bottomOffset : 0

    property int userIdx: Math.max(0, userModel ? userModel.lastIndex : 0)
    property int sessionIdx: 0
    property int sessionTick: 0
    property bool sessionMenuOpen: false
    property string message: ""
    property bool busy: false
    property int fails: 0
    property var now: new Date()

    function syncDefaultSession() {
        sessionTick++;
        if (!sessionModel) return;
        var count = sessionModel.rowCount();
        if (count <= 0) return;
        if (sessionModel.lastIndex >= 0 && sessionModel.lastIndex < count) {
            sessionIdx = sessionModel.lastIndex;
            return;
        }
        for (var i = 0; i < count; i++) {
            var idx = sessionModel.index(i, 0);
            var nm = String(sessionModel.data(idx, Qt.DisplayRole) || "");
            if (/l?niri/i.test(nm)) {
                sessionIdx = i;
                return;
            }
        }
        sessionIdx = 0;
    }

    Connections {
        target: sessionModel
        function onRowsInserted() { root.syncDefaultSession(); }
        function onModelReset() { root.syncDefaultSession(); }
        function onDataChanged() { root.sessionTick++; }
    }

    function currentUserName() {
        if (!userModel || userModel.rowCount() === 0) return "";
        var idx = userModel.index(userIdx, 0);
        return String(userModel.data(idx, Qt.UserRole + 1) || userModel.data(idx, Qt.DisplayRole) || "");
    }

    function currentUserDisplay() {
        if (!userModel || userModel.rowCount() === 0) return "User";
        var idx = userModel.index(userIdx, 0);
        var real = String(userModel.data(idx, Qt.UserRole + 2) || "");
        var name = String(userModel.data(idx, Qt.DisplayRole) || "");
        return real !== "" ? real : (name !== "" ? name : currentUserName());
    }

    function currentUserIcon() {
        if (avatarPath !== "") return "file://" + avatarPath;
        if (!userModel || userModel.rowCount() === 0) return "";
        var idx = userModel.index(userIdx, 0);
        return String(userModel.data(idx, Qt.UserRole + 4) || "");
    }

    function currentSessionName() {
        var _t = sessionTick;
        if (!sessionModel || sessionModel.rowCount() === 0) return "Session";
        var i = Math.max(0, Math.min(sessionIdx, sessionModel.rowCount() - 1));
        var idx = sessionModel.index(i, 0);
        return String(sessionModel.data(idx, Qt.DisplayRole) || "Session");
    }

    function submit() {
        if (busy || passInput.text.length === 0) return;
        busy = true;
        message = "";
        sddm.login(currentUserName(), passInput.text, sessionIdx);
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            root.busy = false;
            passInput.text = "";
            root.fails++;
            root.message = "Incorrect password";
            msgClearTimer.restart();
            passInput.forceActiveFocus();
        }
        function onLoginSucceeded() {
            root.busy = false;
            root.message = "";
        }
    }

    Timer { id: clockTimer; interval: 1000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.now = new Date() }
    Timer { id: msgClearTimer; interval: 3500; onTriggered: root.message = "" }

    FontLoader { id: uiFont; source: Qt.resolvedUrl("fonts/OpenRunde-Regular.otf") }
    FontLoader { id: uiBold; source: Qt.resolvedUrl("fonts/OpenRunde-Semibold.otf") }
    readonly property string fam: uiFont.status === FontLoader.Ready ? uiFont.name : "Open Runde"
    readonly property string famBold: uiBold.status === FontLoader.Ready ? uiBold.name : fam

    // ── clock style (Settings -> Lock Screen -> Clock, matching DewLock/LockScreen.qml) ──
    readonly property var ckCfg: (synced && synced.clock && typeof synced.clock === "object") ? synced.clock : ({})
    readonly property string ckFont: ["rounded", "serif", "inter"].indexOf(ckCfg.f) >= 0 ? ckCfg.f : "rounded"
    readonly property bool ckFontOk: {
        var want = ckFont === "serif" ? "Noto Serif Display" : (ckFont === "inter" ? "Open Runde" : "Nunito");
        return Qt.fontFamilies().indexOf(want) >= 0;
    }
    readonly property string ckFamily: !ckFontOk ? fam
        : (ckFont === "serif" ? "Noto Serif Display" : (ckFont === "inter" ? fam : "Nunito"))
    readonly property int ckWeight: (typeof ckCfg.w === "number" && ckCfg.w >= 100 && ckCfg.w <= 1000) ? ckCfg.w : 680
    readonly property bool ckGlass: ckCfg.m !== "solid"
    readonly property real ckIntensity: typeof ckCfg.i === "number" ? Math.max(0, Math.min(1, ckCfg.i))
                                       : (ckCfg.m === "liquid" ? 0.12 : (ckCfg.m === "solid" ? 0.8 : 0.6))
    readonly property color ckTint: (typeof ckCfg.c === "string" && ckCfg.c !== "") ? ckCfg.c : "#FFFFFF"
    readonly property bool ckShortDate: ckCfg.d === "short"
    readonly property real ckBase: (ckFont === "serif" ? 168 : (ckFont === "rounded" ? 176 : 172))
                                   * (ckWeight < 330 ? 1.12 : 1.0)
    readonly property real clockPx: ckBase * u
    readonly property real clockWght: Math.max(100, Math.min(1000, ckWeight))

    // Light on glass follows the pointer
    HoverHandler { id: lightHover }
    property real lightX: -0.6
    property real lightY: -0.8
    Behavior on lightX { NumberAnimation { duration: 900; easing.type: Easing.OutCubic } }
    Behavior on lightY { NumberAnimation { duration: 900; easing.type: Easing.OutCubic } }
    Timer {
        interval: 80; repeat: true; running: lightHover.hovered && root.ckGlass
        onTriggered: {
            var c = clock.mapToItem(root, clock.width / 2, clock.height / 2);
            var dx = c.x - lightHover.point.position.x, dy = c.y - lightHover.point.position.y;
            var l = Math.sqrt(dx * dx + dy * dy) || 1;
            root.lightX = -dx / l; root.lightY = Math.min(-0.25, -dy / l);
        }
    }

    // ── scene: wallpaper + top/bottom vignette (refracted by glassTex) ──
    Item {
        id: scene
        anchors.fill: parent

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#0d1322" }
                GradientStop { position: 0.55; color: "#152036" }
                GradientStop { position: 1.0; color: "#0b0e17" }
            }
        }

        Image {
            id: wallImg
            anchors.fill: parent
            source: root.wallpaperPath !== "" ? ("file://" + root.wallpaperPath) : ""
            cache: false
            fillMode: Image.PreserveAspectCrop
            asynchronous: false
            visible: status === Image.Ready
        }

        // Top/bottom vignette so white text always reads, matching DewLock/LockScreen.qml
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.22) }
                GradientStop { position: 0.35; color: Qt.rgba(0, 0, 0, 0.0) }
                GradientStop { position: 0.72; color: Qt.rgba(0, 0, 0, 0.0) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.30) }
            }
        }
    }

    // Shared, pre-blurred copy of the scene refracted by Liquid Glass clock and pills
    ShaderEffectSource {
        id: sceneTex
        sourceItem: scene
        live: true
        visible: false
        textureSize: Qt.size(Math.max(1, Math.round(root.width / 2)), Math.max(1, Math.round(root.height / 2)))
    }
    MultiEffect {
        id: sceneBlurFx
        source: sceneTex
        width: sceneTex.textureSize.width; height: sceneTex.textureSize.height
        blurEnabled: true
        blurMax: 32
        blur: 0.35
        autoPaddingEnabled: false
        visible: false
    }
    ShaderEffectSource {
        id: glassTex
        sourceItem: sceneBlurFx
        live: true
        visible: false
        mipmap: true
        smooth: true
    }

    // Click-away overlay when session menu is open
    MouseArea {
        anchors.fill: parent
        visible: root.sessionMenuOpen
        z: 9
        onClicked: {
            root.sessionMenuOpen = false;
            passInput.forceActiveFocus();
        }
    }

    // Top-left session selector pill + dropdown menu
    Item {
        id: sessionPicker
        z: 10
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.margins: 28 * root.u
        width: sessPill.width
        height: sessPill.height

        Item {
            id: sessPill
            height: 32 * root.u
            width: sessRow.implicitWidth + 24 * root.u

            Glass {
                anchors.fill: parent
                src: glassTex; frame: root
                cornerR: height / 2; thickness: 14; tint: sessMa.containsMouse || root.sessionMenuOpen ? 0.45 : 0.30; shadowAmt: 0.35
            }

            Row {
                id: sessRow
                anchors.centerIn: parent
                spacing: 6 * root.u
                Text {
                    text: root.currentSessionName()
                    color: "#f2f5fa"
                    font.family: root.famBold
                    font.pixelSize: 13 * root.u
                }
                Text {
                    text: root.sessionMenuOpen ? "▴" : "▾"
                    color: "#d0d8e8"
                    font.family: root.fam
                    font.pixelSize: 11 * root.u
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            MouseArea {
                id: sessMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (sessionModel && sessionModel.rowCount() > 0) {
                        root.sessionMenuOpen = !root.sessionMenuOpen;
                    }
                }
            }
        }

        // Dropdown menu listing every available session
        Rectangle {
            id: sessMenu
            visible: root.sessionMenuOpen && sessionModel && sessionModel.rowCount() > 0
            anchors.top: sessPill.bottom
            anchors.topMargin: 8 * root.u
            anchors.left: sessPill.left
            width: 220 * root.u
            height: sessMenuCol.implicitHeight + 12 * root.u
            radius: 14 * root.u
            color: "#d8161a26"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.22)
            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowBlur: 0.75
                shadowOpacity: 0.45
                shadowVerticalOffset: 8
            }

            Column {
                id: sessMenuCol
                x: 6 * root.u
                y: 6 * root.u
                width: sessMenu.width - 12 * root.u
                spacing: 2 * root.u

                Repeater {
                    model: sessionModel
                    delegate: Rectangle {
                        required property int index
                        required property string name
                        width: sessMenuCol.width
                        height: 30 * root.u
                        radius: 8 * root.u
                        readonly property bool selected: index === root.sessionIdx
                        color: itemMa.containsMouse ? root.accent : (selected ? Qt.rgba(1, 1, 1, 0.12) : "transparent")

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 10 * root.u
                            anchors.rightMargin: 10 * root.u
                            spacing: 8 * root.u

                            Text {
                                width: 12 * root.u
                                anchors.verticalCenter: parent.verticalCenter
                                text: selected ? "✓" : ""
                                color: "#ffffff"
                                font.family: root.famBold
                                font.pixelSize: 12 * root.u
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: name
                                color: "#ffffff"
                                font.family: selected ? root.famBold : root.fam
                                font.pixelSize: 13 * root.u
                            }
                        }

                        MouseArea {
                            id: itemMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.sessionIdx = index;
                                root.sessionTick++;
                                root.sessionMenuOpen = false;
                                passInput.forceActiveFocus();
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Center-top Liquid Glass clock (matching DewLock/LockScreen.qml) ──
    Item {
        id: clock
        visible: root.showClock
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(0.075 * root.height)
        width: Math.max(dateTxt.implicitWidth, timeItem.width)
        height: dateTxt.implicitHeight + timeItem.y - dateTxt.height + timeItem.height

        MorphText {
            id: dateTxt
            horizontalAlignment: Text.AlignHCenter
            renderType: Text.NativeRendering
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.locale().toString(root.now, root.ckShortDate ? "ddd MMM d" : "dddd, MMMM d")
            color: Qt.rgba(1, 1, 1, 0.92)
            font.family: root.ckFont === "serif" && root.ckFontOk ? "Noto Serif Display" : root.fam
            font.pixelSize: (root.ckShortDate ? 23 : 25) * root.u
            font.weight: Font.DemiBold
            layer.enabled: true
            layer.effect: MultiEffect { shadowEnabled: true; shadowBlur: 0.6; shadowOpacity: 0.25; shadowVerticalOffset: 1 }
        }

        Item {
            id: timeItem
            anchors.top: dateTxt.bottom
            anchors.topMargin: -14 * root.u
            anchors.horizontalCenter: parent.horizontalCenter
            width: timeTxt.implicitWidth + 40
            height: timeTxt.implicitHeight
            readonly property real mp: Math.max(48 * root.u, root.clockPx * 0.5)

            MorphText {
                id: timeTxt
                anchors.centerIn: parent
                horizontalAlignment: Text.AlignHCenter
                duration: 560
                useBlur: false
                animateWidth: false
                stretch: false
                scaleIn: 1.03; scaleOut: 0.97
                text: root.use24h ? Qt.formatTime(root.now, "H:mm") : ((root.now.getHours() % 12) || 12) + Qt.formatTime(root.now, ":mm")
                color: "white"
                font.family: root.ckFamily
                font.pixelSize: root.clockPx
                font.weight: Font.Bold
                font.variableAxes: ({ "wght": root.clockWght })
                font.letterSpacing: (root.ckWeight < 330 ? 0 : -1.5) * root.u
                renderType: Text.QtRendering
                visible: false
            }
            ShaderEffectSource {
                id: timeMaskRaw
                sourceItem: timeTxt; hideSource: true; visible: false; smooth: true
                sourceRect: Qt.rect(-timeItem.mp, -timeItem.mp, timeTxt.width + 2 * timeItem.mp, timeTxt.height + 2 * timeItem.mp)
            }
            MultiEffect {
                id: timeMaskFx
                width: timeMaskRaw.sourceRect.width; height: timeMaskRaw.sourceRect.height
                source: timeMaskRaw
                blurEnabled: true; blurMax: 48; blur: timeTxt.morphBlur
                autoPaddingEnabled: false
                visible: false
            }
            ShaderEffectSource { id: timeMask; sourceItem: timeMaskFx; visible: false; smooth: true }
            MultiEffect {
                id: timeHeightFx
                width: timeMaskFx.width; height: timeMaskFx.height
                source: timeMask
                blurEnabled: true; blurMax: 16
                blur: Math.max(0.12, Math.min(0.6, root.clockPx * (root.ckWeight < 330 ? 0.02 : 0.04) / 16))
                autoPaddingEnabled: false
                visible: false
            }
            ShaderEffectSource { id: timeHeight; sourceItem: timeHeightFx; visible: false; smooth: true }
            MultiEffect {
                x: timeTxt.x - timeItem.mp; y: timeTxt.y - timeItem.mp + 8 * root.u
                width: timeMaskFx.width; height: timeMaskFx.height
                source: timeMask
                blurEnabled: true; blurMax: 64; blur: 1.0
                colorization: 1.0; colorizationColor: "black"; brightness: -1.0
                opacity: root.ckGlass ? 0.22 : 0.12
                Behavior on opacity { NumberAnimation { duration: 500 } }
            }
            ShaderEffect {
                id: timeGlass
                x: timeTxt.x - timeItem.mp; y: timeTxt.y - timeItem.mp
                width: timeMaskFx.width; height: timeMaskFx.height
                fragmentShader: Qt.resolvedUrl("glasstext.frag.qsb")
                readonly property point fp: { root.clockPx; clock.y; clock.x; timeItem.x; timeTxt.x; timeTxt.width; return timeGlass.mapToItem(root, 0, 0); }
                property variant src: glassTex
                property variant mask: timeMask
                property variant hmap: timeHeight
                property vector2d itemSize: Qt.vector2d(width, height)
                property vector2d srcSize: Qt.vector2d(root.width, root.height)
                property vector2d srcOffset: Qt.vector2d(fp.x, fp.y)
                property real mode: root.ckGlass ? 1 : 0
                property real intensity: root.ckGlass ? root.ckIntensity : 0.55 + 0.4 * root.ckIntensity
                property real refract: (6 + 4 * (1 - root.ckIntensity)) * root.u
                property real bevel: 4.5
                property color tint: root.ckTint
                property vector2d lightDir: Qt.vector2d(root.lightX, root.lightY)
                Behavior on mode { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }
                Behavior on intensity { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }
                Behavior on tint { ColorAnimation { duration: 500 } }
                onStatusChanged: if (status === ShaderEffect.Error) console.log("[dew-sddm] clock shader:", log)
            }
            // Fallback when the shader is unavailable
            Text {
                visible: timeGlass.status === ShaderEffect.Error
                anchors.fill: timeTxt
                text: timeTxt.text; font: timeTxt.font
                horizontalAlignment: Text.AlignHCenter
                color: Qt.rgba(1, 1, 1, 0.85)
            }
        }
    }

    // ── Center-bottom profile + password pill (matching DewLock/LockScreen.qml) ──
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: (78 + root.bottomOffsetPx) * root.u
        spacing: 10 * root.u

        // Avatar
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.avatarPx * root.u
            height: width
            scale: (passInput.activeFocus || passInput.text.length > 0) ? 1.0 : 0.94
            Behavior on scale { NumberAnimation { duration: 650; easing.type: Easing.OutQuint } }

            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: Qt.rgba(1, 1, 1, 0.16)
                Text {
                    anchors.centerIn: parent
                    visible: avatarImg.status !== Image.Ready
                    text: root.currentUserDisplay().charAt(0).toUpperCase()
                    color: "white"
                    font.family: root.famBold
                    font.pixelSize: Math.round(root.avatarPx * 0.43) * root.u
                    font.weight: Font.DemiBold
                }
            }

            Item {
                id: avMask
                anchors.fill: parent
                visible: false
                layer.enabled: true
                layer.smooth: true
                Rectangle { anchors.fill: parent; radius: width / 2; color: "black" }
            }

            Image {
                id: avatarImg
                anchors.fill: parent
                source: root.currentUserIcon()
                cache: false
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
                mipmap: true
                sourceSize: Qt.size(256, 256)
                layer.enabled: true
                layer.smooth: true
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: avMask
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1.0
                }
            }

            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: "transparent"
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.22)
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: (userModel && userModel.rowCount() > 1) ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                    if (userModel && userModel.rowCount() > 1) {
                        root.userIdx = (root.userIdx + 1) % userModel.rowCount();
                        passInput.forceActiveFocus();
                    }
                }
            }
        }

        // Username
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.currentUserDisplay()
            color: "white"
            font.family: root.famBold
            font.pixelSize: 15 * root.u
            font.weight: Font.DemiBold
            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowBlur: 0.5
                shadowOpacity: 0.3
                shadowVerticalOffset: 1
            }
        }

        // Password pill
        Item {
            id: pwBox
            anchors.horizontalCenter: parent.horizontalCenter
            width: (passInput.text.length > 0 || passInput.activeFocus ? root.pwWidthPx + 26 : root.pwWidthPx) * root.u
            height: 36 * root.u
            readonly property real pwRadius: Math.min(height / 2, Math.max(0, root.pwRadiusPx * root.u))
            Behavior on width { NumberAnimation { duration: 450; easing.type: Easing.OutQuint } }

            readonly property bool pressed: pwMa.pressed
            transform: [
                Translate { id: shakeT; x: 0 },
                Scale {
                    origin.x: pwBox.width / 2
                    origin.y: pwBox.height / 2
                    xScale: pwBox.pressed ? 1.045 : 1.0
                    yScale: pwBox.pressed ? 0.86 : 1.0
                    Behavior on xScale { NumberAnimation { duration: pwBox.pressed ? 140 : 420; easing.type: Easing.OutQuint } }
                    Behavior on yScale { NumberAnimation { duration: pwBox.pressed ? 140 : 420; easing.type: Easing.OutQuint } }
                }
            ]

            SequentialAnimation {
                id: shake
                NumberAnimation { target: shakeT; property: "x"; to: -16 * root.u; duration: 55; easing.type: Easing.OutQuint }
                NumberAnimation { target: shakeT; property: "x"; to: 14 * root.u; duration: 80; easing.type: Easing.InOutQuad }
                NumberAnimation { target: shakeT; property: "x"; to: -10 * root.u; duration: 75; easing.type: Easing.InOutQuad }
                NumberAnimation { target: shakeT; property: "x"; to: 7 * root.u; duration: 70; easing.type: Easing.InOutQuad }
                NumberAnimation { target: shakeT; property: "x"; to: -3 * root.u; duration: 65; easing.type: Easing.InOutQuad }
                NumberAnimation { target: shakeT; property: "x"; to: 0; duration: 90; easing.type: Easing.OutQuint }
            }
            Connections {
                target: root
                function onFailsChanged() { if (root.fails > 0) shake.restart(); }
            }

            // Liquid Glass pill backdrop (matching DewLock/LockScreen.qml)
            Glass {
                anchors.fill: parent
                src: glassTex; frame: root
                cornerR: pwBox.pwRadius; thickness: 18; tint: 0.50; shadowAmt: 0.4
            }

            // Hidden TextInput capturing keyboard input
            TextInput {
                id: passInput
                anchors.fill: parent
                opacity: 0
                echoMode: TextInput.Password
                focus: true
                enabled: !root.busy
                onAccepted: root.submit()
                onTextChanged: pwBox.syncDots()
            }

            MouseArea {
                id: pwMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.IBeamCursor
                onPressed: passInput.forceActiveFocus()
            }

            ContourGlow {
                cornerR: pwBox.pwRadius
                hovered: pwMa.containsMouse || pwBox.pressed
                boost: pwBox.pressed ? 1.6 : 1.0
                at: pwMa.containsMouse ? Qt.point(pwMa.mouseX, pwMa.mouseY) : Qt.point(pwBox.width / 2, 0)
                glowColor: "white"
            }

            // Placeholder
            Text {
                anchors.left: parent.left
                anchors.leftMargin: 16 * root.u
                anchors.verticalCenter: parent.verticalCenter
                text: "Enter Password"
                color: Qt.rgba(1, 1, 1, 0.62)
                font.family: root.fam
                font.pixelSize: 14 * root.u
                opacity: passInput.text.length === 0 ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }

            // Animated password dots matching DewLock
            ListModel { id: dotModel }
            function syncDots() {
                var want = passInput.text.length, alive = 0, i;
                for (i = 0; i < dotModel.count; i++) if (!dotModel.get(i).dying) alive++;
                while (alive < want) { dotModel.append({ dying: false }); alive++; }
                for (i = dotModel.count - 1; i >= 0 && alive > want; i--)
                    if (!dotModel.get(i).dying) { dotModel.setProperty(i, "dying", true); alive--; }
            }

            Item {
                anchors.left: parent.left
                anchors.leftMargin: 16 * root.u
                anchors.right: goBtn.left
                anchors.rightMargin: 8 * root.u
                anchors.verticalCenter: parent.verticalCenter
                height: 12 * root.u
                clip: true

                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Math.min(0, parent.width - width)
                    Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

                    Repeater {
                        model: dotModel
                        delegate: Item {
                            id: dotCell
                            required property int index
                            required property bool dying
                            readonly property real step: 12 * root.u
                            property real grow: 0
                            width: step * grow
                            height: 12 * root.u
                            Component.onCompleted: grow = 1
                            onDyingChanged: if (dying) { grow = 0; dotGone.start(); }
                            Behavior on grow { NumberAnimation { duration: dotCell.dying ? 200 : 240; easing.type: Easing.OutCubic } }
                            Rectangle {
                                x: 2.5 * root.u
                                anchors.verticalCenter: parent.verticalCenter
                                width: 7 * root.u
                                height: width
                                radius: width / 2
                                color: "white"
                                opacity: dotCell.grow
                                scale: 0.35 + 0.65 * dotCell.grow
                            }
                            Timer {
                                id: dotGone
                                interval: 230
                                onTriggered: {
                                    for (var i = dotModel.count - 1; i >= 0; i--)
                                        if (dotModel.get(i).dying) { dotModel.remove(i); break; }
                                }
                            }
                        }
                    }
                }
            }

            // Arrow / spinner on the right
            Item {
                id: goBtn
                anchors.right: parent.right
                anchors.rightMargin: 6 * root.u
                anchors.verticalCenter: parent.verticalCenter
                width: 24 * root.u
                height: width
                readonly property bool on: passInput.text.length > 0 || root.busy
                opacity: on ? 1 : 0
                scale: on ? 1 : 0.4
                Behavior on opacity { NumberAnimation { duration: 200 } }
                Behavior on scale { NumberAnimation { duration: 340; easing.type: Easing.OutQuint } }

                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: Qt.rgba(1, 1, 1, goMa.pressed ? 0.42 : 0.26)
                    visible: !root.busy
                }
                Canvas {
                    anchors.fill: parent
                    visible: !root.busy
                    onPaint: {
                        var c = getContext("2d"); c.reset();
                        var w = width;
                        c.strokeStyle = "white"; c.lineWidth = Math.max(1.6, w * 0.085); c.lineCap = "round"; c.lineJoin = "round";
                        c.beginPath(); c.moveTo(w * 0.28, w * 0.5); c.lineTo(w * 0.72, w * 0.5); c.stroke();
                        c.beginPath(); c.moveTo(w * 0.53, w * 0.31); c.lineTo(w * 0.72, w * 0.5); c.lineTo(w * 0.53, w * 0.69); c.stroke();
                    }
                    onWidthChanged: requestPaint()
                }
                Canvas {
                    anchors.fill: parent
                    visible: root.busy
                    onPaint: {
                        var c = getContext("2d"); c.reset();
                        var w = width;
                        c.strokeStyle = "white"; c.lineWidth = Math.max(1.6, w * 0.09); c.lineCap = "round";
                        c.beginPath(); c.arc(w / 2, w / 2, w * 0.36, 0, Math.PI * 1.4); c.stroke();
                    }
                    onWidthChanged: requestPaint()
                    RotationAnimator on rotation { from: 0; to: 360; duration: 800; loops: Animation.Infinite; running: root.busy }
                }
                MouseArea {
                    id: goMa
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.submit()
                }
            }
        }

        // Hint / error line
        Text {
            horizontalAlignment: Text.AlignHCenter
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.message !== "" ? root.message : "Enter your password to unlock"
            color: root.message !== "" ? Qt.rgba(1, 0.78, 0.76, 0.95) : Qt.rgba(1, 1, 1, 0.55)
            font.family: root.fam
            font.pixelSize: 12 * root.u
        }
    }

    // Bottom power controls (Sleep / Restart / Shut Down)
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 24 * root.u
        spacing: 22 * root.u

        Repeater {
            model: [
                { label: "Sleep", act: "suspend" },
                { label: "Restart", act: "reboot" },
                { label: "Shut Down", act: "poweroff" }
            ]
            delegate: Item {
                required property var modelData
                height: 28 * root.u
                width: btnTxt.implicitWidth + 24 * root.u

                Glass {
                    anchors.fill: parent
                    src: glassTex; frame: root
                    cornerR: height / 2; thickness: 12; tint: btnMa.containsMouse ? 0.45 : 0.28; shadowAmt: 0.3
                }

                Text {
                    id: btnTxt
                    anchors.centerIn: parent
                    text: modelData.label
                    color: "#f2f5fa"
                    font.family: root.fam
                    font.pixelSize: 12 * root.u
                }
                MouseArea {
                    id: btnMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (modelData.act === "suspend") sddm.suspend();
                        else if (modelData.act === "reboot") sddm.reboot();
                        else if (modelData.act === "poweroff") sddm.powerOff();
                    }
                }
            }
        }
    }

    Component.onCompleted: {
        syncDefaultSession();
        passInput.forceActiveFocus();
    }
}
