 // macOS Clock widget for the desktop widget layer.
 // styles: "light" | "dark" | "liquid"
 // sizes: Small 168x168 · Medium 358x168 · Large 358x354

import QtQuick
import QtQuick.Effects
import "Fonts.js" as Fonts

Item {
    id: w

    property string style: "light"       // "light" | "dark" | "liquid"
    property string mode: "digital"      // "digital" | "analog"
    property string size: "small"
    property real scaleF: 1.0
    property string fam: "Open Runde"
    property string boldFam: "Open Runde Semibold"
    property real screenX: x
    property real screenY: y
    property bool preview: false
    property string previewTime: "9:41"
    property bool editing: false

    // City label (Cupertino is "CUP" on the Mac): small, bold, grey, a fifth of the way down.
    // Riyadh = RIY, Dubai = DXB, London = LON, New York = NYC.
    property string cityCode: "RIY"
    property var customCities: []
    property var tzOffsets: ({})
    signal configureRequested()

    // Liquid Glass inputs shared with Weather / Calendar.
    property bool glassReady: false
    property url shaderUrl: ""
    property url wallUrl: ""
    property string wallVideo: ""        // animated wallpaper to play behind the glass ("" = none / real-time glass off)
    property bool wallPaused: false      // desktop covered / Game Mode: keep the decoder idle
    property real screenW: 1920
    property real screenH: 1080
    property real glassOpacity: 0.42
    property real glassBlur: 5
    property real glassLiquid: 1.0
    property real glassRim: 0.45
    property color borderTint: "#8A9AB5"      // Control Center border colour
    property real glassGrain: 0.03
    property bool darkGlass: true

    signal glassFailed()

    readonly property bool isSmall: size === "small"
    readonly property bool isMedium: size === "medium"
    readonly property bool isLarge: size === "large"
    readonly property bool isAnalog: mode === "analog"

    // content scale: follows the real size of the widget, so it still fits if the host stretches it
    readonly property real u: Math.min(width, height) / 158
    readonly property real s: u
    // same corner radius as the Weather / Calendar widgets
    readonly property real radiusPx: 28 * scaleF * (isSmall ? 168 / 158 : (isMedium ? 358 / 338 : 1))

    readonly property bool dark:
        style === "dark" || (style === "liquid" && darkGlass)

    readonly property bool glassOn:
        style === "liquid" && glassReady && !preview && wallUrl != ""

    readonly property real tint:
        Math.min(0.92,
                 dark ? 0.06 + glassOpacity * 0.5
                      : 0.45 + glassOpacity * 0.9)

    width: (isSmall ? 158 : 358) * scaleF
           * (isSmall ? 168 / 158 : (isMedium ? 358 / 338 : 1.0))

    height: (isLarge ? 354 : 168) * scaleF

    property var now: new Date()

    // Update often enough that the second ticks glide smoothly.
    Timer {
        interval: 33
        repeat: true
        running: !w.preview
        onTriggered: w.now = new Date()
    }

    readonly property string liveTime: {
        var hour = w.now.getHours() % 12
        if (hour === 0)
            hour = 12

        return hour + ":" + ("0" + w.now.getMinutes()).slice(-2)
    }

    readonly property string displayTime:
        preview ? previewTime : liveTime

    // seconds into the minute (fractional); the Settings preview freezes the dial half way round, like the macOS picture
    readonly property real secs:
        preview ? 30.4 : w.now.getSeconds() + w.now.getMilliseconds() / 1000

    // Light face.
    Rectangle {
        anchors.fill: parent
        visible: w.style === "light" && w.glassBlur > 0
        radius: w.radiusPx

        gradient: Gradient {
            GradientStop { position: 0.0; color: "#E9EAEB" }
            GradientStop { position: 0.55; color: "#DFE0E2" }
            GradientStop { position: 1.0; color: "#D6D7DA" }
        }
    }

    // Dark face.
    Rectangle {
        anchors.fill: parent
        visible: w.style === "dark" && w.glassBlur > 0
        radius: w.radiusPx

        gradient: Gradient {
            GradientStop { position: 0.0; color: "#38393D" }
            GradientStop { position: 0.55; color: "#303135" }
            GradientStop { position: 1.0; color: "#242529" }
        }
    }

    // Liquid style fallback and Settings preview.
    Rectangle {
        anchors.fill: parent
        visible: w.style === "liquid" && !w.glassOn && w.glassBlur > 0
        radius: w.radiusPx

        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: w.dark
                    ? Qt.rgba(0.22, 0.22, 0.25, 0.82)
                    : Qt.rgba(1.0, 1.0, 1.0, 0.88)
            }
            GradientStop {
                position: 1.0
                color: w.dark
                    ? Qt.rgba(0.13, 0.13, 0.15, 0.82)
                    : Qt.rgba(0.92, 0.92, 0.95, 0.88)
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: parent.radius

            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: Qt.rgba(1, 1, 1, w.dark ? 0.10 : 0.35)
                }
                GradientStop {
                    position: 0.6
                    color: Qt.rgba(1, 1, 1, 0.0)
                }
            }
        }
    }

    // Live wallpaper backdrop and refraction shader.
    Loader {
        anchors.fill: parent
        active: w.glassOn

        sourceComponent: Item {
            id: gl
            // ── render once, then rest (saves GPU and RAM) ──
            // The wallpaper -> blur textures are captured when something changed (wallpaper, size, position, blur) and then left alone.
            // They only stream while an animated wallpaper plays inside the glass, or for a moment while the widget is moved / resized.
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
                    // two stages, in order: the wallpaper capture first, then the blur that reads it
                    if (gl.capStep === 0) bsrc.scheduleUpdate(); else blurred.scheduleUpdate();
                    gl.capStep++;
                    if (gl.capStep < 2) capTimer.restart();
                }
            }
            Component.onCompleted: recap()

            readonly property real margin: 72
            readonly property real padPx: 10
            readonly property real ds: w.glassBlur >= 8 ? 0.5 : 1.0
            readonly property real bn:
                Math.min(1.0, w.glassBlur * 1.4 * ds / 64.0)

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

                textureSize: Qt.size(
                    Math.max(1, Math.round(backdrop.width * gl.ds)),
                    Math.max(1, Math.round(backdrop.height * gl.ds))
                )
            }

            MultiEffect {
                id: blurFx
                source: bsrc
                width: backdrop.width * gl.ds
                height: backdrop.height * gl.ds
                blurEnabled: true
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

                onStatusChanged: {
                    if (status === ShaderEffect.Error)
                        w.glassFailed()
                }

                property variant src: blurred
                property vector2d itemSize: Qt.vector2d(width, height)
                property vector2d glassSize: Qt.vector2d(w.width, w.height)
                property vector2d srcSize:
                    Qt.vector2d(backdrop.width, backdrop.height)
                property vector2d srcOffset:
                    Qt.vector2d(gl.margin, gl.margin)

                property real pad: gl.padPx
                property real radius: w.radiusPx
                property real bezel:
                    Math.min(Math.min(w.width, w.height) * 0.36, 26)
                property real thickness: 30 * w.glassLiquid
                property real dispersion: 0.06 * w.glassLiquid
                property real magnify:
                    0.08 * w.glassLiquid * Math.min(1, 90 / w.height)
                property real rim: w.glassRim
                property real grain: w.glassGrain * 0.15
                property real blurPx: 1.0
                property real tintMix: w.tint
                property real saturation: 1.25
                property real dark: w.dark ? 1 : 0
                property real debug: 0
                property real shadowAmt: 0           // no drop shadow
                property real flatInner: 1           // no darker inner edge (needs the rebuilt liquidglass shader)
                property real rimTint: 1
                property real ringW: 0
            }
        }
    }

    // Control Center border (all styles)
    CornerBorder {
        z: 2
        anchors.fill: parent
        cornerR: w.radiusPx
        dark: w.dark
        tint: w.borderTint
        lineW: 0.8
    }

    // ── dial ticks (Digital mode) ──
    // 60 ticks, one every 6 degrees starting at 12 o'clock. Each sits where its ray from the centre meets a rounded rectangle
    // inset from the widget's edge, and points at the centre (that is how the macOS face looks, also in the corners).
    readonly property real tickLen: 5.6 * u
    readonly property var tickGeo: {
        var W = w.width, H = w.height, inset = 9 * w.u, L = w.tickLen;
        var hw = W / 2 - inset, hh = H / 2 - inset;
        var cr = Math.max(4 * w.u, w.radiusPx - inset);
        var cx = hw - cr, cy = hh - cr, out = [];
        for (var i = 0; i < 60; i++) {
            var th = i * Math.PI / 30, dx = Math.sin(th), dy = -Math.cos(th);
            var ax = Math.abs(dx), ay = Math.abs(dy);
            var t = Math.min(ax > 1e-9 ? hw / ax : 1e9, ay > 1e-9 ? hh / ay : 1e9);
            var px = ax * t, py = ay * t;
            if (px > cx && py > cy) {            // inside a rounded corner: meet the corner circle instead
                var b = ax * cx + ay * cy, c = cx * cx + cy * cy - cr * cr;
                t = b + Math.sqrt(Math.max(0, b * b - c));
                px = ax * t; py = ay * t;
            }
            var ex = dx < 0 ? -px : px, ey = dy < 0 ? -py : py;      // outer end of the tick, relative to the centre
            out.push({ x: W / 2 + ex - dx * L / 2, y: H / 2 + ey - dy * L / 2, a: Math.atan2(dx, -dy) * 180 / Math.PI });
        }
        return out;
    }

    Repeater {
        model: (!w.isAnalog && w.isSmall) ? 60 : 0

        delegate: Rectangle {
            required property int index

            readonly property var tick: w.tickGeo[index]

            // The seconds that already passed this minute form a dark trail that gets stronger towards the current second;
            // the ticks still to come are faint. frac = how much of this tick's second has elapsed (smooth sweep).
            readonly property real frac: Math.max(0, Math.min(1, w.secs - index))
            readonly property real past: 0.40 + 0.58 * Math.min(1, index / Math.max(1, w.secs))
            readonly property real ahead: 0.12 + 0.28 * Math.max(0, Math.min(1, (index - w.secs) / Math.max(1, 60 - w.secs)))

            width: 1.7 * w.u
            height: w.tickLen
            x: tick.x - width / 2
            y: tick.y - height / 2
            radius: width / 2
            rotation: tick.a
            color: w.dark ? "white" : "#0C0D0F"
            opacity: (w.dark ? 0.9 : 1.0) * (ahead + (past - ahead) * frac)
        }
    }

    // City label (Cupertino is "CUP" on the Mac): small, bold, grey, a fifth of the way down.
    Text {
        id: cityLabel
        visible: !w.isAnalog && w.isSmall

        anchors.horizontalCenter: parent.horizontalCenter
        y: 0.20 * w.height - height / 2
        height: 17 * w.u

        text: w.cityCode

        color: w.dark
            ? Qt.rgba(1, 1, 1, 0.55)
            : Qt.rgba(0, 0, 0, 0.46)

        font.family: Fonts.forWeight(Font.Bold, w.fam)
        font.pixelSize: 11.5 * w.u
        font.weight: Font.Bold
        font.letterSpacing: 0.4 * w.u

        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }

    // The time: Open Runde Semibold, drawn smooth (no synthetic outline, no hinting) and stretched slightly taller than wide,
    // like the Mac Clock widget. 12-hour, no leading zero; longer times like 12:45 shrink to stay inside the ticks.
    Text {
        id: clockText
        visible: !w.isAnalog && w.isSmall

        readonly property real xs: 0.94       // horizontal squeeze
        readonly property real ys: 1.14       // vertical stretch

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -1 * w.u

        width: (w.width - 56 * w.u) / xs      // layout width before the squeeze
        height: 64 * w.u * 1.25

        text: w.displayTime

        color: w.dark ? "#FFFFFF" : "#0C0D0F"
        opacity: 0.96

        font.family: w.boldFam
        font.pixelSize: 64 * w.u
        font.letterSpacing: -2.2 * w.u
        font.features: { "tnum": 1, "ss01": 0 }   // tabular figures: the digits don't jitter as the minutes change

        renderType: Text.QtRendering
        antialiasing: true

        transform: Scale {
            origin.x: clockText.width / 2
            origin.y: clockText.height / 2
            xScale: clockText.xs
            yScale: clockText.ys
        }

        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter

        fontSizeMode: Text.Fit
        minimumPixelSize: 10
    }

    // ── Digital World Clock (2x1 and 2x2): 4 cities instead of stretching one clock ──
    component DigitalWorldCell: Item {
        id: dwc
        property string cityName: ""
        property string timeStr: ""
        property string dayLbl: ""
        property string offLbl: ""
        property bool compact: true
        Column {
            anchors.centerIn: parent
            spacing: (dwc.compact ? 3 : 5) * w.scaleF
            width: parent.width - 12 * w.scaleF
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: dwc.cityName
                color: w.dark ? Qt.rgba(1, 1, 1, 0.72) : Qt.rgba(0, 0, 0, 0.62)
                font.family: w.fam; font.weight: Font.DemiBold
                font.pixelSize: Math.round((dwc.compact ? 11.5 : 13.5) * w.scaleF)
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: dwc.timeStr
                color: w.dark ? "#FFFFFF" : "#0C0D0F"
                font.family: w.boldFam; font.weight: Font.DemiBold
                font.pixelSize: Math.round((dwc.compact ? 23 : 36) * w.scaleF)
                font.features: { "tnum": 1, "ss01": 0 }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: dwc.dayLbl + " · " + dwc.offLbl
                color: w.dark ? Qt.rgba(1, 1, 1, 0.50) : Qt.rgba(0, 0, 0, 0.45)
                font.family: w.fam
                font.pixelSize: Math.round((dwc.compact ? 9.5 : 11) * w.scaleF)
                elide: Text.ElideRight
            }
        }
    }

    Row {
        anchors.fill: parent
        anchors.leftMargin: 8 * w.scaleF
        anchors.rightMargin: 8 * w.scaleF
        visible: !w.isAnalog && w.isMedium
        Repeater {
            model: w.worldCities
            delegate: Item {
                required property var modelData
                required property int index
                readonly property var tp: w.tzParts(modelData.tz)
                width: parent.width / Math.max(1, w.worldCities.length); height: parent.height
                Rectangle {
                    visible: index > 0
                    x: 0; y: 24 * w.scaleF; width: 1; height: parent.height - 48 * w.scaleF
                    color: w.dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.09)
                }
                DigitalWorldCell {
                    anchors.fill: parent
                    compact: true
                    cityName: modelData.name
                    timeStr: tp.str
                    dayLbl: tp.dayLbl
                    offLbl: tp.offLbl
                }
            }
        }
    }

    Item {
        id: digLargeBox
        anchors.fill: parent
        visible: !w.isAnalog && w.isLarge
        readonly property int n: w.worldCities.length
        Rectangle {
            visible: digLargeBox.n >= 3
            x: parent.width / 2; y: 18 * w.scaleF; width: 1
            height: digLargeBox.n === 3 ? (parent.height / 2 - 18 * w.scaleF) : (parent.height - 36 * w.scaleF)
            color: w.dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.09)
        }
        Rectangle {
            visible: digLargeBox.n >= 2
            x: 18 * w.scaleF; y: parent.height / 2; width: parent.width - 36 * w.scaleF; height: 1
            color: w.dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.09)
        }
        Item {
            anchors.fill: parent
            anchors.margins: 8 * w.scaleF
            Repeater {
                model: w.worldCities
                delegate: DigitalWorldCell {
                    required property var modelData
                    required property int index
                    readonly property var tp: w.tzParts(modelData.tz)
                    readonly property int cnt: digLargeBox.n
                    x: (cnt <= 2 || (cnt === 3 && index === 2)) ? 0 : ((index % 2) * parent.width / 2)
                    y: cnt === 1 ? 0 : (cnt === 2 ? (index * parent.height / 2) : (Math.floor(index / 2) * parent.height / 2))
                    width: (cnt <= 2 || (cnt === 3 && index === 2)) ? parent.width : (parent.width / 2)
                    height: cnt === 1 ? parent.height : (parent.height / 2)
                    compact: false
                    cityName: modelData.name
                    timeStr: tp.str
                    dayLbl: tp.dayLbl
                    offLbl: tp.offLbl
                }
            }
        }
    }

    readonly property var fallbackTzOff: ({
        "Pacific/Honolulu": -600, "America/Anchorage": -540, "America/Los_Angeles": -480, "America/Vancouver": -480,
        "America/Denver": -420, "America/Chicago": -360, "America/Mexico_City": -360, "America/New_York": -300,
        "America/Toronto": -300, "America/Sao_Paulo": -180, "America/Argentina/Buenos_Aires": -180,
        "Europe/London": 0, "Europe/Dublin": 0, "Europe/Lisbon": 0, "Africa/Lagos": 60,
        "Europe/Paris": 60, "Europe/Berlin": 60, "Europe/Madrid": 60, "Europe/Rome": 60,
        "Europe/Amsterdam": 60, "Europe/Vienna": 60, "Europe/Zurich": 60, "Europe/Stockholm": 60,
        "Africa/Cairo": 120, "Africa/Johannesburg": 120, "Europe/Athens": 120,
        "Europe/Moscow": 180, "Europe/Istanbul": 180, "Asia/Riyadh": 180, "Asia/Qatar": 180,
        "Asia/Kuwait": 180, "Africa/Nairobi": 180, "Asia/Tehran": 210, "Asia/Dubai": 240,
        "Asia/Karachi": 300, "Asia/Kolkata": 330, "Asia/Bangkok": 420, "Asia/Jakarta": 420,
        "Asia/Shanghai": 480, "Asia/Hong_Kong": 480, "Asia/Singapore": 480, "Asia/Manila": 480,
        "Asia/Tokyo": 540, "Asia/Seoul": 540, "Australia/Sydney": 660, "Pacific/Auckland": 780
    })

    // ── Analog & World Clock mode (matches the macOS World Clock widget) ──
    function tzParts(tz) {
        var localOff = -w.now.getTimezoneOffset();
        var off = (w.tzOffsets && w.tzOffsets[tz] !== undefined) ? w.tzOffsets[tz]
                : (fallbackTzOff[tz] !== undefined ? fallbackTzOff[tz] : localOff);
        var c = new Date(w.now.getTime() + (off - localOff) * 60000);
        var h = c.getHours(), m = c.getMinutes(), s = c.getSeconds();
        var dd = Math.round((new Date(c.getFullYear(), c.getMonth(), c.getDate()) - new Date(w.now.getFullYear(), w.now.getMonth(), w.now.getDate())) / 86400000);
        var dayLbl = dd > 0 ? "Tomorrow" : (dd < 0 ? "Yesterday" : "Today");
        var diffMin = off - localOff;
        var sign = diffMin >= 0 ? "+" : "-";
        var absM = Math.abs(diffMin), dh = Math.floor(absM / 60), dm = absM % 60;
        var offLbl = diffMin === 0 ? "0HRS" : (dm === 0 ? (sign + dh + (dh === 1 ? "HR" : "HRS")) : (sign + dh + ":" + ("0" + dm).slice(-2)));
        return { h: h, m: m, s: s, isDay: h >= 6 && h < 18, dayLbl: dayLbl, offLbl: offLbl,
                 str: ("0" + h).slice(-2) + ":" + ("0" + m).slice(-2) };
    }

    readonly property var defaultWorldCities: [
        { name: "Cupertino", code: "CUP", tz: "America/Los_Angeles" },
        { name: "Tokyo",     code: "TOK", tz: "Asia/Tokyo" },
        { name: "Sydney",    code: "SYD", tz: "Australia/Sydney" },
        { name: "Paris",     code: "PAR", tz: "Europe/Paris" }
    ]
    readonly property var worldCities: {
        if (!customCities || customCities.length === 0) return defaultWorldCities;
        var out = [];
        for (var i = 0; i < Math.min(4, customCities.length); i++) {
            var c = customCities[i];
            if (!c || !c.name || !c.tz) continue;
            out.push({ name: c.name, code: c.name.replace(/\s+/g, "").slice(0, 3).toUpperCase(), tz: c.tz });
        }
        return out.length > 0 ? out : defaultWorldCities;
    }

    component AnalogDial: Item {
        id: ad
        property int hours: 10
        property int minutes: 10
        property real seconds: 30
        property bool dayDial: true
        property bool showTicks: false
        property string innerCode: ""
        property string cityName: ""
        property string subLine1: ""
        property string subLine2: ""
        property real dialSize: 64 * w.scaleF

        Column {
            anchors.centerIn: parent
            spacing: 4 * w.scaleF

            Canvas {
                id: dialCanvas
                anchors.horizontalCenter: parent.horizontalCenter
                width: ad.dialSize; height: ad.dialSize
                antialiasing: true
                property int hh: ad.hours
                property int mm: ad.minutes
                property real ss: ad.seconds
                property bool isDay: ad.dayDial
                property bool ticks: ad.showTicks
                property string codeTxt: ad.innerCode
                onHhChanged: requestPaint()
                onMmChanged: requestPaint()
                onSsChanged: requestPaint()
                onIsDayChanged: requestPaint()
                onTicksChanged: requestPaint()
                onCodeTxtChanged: requestPaint()
                onWidthChanged: requestPaint()
                onPaint: {
                    var ctx = getContext("2d");
                    ctx.reset();
                    var cx = width / 2, cy = height / 2;
                    var r = Math.min(cx, cy) - 1;
                    if (r <= 4) return;

                    // Day (white) vs Night (charcoal) dial face matching macOS Clock widget
                    ctx.fillStyle = isDay ? "#F7F7FA" : "#2C2C2E";
                    ctx.beginPath();
                    ctx.arc(cx, cy, r, 0, 2 * Math.PI);
                    ctx.fill();

                    ctx.strokeStyle = isDay ? "rgba(0, 0, 0, 0.12)" : "rgba(255, 255, 255, 0.14)";
                    ctx.lineWidth = Math.max(1, r * 0.02);
                    ctx.stroke();

                    // Optional 60 minute ticks for the large 1x1 analog dial
                    if (ticks) {
                        for (var i = 0; i < 60; i++) {
                            var ta = i * 6 * Math.PI / 180 - Math.PI / 2;
                            var isHr = (i % 5 === 0);
                            var rOut = r * 0.94;
                            var rIn = isHr ? r * 0.85 : r * 0.89;
                            ctx.strokeStyle = isDay
                                ? (isHr ? "rgba(28, 28, 30, 0.72)" : "rgba(28, 28, 30, 0.30)")
                                : (isHr ? "rgba(255, 255, 255, 0.78)" : "rgba(255, 255, 255, 0.32)");
                            ctx.lineWidth = Math.max(1, isHr ? r * 0.026 : r * 0.015);
                            ctx.lineCap = "round";
                            ctx.beginPath();
                            ctx.moveTo(cx + Math.cos(ta) * rIn, cy + Math.sin(ta) * rIn);
                            ctx.lineTo(cx + Math.cos(ta) * rOut, cy + Math.sin(ta) * rOut);
                            ctx.stroke();
                        }
                    }

                    // Hour numerals 1..12
                    var fgCol = isDay ? "#1C1C1E" : "#F5F5F7";
                    ctx.fillStyle = fgCol;
                    ctx.textAlign = "center";
                    ctx.textBaseline = "middle";
                    var fpx = Math.max(6, Math.round(r * (ticks ? 0.185 : 0.22)));
                    ctx.font = "600 " + fpx + "px \"" + w.fam + "\"";
                    var nr = r * (ticks ? 0.70 : 0.75);
                    for (var n = 1; n <= 12; n++) {
                        var ang = (n * 30 - 90) * Math.PI / 180;
                        ctx.fillText(String(n), cx + Math.cos(ang) * nr, cy + Math.sin(ang) * nr);
                    }

                    // Inner city code (e.g. TOK, CUP, SYD, PAR)
                    if (codeTxt !== "") {
                        ctx.fillStyle = isDay ? "rgba(28, 28, 30, 0.48)" : "rgba(255, 255, 255, 0.48)";
                        ctx.font = "700 " + Math.max(6, Math.round(r * 0.145)) + "px \"" + w.fam + "\"";
                        ctx.fillText(codeTxt, cx, cy - r * 0.30);
                    }

                    // Apple-style two-part hour hand (thin stem + rounded paddle)
                    var ha = ((hh % 12) + mm / 60) * 30 * Math.PI / 180 - Math.PI / 2;
                    ctx.strokeStyle = fgCol;
                    ctx.lineCap = "round";
                    ctx.lineWidth = Math.max(1.2, r * 0.032);
                    ctx.beginPath();
                    ctx.moveTo(cx, cy);
                    ctx.lineTo(cx + Math.cos(ha) * (r * 0.22), cy + Math.sin(ha) * (r * 0.22));
                    ctx.stroke();
                    ctx.lineWidth = Math.max(2.0, r * 0.088);
                    ctx.beginPath();
                    ctx.moveTo(cx + Math.cos(ha) * (r * 0.18), cy + Math.sin(ha) * (r * 0.18));
                    ctx.lineTo(cx + Math.cos(ha) * (r * 0.52), cy + Math.sin(ha) * (r * 0.52));
                    ctx.stroke();

                    // Apple-style two-part minute hand (thin stem + rounded paddle)
                    var ma = (mm + ss / 60) * 6 * Math.PI / 180 - Math.PI / 2;
                    ctx.lineWidth = Math.max(1.2, r * 0.030);
                    ctx.beginPath();
                    ctx.moveTo(cx, cy);
                    ctx.lineTo(cx + Math.cos(ma) * (r * 0.22), cy + Math.sin(ma) * (r * 0.22));
                    ctx.stroke();
                    ctx.lineWidth = Math.max(1.8, r * 0.068);
                    ctx.beginPath();
                    ctx.moveTo(cx + Math.cos(ma) * (r * 0.18), cy + Math.sin(ma) * (r * 0.18));
                    ctx.lineTo(cx + Math.cos(ma) * (r * (ticks ? 0.78 : 0.80)), cy + Math.sin(ma) * (r * (ticks ? 0.78 : 0.80)));
                    ctx.stroke();

                    // Second hand (orange needle with counterweight tail)
                    var sa = ss * 6 * Math.PI / 180 - Math.PI / 2;
                    ctx.strokeStyle = "#FF9500";
                    ctx.lineCap = "round";
                    ctx.lineWidth = Math.max(1.0, r * 0.028);
                    ctx.beginPath();
                    ctx.moveTo(cx - Math.cos(sa) * (r * 0.20), cy - Math.sin(sa) * (r * 0.20));
                    ctx.lineTo(cx + Math.cos(sa) * (r * (ticks ? 0.88 : 0.86)), cy + Math.sin(sa) * (r * (ticks ? 0.88 : 0.86)));
                    ctx.stroke();

                    // Hollow orange center pin (outer orange ring + inner dot)
                    ctx.fillStyle = "#FF9500";
                    ctx.beginPath();
                    ctx.arc(cx, cy, Math.max(2.0, r * 0.068), 0, 2 * Math.PI);
                    ctx.fill();
                    ctx.fillStyle = isDay ? "#F7F7FA" : "#2C2C2E";
                    ctx.beginPath();
                    ctx.arc(cx, cy, Math.max(1.0, r * 0.032), 0, 2 * Math.PI);
                    ctx.fill();
                }
            }

            Text {
                visible: ad.cityName !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                text: ad.cityName
                color: w.dark ? "#FFFFFF" : "#0C0D0F"
                font.family: w.fam; font.weight: Font.DemiBold
                font.pixelSize: Math.round(12.5 * w.scaleF)
            }
            Text {
                visible: ad.subLine1 !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                text: ad.subLine1
                color: w.dark ? Qt.rgba(1, 1, 1, 0.56) : Qt.rgba(0, 0, 0, 0.50)
                font.family: w.fam
                font.pixelSize: Math.round(11 * w.scaleF)
            }
            Text {
                visible: ad.subLine2 !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                text: ad.subLine2
                color: w.dark ? Qt.rgba(1, 1, 1, 0.56) : Qt.rgba(0, 0, 0, 0.50)
                font.family: w.fam
                font.pixelSize: Math.round(11 * w.scaleF)
            }
        }
    }

    // Small Analog (1x1): Current local clock
    AnalogDial {
        anchors.fill: parent
        visible: w.isAnalog && w.isSmall
        dialSize: 148 * w.scaleF
        hours: w.now.getHours()
        minutes: w.now.getMinutes()
        seconds: w.secs
        dayDial: w.now.getHours() >= 6 && w.now.getHours() < 18
        showTicks: true
        innerCode: w.cityCode
    }

    // Medium Analog (2x1): World Clock row (4 cities, matching the macOS World Clock widget)
    Row {
        anchors.fill: parent
        anchors.leftMargin: 10 * w.scaleF
        anchors.rightMargin: 10 * w.scaleF
        visible: w.isAnalog && w.isMedium
        Repeater {
            model: w.worldCities
            delegate: AnalogDial {
                required property var modelData
                readonly property var tp: w.tzParts(modelData.tz)
                width: parent.width / Math.max(1, w.worldCities.length)
                height: parent.height
                dialSize: Math.min(78, 300 / Math.max(1, w.worldCities.length)) * w.scaleF
                hours: tp.h
                minutes: tp.m
                seconds: w.secs
                dayDial: tp.isDay
                cityName: modelData.name
                subLine1: tp.dayLbl
                subLine2: tp.offLbl
            }
        }
    }

    // Large Analog (2x2): World Clock adaptive grid (1, 2, 3, or 4 cities)
    Item {
        id: anaLargeBox
        anchors.fill: parent
        anchors.margins: 14 * w.scaleF
        visible: w.isAnalog && w.isLarge
        readonly property int n: w.worldCities.length
        Repeater {
            model: w.worldCities
            delegate: AnalogDial {
                required property var modelData
                required property int index
                readonly property var tp: w.tzParts(modelData.tz)
                readonly property int cnt: anaLargeBox.n
                x: (cnt <= 2 || (cnt === 3 && index === 2)) ? 0 : ((index % 2) * parent.width / 2)
                y: cnt === 1 ? 0 : (cnt === 2 ? (index * parent.height / 2) : (Math.floor(index / 2) * parent.height / 2))
                width: (cnt <= 2 || (cnt === 3 && index === 2)) ? parent.width : (parent.width / 2)
                height: cnt === 1 ? parent.height : (parent.height / 2)
                dialSize: (cnt === 1 ? 220 : 144) * w.scaleF
                hours: tp.h
                minutes: tp.m
                seconds: w.secs
                dayDial: tp.isDay
                innerCode: modelData.code
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        visible: !w.editing && !w.preview
        cursorShape: Qt.PointingHandCursor
        onClicked: w.configureRequested()
    }
}
