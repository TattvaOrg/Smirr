// Dew SDDM Theme (Qt6 / SddmComponents 2.0) — macOS Tahoe-style Liquid Glass login screen.
import QtQuick
import QtQuick.Effects
import SddmComponents 2.0

Rectangle {
    id: root
    width: 1920
    height: 1080
    color: "#090b10"

    property string wallpaperPath: (config && config.wallpaper) ? String(config.wallpaper) : ""
    property string avatarPath: (config && config.avatar) ? String(config.avatar) : ""
    property bool use24h: !(config && String(config.use24h) === "false")
    property color accent: (config && config.accent) ? String(config.accent) : "#0A84FF"

    property int userIdx: Math.max(0, userModel ? userModel.lastIndex : 0)
    property int sessionIdx: pickDefaultSession()
    property string message: ""
    property bool busy: false
    property var now: new Date()

    function pickDefaultSession() {
        if (!sessionModel) return 0;
        var count = sessionModel.rowCount();
        if (sessionModel.lastIndex >= 0 && sessionModel.lastIndex < count) {
            return sessionModel.lastIndex;
        }
        for (var i = 0; i < count; i++) {
            var idx = sessionModel.index(i, 0);
            var nm = String(sessionModel.data(idx, Qt.DisplayRole) || "");
            if (/l?niri/i.test(nm)) return i;
        }
        return 0;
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
        var icon = String(userModel.data(idx, Qt.UserRole + 4) || "");
        return icon;
    }

    function currentSessionName() {
        if (!sessionModel || sessionModel.rowCount() === 0) return "Niri";
        var idx = sessionModel.index(sessionIdx, 0);
        return String(sessionModel.data(idx, Qt.DisplayRole) || "Niri");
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
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        visible: status === Image.Ready
    }

    Rectangle {
        anchors.fill: parent
        color: "#22000000"
    }

    // Top-right status + session pill
    Row {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 28
        spacing: 10

        Rectangle {
            height: 32
            width: sessLbl.implicitWidth + 28
            radius: 16
            color: "#38121622"
            border.width: 1
            border.color: "#44ffffff"
            Text {
                id: sessLbl
                anchors.centerIn: parent
                text: root.currentSessionName()
                color: "#f2f5fa"
                font.family: root.famBold
                font.pixelSize: 13
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (sessionModel && sessionModel.rowCount() > 1) {
                        root.sessionIdx = (root.sessionIdx + 1) % sessionModel.rowCount();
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
        spacing: 4

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDate(root.now, "dddd, MMMM d")
            color: "#e6edf7"
            font.family: root.famBold
            font.pixelSize: 22
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.use24h ? Qt.formatTime(root.now, "HH:mm") : Qt.formatTime(root.now, "h:mm")
            color: "#ffffff"
            font.family: root.famBold
            font.pixelSize: 96
            font.letterSpacing: -2
        }
    }

    // Center-bottom user avatar + glass password pill
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Math.round(parent.height * 0.14)
        spacing: 14

        // Avatar
        Rectangle {
            width: 82
            height: 82
            radius: 41
            anchors.horizontalCenter: parent.horizontalCenter
            color: "#40ffffff"
            border.width: 1.5
            border.color: "#66ffffff"
            clip: true

            Image {
                anchors.fill: parent
                source: root.currentUserIcon()
                fillMode: Image.PreserveAspectCrop
                visible: status === Image.Ready
            }

            Text {
                anchors.centerIn: parent
                visible: parent.children[0].status !== Image.Ready
                text: root.currentUserDisplay().charAt(0).toUpperCase()
                color: "#ffffff"
                font.family: root.famBold
                font.pixelSize: 32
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

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.currentUserDisplay()
            color: "#ffffff"
            font.family: root.famBold
            font.pixelSize: 18
        }

        // Glass password field
        Rectangle {
            id: passPill
            width: 260
            height: 40
            radius: 20
            anchors.horizontalCenter: parent.horizontalCenter
            color: "#45141824"
            border.width: 1
            border.color: passInput.activeFocus ? "#99ffffff" : "#55ffffff"

            TextInput {
                id: passInput
                anchors.fill: parent
                anchors.leftMargin: 18
                anchors.rightMargin: 42
                verticalAlignment: TextInput.AlignVCenter
                echoMode: TextInput.Password
                color: "#ffffff"
                font.family: root.fam
                font.pixelSize: 15
                focus: true
                enabled: !root.busy
                onAccepted: root.submit()

                Text {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    text: root.busy ? "Signing in..." : "Enter Password"
                    color: "#99ffffff"
                    font.family: root.fam
                    font.pixelSize: 14
                    visible: passInput.text.length === 0
                }
            }

            Rectangle {
                width: 28
                height: 28
                radius: 14
                anchors.right: parent.right
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                color: passInput.text.length > 0 ? root.accent : "#33ffffff"
                Text {
                    anchors.centerIn: parent
                    text: "→"
                    color: "#ffffff"
                    font.pixelSize: 14
                    font.bold: true
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.submit()
                }
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.message
            color: "#ff6b6b"
            font.family: root.famBold
            font.pixelSize: 13
            visible: root.message !== ""
        }
    }

    // Bottom power controls (Sleep / Restart / Shut Down)
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 28
        spacing: 22

        Repeater {
            model: [
                { label: "Sleep", act: "suspend" },
                { label: "Restart", act: "reboot" },
                { label: "Shut Down", act: "poweroff" }
            ]
            delegate: Rectangle {
                required property var modelData
                height: 30
                width: btnTxt.implicitWidth + 24
                radius: 15
                color: btnMa.containsMouse ? "#55ffffff" : "#30141824"
                border.width: 1
                border.color: "#44ffffff"
                Text {
                    id: btnTxt
                    anchors.centerIn: parent
                    text: modelData.label
                    color: "#f2f5fa"
                    font.family: root.fam
                    font.pixelSize: 12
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

    Component.onCompleted: passInput.forceActiveFocus()
}
