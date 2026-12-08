// Dew SDDM Theme (Qt6 / SddmComponents 2.0) — macOS Tahoe-style Liquid Glass login screen,
// matching DewLock's profile avatar and password pill.
import QtQuick
import QtQuick.Effects
import SddmComponents 2.0

Rectangle {
    id: root
    width: 1920
    height: 1080
    color: "#090b10"

    readonly property real u: Math.max(0.85, Math.min(1.25, height / 1080))

    property string wallpaperPath: (config && config.wallpaper) ? String(config.wallpaper) : ""
    property string avatarPath: (config && config.avatar) ? String(config.avatar) : ""
    property bool use24h: !(config && String(config.use24h) === "false")
    property color accent: (config && config.accent) ? String(config.accent) : "#0A84FF"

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

    Timer { id: clockTimer; interval: 1000; running: true; repeat: true; onTriggered: root.now = new Date() }
    Timer { id: msgClearTimer; interval: 3500; onTriggered: root.message = "" }

    FontLoader { id: uiFont; source: Qt.resolvedUrl("fonts/OpenRunde-Regular.otf") }
    FontLoader { id: uiBold; source: Qt.resolvedUrl("fonts/OpenRunde-Semibold.otf") }
    readonly property string fam: uiFont.status === FontLoader.Ready ? uiFont.name : "sans-serif"
    readonly property string famBold: uiBold.status === FontLoader.Ready ? uiBold.name : fam

    // Background wallpaper + subtle ambient gradient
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

    Rectangle {
        anchors.fill: parent
        color: "#22000000"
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

    // Top-right session selector pill + dropdown menu
    Item {
        id: sessionPicker
        z: 10
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 28 * root.u
        width: sessPill.width
        height: sessPill.height

        Rectangle {
            id: sessPill
            height: 32 * root.u
            width: sessRow.implicitWidth + 24 * root.u
            radius: height / 2
            color: sessMa.containsMouse || root.sessionMenuOpen ? Qt.rgba(1, 1, 1, 0.24) : Qt.rgba(1, 1, 1, 0.14)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.26)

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
            anchors.right: sessPill.right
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

    // Center-top macOS Tahoe clock
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Math.round(parent.height * 0.12)
        spacing: 4 * root.u

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDate(root.now, "dddd, MMMM d")
            color: "#e6edf7"
            font.family: root.famBold
            font.pixelSize: 22 * root.u
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.use24h ? Qt.formatTime(root.now, "HH:mm") : Qt.formatTime(root.now, "h:mm")
            color: "#ffffff"
            font.family: root.famBold
            font.pixelSize: 96 * root.u
            font.letterSpacing: -2
        }
    }

    // Center-bottom profile + password pill (matching DewLock/LockScreen.qml)
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 78 * root.u
        spacing: 10 * root.u

        // Avatar
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 92 * root.u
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
                    font.pixelSize: 38 * root.u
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
                cursorShape: Qt.PointingHandCursor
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
            width: (passInput.text.length > 0 || passInput.activeFocus ? 236 : 210) * root.u
            height: 36 * root.u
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

            // Glass pill backdrop
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: Qt.rgba(1, 1, 1, 0.18)
                border.width: 1
                border.color: passInput.activeFocus ? Qt.rgba(1, 1, 1, 0.42) : Qt.rgba(1, 1, 1, 0.25)
                layer.enabled: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowBlur: 0.65
                    shadowOpacity: 0.35
                    shadowVerticalOffset: 4
                }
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
            delegate: Rectangle {
                required property var modelData
                height: 28 * root.u
                width: btnTxt.implicitWidth + 24 * root.u
                radius: height / 2
                color: btnMa.containsMouse ? Qt.rgba(1, 1, 1, 0.24) : Qt.rgba(1, 1, 1, 0.12)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.22)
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
