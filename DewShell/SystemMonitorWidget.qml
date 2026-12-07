// macOS Tahoe style System Monitor widget.
//   size:  "small" (1x1: CPU + bottom-left RAM) · "medium" (2x1: CPU | RAM)
//          "wide3" (3x1 row: CPU | RAM | Disk) · "tall3" (1x3 col: CPU / RAM / Disk)
//          "large" (2x2 square: CPU, RAM, Disk, Network/Uptime)
//   style: "liquid" (Liquid Glass) | "normal" (solid card)
import QtQuick
import QtQuick.Effects

Item {
    id: w

    // ── look ──
    property string style: "liquid"
    property string mode: "digital"      // "digital" | "analog"
    property string size: "small"
    property real scaleF: 1.0
    property string fam: "Open Runde"
    property real screenX: x
    property real screenY: y

    // ── data (from DewWidgets) ──
    property int cpuPct: 0
    property int cpuTemp: -1
    property int ramPct: 0
    property string ramUsed: "0G"
    property string ramTotal: "0G"
    property int diskPct: 0
    property string diskUsed: "0G"
    property string diskTotal: "0G"
    property string netDown: "0 B/s"
    property string netUp: "0 B/s"
    property string uptimeStr: "—"
    property color accent: "#0A84FF"

    // ── liquid glass inputs ──
    property bool glassReady: false
    property url shaderUrl: ""
    property url wallUrl: ""
    property string wallVideo: ""
    property bool wallPaused: false
    property real screenW: 1920
    property real screenH: 1080
    property real glassOpacity: 0.42
    property real glassBlur: 5
    property real glassLiquid: 1.0
    property real glassRim: 0.45
    property color borderTint: "#8A9AB5"
    property real glassGrain: 0.03
    property bool darkGlass: true
    property bool preview: false
    property bool editing: false

    signal glassFailed()

    readonly property bool isSmall: size === "small"
    readonly property bool isMedium: size === "medium"
    readonly property bool isTall2: size === "tall2"
    readonly property bool isWide3: size === "wide3"
    readonly property bool isTall3: size === "tall3"
    readonly property bool isLarge: size === "large"
    readonly property real s: scaleF * (isSmall ? 168 / 158 : (isMedium ? 358 / 338 : 1.0))
    readonly property real radiusPx: 28 * s
    readonly property bool glassOn: style === "liquid" && glassReady && !preview && wallUrl != ""

    width: (isSmall || isTall2 || isTall3 ? 185 : (isMedium ? 395 : (isWide3 ? 605 : 375))) * scaleF
    height: (isLarge || isTall2 ? 385 : (isTall3 ? 589 : 185)) * scaleF

    readonly property bool dark: darkGlass
    readonly property color fg: dark ? Qt.rgba(1, 1, 1, 0.96) : Qt.rgba(0, 0, 0, 0.86)
    readonly property color fgSub: dark ? Qt.rgba(1, 1, 1, 0.62) : Qt.rgba(0, 0, 0, 0.52)
    readonly property color line: dark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.10)
    readonly property color trackCol: dark ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(0, 0, 0, 0.12)
    readonly property color pillBg: dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.07)
    readonly property real tint: Math.min(0.92, dark ? 0.06 + glassOpacity * 0.5 : 0.45 + glassOpacity * 0.9)

    // ───────────────────────── background ─────────────────────────
    Rectangle {
        anchors.fill: parent
        visible: w.style === "normal" && w.glassBlur > 0
        radius: w.radiusPx
        gradient: Gradient {
            GradientStop { position: 0.0; color: w.dark ? "#3A3A3D" : "#FFFFFF" }
            GradientStop { position: 1.0; color: w.dark ? "#2A2A2D" : "#EFEFF3" }
        }
    }

    Rectangle {
        anchors.fill: parent
        visible: w.style === "liquid" && !w.glassOn && w.glassBlur > 0
        radius: w.radiusPx
        gradient: Gradient {
            GradientStop { position: 0.0; color: w.dark ? Qt.rgba(0.22, 0.22, 0.25, 0.82) : Qt.rgba(1.0, 1.0, 1.0, 0.88) }
            GradientStop { position: 1.0; color: w.dark ? Qt.rgba(0.13, 0.13, 0.15, 0.82) : Qt.rgba(0.92, 0.92, 0.95, 0.88) }
        }
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, w.dark ? 0.10 : 0.35) }
                GradientStop { position: 0.6; color: Qt.rgba(1, 1, 1, 0.0) }
            }
        }
    }

    Loader {
        id: glassLoader
        anchors.fill: parent
        active: w.glassOn
        sourceComponent: Item {
            id: gl
            property bool moving: false
            readonly property bool streaming: w.wallVideo !== "" || moving
            readonly property string capSig: [w.wallUrl, w.screenX, w.screenY, w.screenW, w.screenH, w.width, w.height, w.glassBlur, w.shaderUrl].join("|")
            onCapSigChanged: { moving = true; settle.restart(); }
            property int capStep: 0
            function recap() { capStep = 0; capTimer.restart(); }
            Timer { id: settle; interval: 450; onTriggered: { gl.moving = false; gl.recap(); } }
            Timer {
                id: capTimer
                interval: 60
                onTriggered: {
                    if (gl.capStep === 0) bsrc.scheduleUpdate(); else blurred.scheduleUpdate();
                    gl.capStep++;
                    if (gl.capStep < 2) capTimer.restart();
                }
            }
            Component.onCompleted: recap()
            readonly property real margin: 72
            readonly property real padPx: 10
            readonly property real ds: w.glassBlur >= 8 ? 0.5 : 1.0
            readonly property real bn: Math.min(1.0, w.glassBlur * 1.4 * ds / 64.0)

            Item {
                id: backdrop
                width: w.width + 2 * (gl.padPx + gl.margin)
                height: w.height + 2 * (gl.padPx + gl.margin)
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: "#2f6bff" }
                        GradientStop { position: 0.5; color: "#b44cff" }
                        GradientStop { position: 1.0; color: "#ff8a3d" }
                    }
                }
                Image {
                    x: -(w.screenX - gl.padPx - gl.margin)
                    y: -(w.screenY - gl.padPx - gl.margin)
                    width: w.screenW
                    height: w.screenH
                    source: w.wallUrl
                    onStatusChanged: if (status === Image.Ready) { gl.moving = true; settle.restart(); }
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: w.screenW
                    smooth: true
                }
                LiveWall {
                    x: -(w.screenX - gl.padPx - gl.margin)
                    y: -(w.screenY - gl.padPx - gl.margin)
                    width: w.screenW
                    height: w.screenH
                    video: w.wallVideo
                    live: w.wallVideo !== ""
                    paused: w.wallPaused
                }
            }
            ShaderEffectSource {
                id: bsrc
                sourceItem: backdrop
                hideSource: true
                live: gl.streaming
                visible: false
                textureSize: Qt.size(Math.max(1, Math.round(backdrop.width * gl.ds)),
                                     Math.max(1, Math.round(backdrop.height * gl.ds)))
            }
            MultiEffect {
                id: blurFx
                source: bsrc
                width: backdrop.width * gl.ds
                height: backdrop.height * gl.ds
                blurEnabled: w.glassBlur > 0
                blurMax: 64
                blur: gl.bn
                autoPaddingEnabled: false
                visible: false
            }
            ShaderEffectSource {
                id: blurred
                sourceItem: blurFx
                live: gl.streaming
                visible: false
            }
            ShaderEffect {
                visible: w.glassBlur > 0
                x: -gl.padPx
                y: -gl.padPx
                width: w.width + 2 * gl.padPx
                height: w.height + 2 * gl.padPx
                fragmentShader: w.shaderUrl
                onStatusChanged: if (status === ShaderEffect.Error) w.glassFailed()

                property variant src: blurred
                property vector2d itemSize: Qt.vector2d(width, height)
                property vector2d glassSize: Qt.vector2d(w.width, w.height)
                property vector2d srcSize: Qt.vector2d(backdrop.width, backdrop.height)
                property vector2d srcOffset: Qt.vector2d(gl.margin, gl.margin)
                property real pad: gl.padPx
                property real radius: w.radiusPx
                property real bezel: Math.min(Math.min(w.width, w.height) * 0.36, 26)
                property real thickness: 30 * w.glassLiquid
                property real dispersion: 0.06 * w.glassLiquid
                property real magnify: 0.08 * w.glassLiquid * Math.min(1, 90 / w.height)
                property real rim: w.glassRim
                property real grain: w.glassGrain * 0.15
                property real blurPx: 1.0
                property real tintMix: w.tint
                property real saturation: 1.25
                property real dark: w.dark ? 1 : 0
                property real debug: 0
                property real shadowAmt: 0
                property real flatInner: 1
                property real rimTint: 1
                property real ringW: 0
            }
        }
    }

    // ───────────────────────── ring gauge helper ─────────────────────────
    component RingGauge: Item {
        id: rg
        property int pct: 0
        property string label: ""
        property string sub: ""
        property color ringColor: w.accent
        property real ringSize: 78 * w.scaleF

        Column {
            anchors.centerIn: parent
            spacing: 5 * w.scaleF
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: rg.ringSize; height: rg.ringSize
                Canvas {
                    id: ringCanvas
                    anchors.fill: parent
                    antialiasing: true
                    property int val: Math.max(0, Math.min(100, rg.pct))
                    property color col: rg.ringColor
                    property color trk: w.trackCol
                    onValChanged: requestPaint()
                    onColChanged: requestPaint()
                    onTrkChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d");
                        ctx.reset();
                        var cx = width / 2, cy = height / 2;
                        var lw = Math.max(4, width * 0.10);
                        var r = Math.min(cx, cy) - lw / 2 - 1;
                        if (r <= 1) return;
                        ctx.lineCap = "round";
                        ctx.lineWidth = lw;
                        ctx.strokeStyle = trk;
                        ctx.beginPath();
                        ctx.arc(cx, cy, r, 0, 2 * Math.PI);
                        ctx.stroke();
                        if (val > 0) {
                            ctx.strokeStyle = col;
                            ctx.beginPath();
                            ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + (val / 100) * 2 * Math.PI);
                            ctx.stroke();
                        }
                    }
                }
                Text {
                    anchors.centerIn: parent
                    text: rg.pct + "%"
                    color: w.fg
                    font.family: w.fam
                    font.weight: Font.DemiBold
                    font.pixelSize: Math.round(rg.ringSize * 0.25)
                }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: rg.label
                color: w.fg
                font.family: w.fam
                font.weight: Font.DemiBold
                font.pixelSize: Math.round(12 * w.scaleF)
            }
            Text {
                visible: rg.sub !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                text: rg.sub
                color: w.fgSub
                font.family: w.fam
                font.pixelSize: Math.round(10.5 * w.scaleF)
            }
        }
    }

    // ───────────────────────── digital cell helper ─────────────────────────
    component DigitalCell: Item {
        id: dc
        property string header: ""
        property string bigValue: ""
        property string subLabel: ""
        property color valueColor: w.fg
        Column {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left; anchors.leftMargin: 16 * w.scaleF
            anchors.right: parent.right; anchors.rightMargin: 12 * w.scaleF
            spacing: 2 * w.scaleF
            Text {
                text: dc.header
                color: w.fgSub
                font.family: w.fam; font.weight: Font.DemiBold
                font.pixelSize: Math.round(10.5 * w.scaleF)
                font.letterSpacing: 0.6 * w.scaleF
            }
            Text {
                text: dc.bigValue
                color: dc.valueColor
                font.family: w.fam; font.weight: Font.DemiBold
                font.pixelSize: Math.round(34 * w.scaleF)
            }
            Text {
                visible: dc.subLabel !== ""
                text: dc.subLabel
                color: w.fgSub
                font.family: w.fam
                font.pixelSize: Math.round(11.5 * w.scaleF)
                elide: Text.ElideRight
                width: parent.width
            }
        }
    }

    readonly property bool isAnalog: mode === "analog"

    // ───────────────────────── layouts ─────────────────────────
    // 1. Small (1x1): Digital (image style) or Analog (ring gauge)
    Item {
        anchors.fill: parent
        visible: w.isSmall && !w.isAnalog

        Text {
            x: 16 * w.scaleF; y: 15 * w.scaleF
            text: "SYSTEM"
            color: w.fgSub
            font.family: w.fam; font.weight: Font.DemiBold
            font.pixelSize: Math.round(10.5 * w.scaleF)
            font.letterSpacing: 0.6 * w.scaleF
        }
        Column {
            x: 16 * w.scaleF
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: 2 * w.scaleF
            spacing: 1 * w.scaleF
            Text {
                text: w.cpuPct + "%"
                color: w.fg
                font.family: w.fam; font.weight: Font.DemiBold
                font.pixelSize: Math.round(38 * w.scaleF)
            }
            Text {
                text: "CPU Load"
                color: w.fgSub
                font.family: w.fam
                font.pixelSize: Math.round(12 * w.scaleF)
            }
        }
        Text {
            x: 16 * w.scaleF
            anchors.bottom: parent.bottom; anchors.bottomMargin: 15 * w.scaleF
            text: "RAM " + w.ramPct + "%"
            color: w.accent
            font.family: w.fam; font.weight: Font.DemiBold
            font.pixelSize: Math.round(12 * w.scaleF)
        }
    }

    Item {
        anchors.fill: parent
        visible: w.isSmall && w.isAnalog

        Text {
            x: 16 * w.scaleF; y: 13 * w.scaleF
            text: "CPU"
            color: w.fgSub
            font.family: w.fam; font.weight: Font.DemiBold
            font.pixelSize: Math.round(11 * w.scaleF)
        }
        Text {
            visible: w.cpuTemp >= 0
            anchors.right: parent.right; anchors.rightMargin: 16 * w.scaleF
            y: 13 * w.scaleF
            text: w.cpuTemp + "°C"
            color: w.fgSub
            font.family: w.fam
            font.pixelSize: Math.round(11 * w.scaleF)
        }

        Item {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -8 * w.scaleF
            width: 88 * w.scaleF; height: 88 * w.scaleF
            Canvas {
                anchors.fill: parent
                antialiasing: true
                property int val: Math.max(0, Math.min(100, w.cpuPct))
                property color col: w.accent
                property color trk: w.trackCol
                onValChanged: requestPaint()
                onColChanged: requestPaint()
                onTrkChanged: requestPaint()
                onWidthChanged: requestPaint()
                onPaint: {
                    var ctx = getContext("2d");
                    ctx.reset();
                    var cx = width / 2, cy = height / 2;
                    var lw = Math.max(4, width * 0.10);
                    var r = Math.min(cx, cy) - lw / 2 - 1;
                    if (r <= 1) return;
                    ctx.lineCap = "round";
                    ctx.lineWidth = lw;
                    ctx.strokeStyle = trk;
                    ctx.beginPath();
                    ctx.arc(cx, cy, r, 0, 2 * Math.PI);
                    ctx.stroke();
                    if (val > 0) {
                        ctx.strokeStyle = col;
                        ctx.beginPath();
                        ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + (val / 100) * 2 * Math.PI);
                        ctx.stroke();
                    }
                }
            }
            Text {
                anchors.centerIn: parent
                text: w.cpuPct + "%"
                color: w.fg
                font.family: w.fam; font.weight: Font.DemiBold
                font.pixelSize: Math.round(21 * w.scaleF)
            }
        }

        // Bottom-left RAM usage badge
        Rectangle {
            x: 12 * w.scaleF
            anchors.bottom: parent.bottom; anchors.bottomMargin: 12 * w.scaleF
            width: ramRow.implicitWidth + 14 * w.scaleF
            height: 24 * w.scaleF
            radius: 12 * w.scaleF
            color: w.pillBg
            Row {
                id: ramRow
                anchors.centerIn: parent
                spacing: 5 * w.scaleF
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 6 * w.scaleF; height: 6 * w.scaleF; radius: 3 * w.scaleF
                    color: "#30D158"
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "RAM " + w.ramPct + "%"
                    color: w.fg
                    font.family: w.fam; font.weight: Font.DemiBold
                    font.pixelSize: Math.round(11 * w.scaleF)
                }
            }
        }
    }

    // 2. Medium (2x1): CPU | RAM (2 cells only)
    Row {
        anchors.fill: parent
        visible: w.isMedium && !w.isAnalog
        DigitalCell {
            width: (parent.width - 1) / 2; height: parent.height
            header: "CPU"; bigValue: w.cpuPct + "%"
            subLabel: w.cpuTemp >= 0 ? ("CPU Load · " + w.cpuTemp + "°C") : "CPU Load"
        }
        Rectangle { width: 1; height: parent.height - 32 * w.scaleF; anchors.verticalCenter: parent.verticalCenter; color: w.line }
        DigitalCell {
            width: (parent.width - 1) / 2; height: parent.height
            header: "RAM"; bigValue: w.ramPct + "%"
            subLabel: w.ramUsed + " / " + w.ramTotal
            valueColor: w.fg
        }
    }
    Row {
        anchors.fill: parent
        visible: w.isMedium && w.isAnalog
        RingGauge {
            width: (parent.width - 1) / 2; height: parent.height
            pct: w.cpuPct; label: "CPU"
            sub: w.cpuTemp >= 0 ? (w.cpuTemp + "°C") : ""
            ringColor: w.accent; ringSize: 78 * w.scaleF
        }
        Rectangle { width: 1; height: parent.height - 32 * w.scaleF; anchors.verticalCenter: parent.verticalCenter; color: w.line }
        RingGauge {
            width: (parent.width - 1) / 2; height: parent.height
            pct: w.ramPct; label: "RAM"
            sub: w.ramUsed + " / " + w.ramTotal
            ringColor: "#30D158"; ringSize: 78 * w.scaleF
        }
    }

    // 2b. Tall2 (1x2 Column): CPU / RAM (2 cells in column)
    Column {
        anchors.fill: parent
        visible: w.isTall2 && !w.isAnalog
        DigitalCell {
            width: parent.width; height: (parent.height - 1) / 2
            header: "CPU"; bigValue: w.cpuPct + "%"
            subLabel: w.cpuTemp >= 0 ? ("CPU Load · " + w.cpuTemp + "°C") : "CPU Load"
        }
        Rectangle { height: 1; width: parent.width - 32 * w.scaleF; anchors.horizontalCenter: parent.horizontalCenter; color: w.line }
        DigitalCell {
            width: parent.width; height: (parent.height - 1) / 2
            header: "RAM"; bigValue: w.ramPct + "%"
            subLabel: w.ramUsed + " / " + w.ramTotal
        }
    }
    Column {
        anchors.fill: parent
        visible: w.isTall2 && w.isAnalog
        RingGauge {
            width: parent.width; height: (parent.height - 1) / 2
            pct: w.cpuPct; label: "CPU"
            sub: w.cpuTemp >= 0 ? (w.cpuTemp + "°C") : ""
            ringColor: w.accent; ringSize: 78 * w.scaleF
        }
        Rectangle { height: 1; width: parent.width - 32 * w.scaleF; anchors.horizontalCenter: parent.horizontalCenter; color: w.line }
        RingGauge {
            width: parent.width; height: (parent.height - 1) / 2
            pct: w.ramPct; label: "RAM"
            sub: w.ramUsed + " / " + w.ramTotal
            ringColor: "#30D158"; ringSize: 78 * w.scaleF
        }
    }

    // 3. Wide3 (3x1 Row): CPU | RAM | Disk
    Row {
        anchors.fill: parent
        visible: w.isWide3 && !w.isAnalog
        DigitalCell {
            width: (parent.width - 2) / 3; height: parent.height
            header: "CPU"; bigValue: w.cpuPct + "%"
            subLabel: w.cpuTemp >= 0 ? ("CPU Load · " + w.cpuTemp + "°C") : "CPU Load"
        }
        Rectangle { width: 1; height: parent.height - 32 * w.scaleF; anchors.verticalCenter: parent.verticalCenter; color: w.line }
        DigitalCell {
            width: (parent.width - 2) / 3; height: parent.height
            header: "RAM"; bigValue: w.ramPct + "%"
            subLabel: w.ramUsed + " / " + w.ramTotal
        }
        Rectangle { width: 1; height: parent.height - 32 * w.scaleF; anchors.verticalCenter: parent.verticalCenter; color: w.line }
        DigitalCell {
            width: (parent.width - 2) / 3; height: parent.height
            header: "DISK"; bigValue: w.diskPct + "%"
            subLabel: w.diskUsed + " / " + w.diskTotal
        }
    }
    Row {
        anchors.fill: parent
        visible: w.isWide3 && w.isAnalog
        RingGauge {
            width: (parent.width - 2) / 3; height: parent.height
            pct: w.cpuPct; label: "CPU"
            sub: w.cpuTemp >= 0 ? (w.cpuTemp + "°C") : ""
            ringColor: w.accent; ringSize: 78 * w.scaleF
        }
        Rectangle { width: 1; height: parent.height - 32 * w.scaleF; anchors.verticalCenter: parent.verticalCenter; color: w.line }
        RingGauge {
            width: (parent.width - 2) / 3; height: parent.height
            pct: w.ramPct; label: "RAM"
            sub: w.ramUsed + " / " + w.ramTotal
            ringColor: "#30D158"; ringSize: 78 * w.scaleF
        }
        Rectangle { width: 1; height: parent.height - 32 * w.scaleF; anchors.verticalCenter: parent.verticalCenter; color: w.line }
        RingGauge {
            width: (parent.width - 2) / 3; height: parent.height
            pct: w.diskPct; label: "Disk"
            sub: w.diskUsed + " / " + w.diskTotal
            ringColor: "#FF9F0A"; ringSize: 78 * w.scaleF
        }
    }

    // 4. Tall3 (1x3 Column): CPU / RAM / Disk
    Column {
        anchors.fill: parent
        visible: w.isTall3 && !w.isAnalog
        DigitalCell {
            width: parent.width; height: (parent.height - 2) / 3
            header: "CPU"; bigValue: w.cpuPct + "%"
            subLabel: w.cpuTemp >= 0 ? ("CPU Load · " + w.cpuTemp + "°C") : "CPU Load"
        }
        Rectangle { height: 1; width: parent.width - 32 * w.scaleF; anchors.horizontalCenter: parent.horizontalCenter; color: w.line }
        DigitalCell {
            width: parent.width; height: (parent.height - 2) / 3
            header: "RAM"; bigValue: w.ramPct + "%"
            subLabel: w.ramUsed + " / " + w.ramTotal
        }
        Rectangle { height: 1; width: parent.width - 32 * w.scaleF; anchors.horizontalCenter: parent.horizontalCenter; color: w.line }
        DigitalCell {
            width: parent.width; height: (parent.height - 2) / 3
            header: "DISK"; bigValue: w.diskPct + "%"
            subLabel: w.diskUsed + " / " + w.diskTotal
        }
    }
    Column {
        anchors.fill: parent
        visible: w.isTall3 && w.isAnalog
        RingGauge {
            width: parent.width; height: (parent.height - 2) / 3
            pct: w.cpuPct; label: "CPU"
            sub: w.cpuTemp >= 0 ? (w.cpuTemp + "°C") : ""
            ringColor: w.accent; ringSize: 78 * w.scaleF
        }
        Rectangle { height: 1; width: parent.width - 32 * w.scaleF; anchors.horizontalCenter: parent.horizontalCenter; color: w.line }
        RingGauge {
            width: parent.width; height: (parent.height - 2) / 3
            pct: w.ramPct; label: "RAM"
            sub: w.ramUsed + " / " + w.ramTotal
            ringColor: "#30D158"; ringSize: 78 * w.scaleF
        }
        Rectangle { height: 1; width: parent.width - 32 * w.scaleF; anchors.horizontalCenter: parent.horizontalCenter; color: w.line }
        RingGauge {
            width: parent.width; height: (parent.height - 2) / 3
            pct: w.diskPct; label: "Disk"
            sub: w.diskUsed + " / " + w.diskTotal
            ringColor: "#FF9F0A"; ringSize: 78 * w.scaleF
        }
    }

    // 5. Large (2x2 Square): CPU, RAM, Disk, Network & Uptime
    Item {
        anchors.fill: parent
        visible: w.isLarge && !w.isAnalog

        Rectangle { x: parent.width / 2; y: 18 * w.scaleF; width: 1; height: parent.height - 36 * w.scaleF; color: w.line }
        Rectangle { x: 18 * w.scaleF; y: parent.height / 2; width: parent.width - 36 * w.scaleF; height: 1; color: w.line }

        DigitalCell {
            x: 0; y: 0; width: parent.width / 2; height: parent.height / 2
            header: "CPU"; bigValue: w.cpuPct + "%"
            subLabel: w.cpuTemp >= 0 ? ("CPU Load · " + w.cpuTemp + "°C") : "CPU Load"
        }
        DigitalCell {
            x: parent.width / 2; y: 0; width: parent.width / 2; height: parent.height / 2
            header: "RAM"; bigValue: w.ramPct + "%"
            subLabel: w.ramUsed + " / " + w.ramTotal
        }
        DigitalCell {
            x: 0; y: parent.height / 2; width: parent.width / 2; height: parent.height / 2
            header: "DISK"; bigValue: w.diskPct + "%"
            subLabel: w.diskUsed + " / " + w.diskTotal
        }
        Item {
            x: parent.width / 2; y: parent.height / 2
            width: parent.width / 2; height: parent.height / 2
            Column {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left; anchors.leftMargin: 16 * w.scaleF
                anchors.right: parent.right; anchors.rightMargin: 12 * w.scaleF
                spacing: 5 * w.scaleF
                Text {
                    text: "NETWORK"
                    color: w.fgSub
                    font.family: w.fam; font.weight: Font.DemiBold
                    font.pixelSize: Math.round(10.5 * w.scaleF)
                    font.letterSpacing: 0.6 * w.scaleF
                }
                Row {
                    spacing: 5 * w.scaleF
                    Text { text: "↓"; color: "#30D158"; font.family: w.fam; font.weight: Font.Bold; font.pixelSize: Math.round(13 * w.scaleF) }
                    Text { text: w.netDown; color: w.fg; font.family: w.fam; font.weight: Font.DemiBold; font.pixelSize: Math.round(13 * w.scaleF) }
                }
                Row {
                    spacing: 5 * w.scaleF
                    Text { text: "↑"; color: w.accent; font.family: w.fam; font.weight: Font.Bold; font.pixelSize: Math.round(13 * w.scaleF) }
                    Text { text: w.netUp; color: w.fg; font.family: w.fam; font.weight: Font.DemiBold; font.pixelSize: Math.round(13 * w.scaleF) }
                }
                Text {
                    text: "Up " + w.uptimeStr
                    color: w.fgSub
                    font.family: w.fam
                    font.pixelSize: Math.round(11 * w.scaleF)
                }
            }
        }
    }

    Item {
        anchors.fill: parent
        visible: w.isLarge && w.isAnalog

        Rectangle { x: parent.width / 2; y: 18 * w.scaleF; width: 1; height: parent.height - 36 * w.scaleF; color: w.line }
        Rectangle { x: 18 * w.scaleF; y: parent.height / 2; width: parent.width - 36 * w.scaleF; height: 1; color: w.line }

        RingGauge {
            x: 0; y: 0; width: parent.width / 2; height: parent.height / 2
            pct: w.cpuPct; label: "CPU"
            sub: w.cpuTemp >= 0 ? (w.cpuTemp + "°C") : ""
            ringColor: w.accent; ringSize: 78 * w.scaleF
        }
        RingGauge {
            x: parent.width / 2; y: 0; width: parent.width / 2; height: parent.height / 2
            pct: w.ramPct; label: "RAM"
            sub: w.ramUsed + " / " + w.ramTotal
            ringColor: "#30D158"; ringSize: 78 * w.scaleF
        }
        RingGauge {
            x: 0; y: parent.height / 2; width: parent.width / 2; height: parent.height / 2
            pct: w.diskPct; label: "Disk"
            sub: w.diskUsed + " / " + w.diskTotal
            ringColor: "#FF9F0A"; ringSize: 78 * w.scaleF
        }
        // 4th cell: Network & Uptime
        Item {
            x: parent.width / 2; y: parent.height / 2
            width: parent.width / 2; height: parent.height / 2
            Column {
                anchors.centerIn: parent
                spacing: 8 * w.scaleF
                width: parent.width - 28 * w.scaleF
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Network"
                    color: w.fg
                    font.family: w.fam; font.weight: Font.DemiBold
                    font.pixelSize: Math.round(13 * w.scaleF)
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 6 * w.scaleF
                    Text { text: "↓"; color: "#30D158"; font.family: w.fam; font.weight: Font.Bold; font.pixelSize: Math.round(13 * w.scaleF) }
                    Text { text: w.netDown; color: w.fg; font.family: w.fam; font.weight: Font.DemiBold; font.pixelSize: Math.round(12.5 * w.scaleF) }
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 6 * w.scaleF
                    Text { text: "↑"; color: "#0A84FF"; font.family: w.fam; font.weight: Font.Bold; font.pixelSize: Math.round(13 * w.scaleF) }
                    Text { text: w.netUp; color: w.fg; font.family: w.fam; font.weight: Font.DemiBold; font.pixelSize: Math.round(12.5 * w.scaleF) }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Up " + w.uptimeStr
                    color: w.fgSub
                    font.family: w.fam
                    font.pixelSize: Math.round(10.5 * w.scaleF)
                }
            }
        }
    }

    // ───────────────────────── border ─────────────────────────
    CornerBorder {
        anchors.fill: parent
        visible: w.style === "liquid"
        cornerR: w.radiusPx
        dark: w.dark
        tint: w.borderTint
        amount: 1
        lineW: 0.8
    }
    Rectangle {
        anchors.fill: parent
        visible: w.style === "normal" && w.glassBlur > 0
        radius: w.radiusPx
        color: "transparent"
        border.width: 1
        border.color: w.dark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08)
    }
}
