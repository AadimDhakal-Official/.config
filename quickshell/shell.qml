import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Networking
import Quickshell.Services.UPower
import Quickshell.Services.Pipewire
import Quickshell.Bluetooth

ShellRoot {
    id: root

    // Theme: set accent to "#eeeeee" for pure monochrome
    readonly property color accent: "#3dff8b"
    readonly property color black: "#080a09"
    readonly property color surface: "#111512"
    readonly property color white: "#e8eee9"
    readonly property color grey: "#728078"
    readonly property color border: "#202a24"

    property date now: new Date()
    property int calendarMonth: new Date().getMonth()
    property int calendarYear: new Date().getFullYear()

    // Which dropdown is open ("", "network", "calendar", "quick", "settings") and on which monitor
    property string openPanel: ""
    property var openScreen: null
    property string confirmAction: ""     // power button waiting for a second click

    property string wifiPassword: ""
    property string networkMessage: ""
    property var selectedNetwork: null   // waiting for a password
    property var pendingNetwork: null    // connection in progress

    property var wifiDevice: {
        var devices = Networking.devices.values
        for (var i = 0; i < devices.length; i++) {
            if (devices[i].type === DeviceType.Wifi)
                return devices[i]
        }
        return null
    }

    // needed so the volume of the default output can be read and changed
    PwObjectTracker { objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource] }

    property string settingsPage: "HOME"

    // brightness, cpu and memory, refreshed while the quick settings or control center is open
    property int brightness: 50
    property int cpuUsage: 0
    property int ramUsage: 0
    property int diskUsage: 0
    property string uptimeText: "--"
    property int statLine: 0

    Timer {
        interval: 3000
        repeat: true
        triggeredOnStart: true
        running: root.openPanel === "quick" ||
                 (root.openPanel === "settings" &&
                  (root.settingsPage === "HOME" || root.settingsPage === "DISPLAY"))
        onTriggered: {
            if (!statsProc.running) statsProc.running = true
            if (!brightProc.running) brightProc.running = true
        }
    }

    Process {
        id: statsProc
        command: ["sh", "-c", "top -bn2 -d0.5 | grep '^%Cpu' | tail -1 | sed -E 's/.*[ ,]([0-9.,]+) id.*/\\1/' | awk '{print int(100-$1)}'; free | awk '/Mem:/ {print int($3/$2*100)}'; df / | awk 'NR==2 {print int($5)}'; uptime -p | sed 's/^up //'"]
        onRunningChanged: if (running) root.statLine = 0
        stdout: SplitParser {
            onRead: line => {
                if (root.statLine === 3) {
                    root.uptimeText = line.trim()
                    root.statLine += 1
                    return
                }
                var v = parseInt(line)
                if (isNaN(v)) return
                if (root.statLine === 0) root.cpuUsage = v
                else if (root.statLine === 1) root.ramUsage = v
                else root.diskUsage = v
                root.statLine += 1
            }
        }
    }

    Process {
        id: brightProc
        command: ["brightnessctl", "-m"]
        stdout: SplitParser {
            onRead: line => {
                var v = parseInt(line.split(",")[3])
                if (!isNaN(v)) root.brightness = v
            }
        }
    }

    // changes are sent once you stop dragging
    property int pendingBrightness: 50
    Timer {
        id: brightTimer
        interval: 120
        onTriggered: Quickshell.execDetached(["brightnessctl", "set", root.pendingBrightness + "%"])
    }

    function setBrightness(value) {
        var pct = Math.max(1, Math.round(value * 100))   // never fully black
        root.brightness = pct
        root.pendingBrightness = pct
        brightTimer.restart()
    }

    function setVolume(value) {
        var sink = Pipewire.defaultAudioSink
        if (sink && sink.audio)
            sink.audio.volume = value
    }

    // clipboard history (needs cliphist and wl-clipboard)
    Process { command: ["wl-paste", "--type", "text", "--watch", "cliphist", "store"]; running: true }
    Process { command: ["wl-paste", "--type", "image", "--watch", "cliphist", "store"]; running: true }

    property var clipItems: []

    Process {
        command: ["sh", "-c", "cliphist list | head -n 14"]
        running: root.openPanel === "settings" && root.settingsPage === "CLIPBOARD"
        onRunningChanged: if (running) root.clipItems = []
        stdout: SplitParser {
            onRead: line => {
                var t = line.indexOf("\t")
                if (t < 0) return
                root.clipItems = root.clipItems.concat([{ id: line.substring(0, t), text: line.substring(t + 1) }])
            }
        }
    }

    // lets a keybind open the control center:  qs ipc call controlcenter toggle
    IpcHandler {
        target: "controlcenter"
        function toggle(): void { root.togglePanel("settings", Quickshell.screens[0]) }
    }

    // terminal used to run updates (needs "-e"; kitty, alacritty and foot all work)
    property string terminal: "kitty"

    // number of waiting updates, checked each time the UPDATE page opens
    property string pacmanUpdates: "..."
    property string aurUpdates: "..."
    property int updateLine: 0

    Process {
        command: ["sh", "-c", "checkupdates 2>/dev/null | wc -l; yay -Qua 2>/dev/null | wc -l"]
        running: root.openPanel === "settings" && root.settingsPage === "UPDATE"
        onRunningChanged: if (running) { root.updateLine = 0; root.pacmanUpdates = "..."; root.aurUpdates = "..." }
        stdout: SplitParser {
            onRead: line => {
                if (root.updateLine === 0) root.pacmanUpdates = line.trim()
                else root.aurUpdates = line.trim()
                root.updateLine += 1
            }
        }
    }

    // saves into ~/Pictures/Screenshots, copies to the clipboard and shows a notification
    function takeScreenshot(area) {
        root.openPanel = ""
        var grab = area ? 'r=$(slurp) || exit 0; grim -g "$r" "$f"' : 'grim "$f"'
        Quickshell.execDetached(["sh", "-c",
            'd="$HOME/Pictures/Screenshots"; mkdir -p "$d"; ' +
            'f="$d/screenshot_$(date +%Y-%m-%d_%H-%M-%S).png"; sleep 0.5; ' +
            grab + ' && { command -v wl-copy >/dev/null && wl-copy < "$f"; ' +
            'notify-send "Screenshot saved" "$f"; }'])
    }

    function runUpdate(command) {
        root.openPanel = ""
        Quickshell.execDetached([root.terminal, "-e", "bash", "-c",
            command + "; echo; read -p 'Finished. Press Enter to close.' _"])
    }

    // live Do Not Disturb state from swaync
    property bool dnd: false

    Process {
        command: ["swaync-client", "--subscribe"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                try { root.dnd = JSON.parse(line).dnd === true }
                catch (e) {}
            }
        }
    }


    function changeVolume(amount) {
        var sink = Pipewire.defaultAudioSink
        if (sink && sink.audio)
            sink.audio.volume = Math.max(0, Math.min(1, sink.audio.volume + amount))
    }

    // ---------- panels ----------

    function togglePanel(name, screen) {
        var same = openPanel === name && openScreen === screen
        openPanel = ""
        if (same)
            return

        cancelPassword()
        networkMessage = ""
        confirmAction = ""
        if (name === "calendar")
            showToday()

        openScreen = screen
        openPanel = name
    }

    // Called when the compositor closes a popup (click outside)
    function dismissed(name, screen) {
        if (openPanel === name && openScreen === screen)
            openPanel = ""
    }

    onOpenPanelChanged: {
        if (wifiDevice)
            wifiDevice.scannerEnabled = openPanel === "network"
    }

    // ---------- calendar ----------

    function showToday() {
        calendarMonth = now.getMonth()
        calendarYear = now.getFullYear()
    }

    function changeMonth(amount) {
        var d = new Date(calendarYear, calendarMonth + amount, 1)
        calendarMonth = d.getMonth()
        calendarYear = d.getFullYear()
    }

    function daysInMonth() {
        return new Date(calendarYear, calendarMonth + 1, 0).getDate()
    }

    function firstDay() {
        return new Date(calendarYear, calendarMonth, 1).getDay()
    }

    function isToday(day) {
        return day === now.getDate() &&
               calendarMonth === now.getMonth() &&
               calendarYear === now.getFullYear()
    }

    // ---------- network ----------

    function connectedName() {
        var devices = Networking.devices.values

        for (var i = 0; i < devices.length; i++) {
            var networks = devices[i].networks.values

            for (var j = 0; j < networks.length; j++) {
                if (networks[j].connected)
                    return networks[j].name
            }
        }

        return "OFFLINE"
    }

    function needsPsk(net) {
        return net.security === WifiSecurityType.WpaPsk ||
               net.security === WifiSecurityType.Wpa2Psk ||
               net.security === WifiSecurityType.Sae
    }

    function cancelPassword() {
        selectedNetwork = null
        wifiPassword = ""
    }

    function selectNetwork(net) {
        if (net.connected || net.stateChanging)
            return

        cancelPassword()

        if (net.known ||
            net.security === WifiSecurityType.Open ||
            net.security === WifiSecurityType.Owe) {
            pendingNetwork = net
            networkMessage = "CONNECTING..."
            net.connect()
        } else if (needsPsk(net)) {
            selectedNetwork = net
            networkMessage = "ENTER PASSWORD"
        } else {
            networkMessage = "UNSUPPORTED SECURITY, USE NMTUI"
        }
    }

    function connectWithPassword() {
        if (!selectedNetwork)
            return

        if (wifiPassword.length < 8) {
            networkMessage = "PASSWORD TOO SHORT"
            return
        }

        pendingNetwork = selectedNetwork
        networkMessage = "CONNECTING..."
        pendingNetwork.connectWithPsk(wifiPassword)
        cancelPassword()
    }

    Connections {
        target: root.pendingNetwork

        function onConnectedChanged() {
            if (root.pendingNetwork.connected) {
                root.networkMessage = ""
                root.pendingNetwork = null
            }
        }

        function onConnectionFailed(reason) {
            var net = root.pendingNetwork

            if (reason === ConnectionFailReason.NoSecrets && root.needsPsk(net)) {
                root.selectedNetwork = net
                root.networkMessage = "PASSWORD WRONG OR MISSING"
            } else {
                root.networkMessage = "CONNECTION FAILED"
            }

            root.pendingNetwork = null
        }
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: root.now = new Date()
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: bar

            required property var modelData
            screen: modelData

            anchors {
                top: true
                left: true
                right: true
            }

            implicitHeight: 40
            color: "transparent"

            margins {
                top: 8
                left: 10
                right: 10
            }

            Rectangle { width: leftRow.width + 24; height: parent.height; radius: 12; color: root.black; border.color: root.border }
            Rectangle { anchors.centerIn: parent; width: clockRow.width + 32; height: parent.height; radius: 12; color: root.black; border.color: root.border }
            Rectangle { anchors.right: parent.right; width: rightRow.width + 12; height: parent.height; radius: 12; color: root.black; border.color: root.border }

            // LEFT BRAND + WORKSPACES

            Row {
                id: leftRow
                anchors {
                    left: parent.left
                    leftMargin: 12
                    verticalCenter: parent.verticalCenter
                }
                spacing: 9

                Text {
                    text: "▰"
                    font.pixelSize: 15
                    color: root.accent
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: "monospace"
                }
                Text {
                    text: "PALPASA"
                    font.pixelSize: 13
                    font.bold: true
                    anchors.verticalCenter: parent.verticalCenter
                    color: root.white
                    font.family: "monospace"
                }
                Text {
                    text: "×"
                    font.pixelSize: 13
                    color: root.grey
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: "monospace"
                }
                Text {
                    text: "LOKI"
                    font.pixelSize: 13
                    font.bold: true
                    anchors.verticalCenter: parent.verticalCenter
                    color: root.white
                    font.family: "monospace"
                }
                Rectangle { width: 1; height: 19; color: root.border; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    text: "ARCH LINUX"
                    font.pixelSize: 9
                    color: root.grey
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: "monospace"
                }
                Rectangle { width: 1; height: 19; color: root.border; anchors.verticalCenter: parent.verticalCenter }

                Row {
                    spacing: 5
                    anchors.verticalCenter: parent.verticalCenter

                    Repeater {
                        model: Hyprland.workspaces

                        Rectangle {
                            id: ws
                            required property var modelData

                            visible: modelData.id > 0   // hides special workspaces
                            width: modelData.active ? 34 : 22
                            height: 22
                            radius: 7
                            color: modelData.focused ? root.accent
                                 : wsArea.containsMouse ? "#223329" : root.surface
                            border.width: 1
                            border.color: modelData.urgent ? "#ff5d5d"
                                        : modelData.active ? root.accent : root.border

                            Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            Behavior on color { ColorAnimation { duration: 120 } }

                            Text {
                                anchors.centerIn: parent
                                text: ws.modelData.id
                                color: ws.modelData.focused ? "#000000" : root.grey
                                font.bold: ws.modelData.focused
                                font.family: "monospace"
                                font.pixelSize: 10
                            }

                            MouseArea {
                                id: wsArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: ws.modelData.activate()
                            }
                        }
                    }
                }
            }

            // CENTER CLOCK

            Row {
                id: clockRow
                anchors.centerIn: parent
                spacing: 9

                Text {
                    text: "◈"
                    color: root.accent
                    font.pixelSize: 12
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: "monospace"
                }

                Row {
                    anchors.verticalCenter: parent.verticalCenter

                    Text {
                        id: hm
                        text: Qt.formatDateTime(root.now, "HH:mm")
                        font.pixelSize: 17
                        font.bold: true
                        color: root.white
                        font.family: "monospace"
                    }

                    Text {
                        anchors.baseline: hm.baseline
                        text: Qt.formatDateTime(root.now, ":ss")
                        font.pixelSize: 11
                        color: root.accent
                        font.family: "monospace"
                    }
                }
            }

            // Click the clock to open/close the swaync panel
            MouseArea {
                anchors.centerIn: parent
                width: clockRow.width + 32
                height: parent.height
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root.openPanel = ""
                    Quickshell.execDetached(["swaync-client", "-t", "-sw"])
                }
            }

            // RIGHT SECTION

            Row {
                id: rightRow
                anchors {
                    right: parent.right
                    rightMargin: 6
                    verticalCenter: parent.verticalCenter
                }
                spacing: 6

                // WIFI BUTTON

                Rectangle {
                    width: 105
                    height: 28
                    Row {
                        anchors.centerIn: parent
                        spacing: 7
                    
                        Text {
                            text: "NET"
                            color: root.grey
                            font.family: "monospace"
                            font.pixelSize: 10
                        }
                    
                        Rectangle {
                            width: 6
                            height: 6
                            anchors.verticalCenter: parent.verticalCenter
                            color: root.connectedName() === "OFFLINE"
                                   ? root.grey : root.accent
                            radius: 3
                        }
                    
                        Text {
                            text: root.connectedName() === "OFFLINE"
                                ? "OFFLINE" : "ONLINE"
                            font.pixelSize: 9
                            color: root.white
                            font.family: "monospace"
                        }
                    }
                    color: (root.openPanel === "network" && root.openScreen === bar.modelData)
                           ? "#17231c"
                           : hover1.containsMouse ? root.surface : root.black
                    border.color: root.border
                    border.width: 1
                    radius: 7
                    Behavior on color { ColorAnimation { duration: 120 } }
                    MouseArea {
                        id: hover1
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.togglePanel("network", bar.modelData)
                    }
                }

                // BATTERY (inverts at 15% or less)

                Rectangle {
                    id: battery

                    readonly property bool low:
                        UPower.displayDevice.ready && UPower.onBattery &&
                        UPower.displayDevice.percentage <= 0.15

                    width: 78
                    height: 28
                    radius: 7
                    color: low ? "#ff5d5d"
                         : (root.openPanel === "quick" && root.openScreen === bar.modelData)
                           ? "#17231c"
                           : batteryArea.containsMouse ? root.surface : root.black
                    border.color: root.border
                    border.width: 1

                    MouseArea {
                        id: batteryArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.togglePanel("quick", bar.modelData)
                    }

                    Row {
                        anchors.centerIn: parent
                        spacing: 6

                        Text {
                            text: "BAT"
                            color: battery.low ? "#000000" : root.grey
                            anchors.verticalCenter: parent.verticalCenter
                            font.pixelSize: 9
                            font.family: "monospace"
                        }

                        Text {
                            text: UPower.displayDevice.ready
                                ? Math.round(UPower.displayDevice.percentage * 100) + "%"
                                : "--"
                            color: battery.low ? "#000000" : root.white
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: "monospace"
                            font.pixelSize: 10
                        }

                        Rectangle {
                            width: 19
                            height: 10
                            radius: 2
                            color: "transparent"
                            border.color: battery.low ? "#000000" : root.grey
                            anchors.verticalCenter: parent.verticalCenter

                            Rectangle {
                                x: 2
                                y: 2
                                height: 6
                                width: UPower.displayDevice.ready
                                       ? 15 * UPower.displayDevice.percentage : 0
                                color: battery.low ? "#000000"
                                     : UPower.onBattery ? root.white : root.accent
                            }
                        }
                    }
                }

                // CALENDAR BUTTON

                Rectangle {
                    width: 126
                    height: 28
                    color: (root.openPanel === "calendar" && root.openScreen === bar.modelData)
                           ? "#17231c"
                           : hover2.containsMouse ? root.surface : root.black
                    border.color: root.border
                    border.width: 1
                    radius: 7
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Text {
                        anchors.centerIn: parent
                        text: Qt.formatDate(root.now, "ddd dd MMM yyyy")
                        color: root.white
                        font.family: "monospace"
                        font.pixelSize: 10
                    }
                    MouseArea {
                        id: hover2
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.togglePanel("calendar", bar.modelData)
                    }
                }
            }

            // QUICK SETTINGS DROPDOWN (battery button)

            PopupWindow {
                id: quickPopup

                anchor.window: bar
                anchor.rect.x: bar.width - quickPopup.implicitWidth
                anchor.rect.y: bar.height + 8

                implicitWidth: 300
                implicitHeight: quickColumn.implicitHeight + 28

                visible: root.openPanel === "quick" &&
                         root.openScreen === bar.modelData
                onVisibleChanged: {
                    if (!visible) root.dismissed("quick", bar.modelData)
                }
                color: "transparent"
                grabFocus: true

                Rectangle {
                    anchors.fill: parent
                    color: root.black
                    radius: 14
                    border.color: Qt.alpha(root.accent, 0.35)
                    border.width: 1

                    focus: true
                    Keys.onEscapePressed: root.openPanel = ""

                    Column {
                        id: quickColumn
                        anchors {
                            top: parent.top
                            left: parent.left
                            right: parent.right
                            margins: 14
                        }
                        spacing: 10

                        Item {
                            width: parent.width
                            height: 18

                            Text {
                                text: "QUICK SETTINGS"
                                color: root.white
                                font.family: "monospace"
                                font.pixelSize: 13
                                font.bold: true
                            }

                            Text {
                                anchors.right: parent.right
                                text: "BAT " + (UPower.displayDevice.ready
                                      ? Math.round(UPower.displayDevice.percentage * 100) + "%" : "--")
                                color: root.grey
                                font.family: "monospace"
                                font.pixelSize: 11
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: root.border }

                        QuickToggles {
                            dnd: root.dnd
                            buttonWidth: 132
                        }

                        Slide {
                            width: parent.width
                            label: "VOLUME"
                            value: Pipewire.defaultAudioSink && Pipewire.defaultAudioSink.audio
                                   ? Pipewire.defaultAudioSink.audio.volume : 0
                            onMoved: v => root.setVolume(v)
                        }

                        Slide {
                            width: parent.width
                            label: "BRIGHTNESS"
                            value: root.brightness / 100
                            onMoved: v => root.setBrightness(v)
                        }

                        Rectangle { width: parent.width; height: 1; color: root.border }

                        Row {
                            spacing: 7

                            Repeater {
                                model: [
                                    { label: "SLEEP",    command: "suspend",  confirm: false },
                                    { label: "RESTART",  command: "reboot",   confirm: true },
                                    { label: "SHUTDOWN", command: "poweroff", confirm: true }
                                ]

                                Btn {
                                    required property var modelData
                                    width: 86
                                    active: root.confirmAction === modelData.command
                                    label: active ? "SURE?" : modelData.label
                                    onClicked: {
                                        if (modelData.confirm && !active) {
                                            root.confirmAction = modelData.command
                                            return
                                        }
                                        root.openPanel = ""
                                        root.confirmAction = ""
                                        Quickshell.execDetached(["systemctl", modelData.command])
                                    }
                                }
                            }
                        }

                        Btn {
                            width: parent.width
                            label: "CONTROL CENTER"
                            onClicked: root.togglePanel("settings", bar.modelData)
                        }
                    }
                }
            }

            // CALENDAR DROPDOWN

            PopupWindow {
                id: calendarPopup

                anchor.window: bar
                anchor.rect.x: bar.width - calendarPopup.implicitWidth
                anchor.rect.y: bar.height + 8

                implicitWidth: 300
                implicitHeight: 440

                visible: root.openPanel === "calendar" &&
                         root.openScreen === bar.modelData
                onVisibleChanged: {
                    if (visible) calFade.restart()
                    else root.dismissed("calendar", bar.modelData)
                }
                color: "transparent"
                grabFocus: true

                Rectangle {
                    id: calPanel
                    anchors.fill: parent
                    color: root.black
                    radius: 14
                    border.color: Qt.alpha(root.accent, 0.35)

                    NumberAnimation {
                        id: calFade
                        target: calPanel
                        property: "opacity"
                        from: 0
                        to: 1
                        duration: 160
                    }
                    border.width: 1

                    focus: true
                    Keys.onEscapePressed: root.openPanel = ""

                    // Scroll to change month
                    WheelHandler {
                        onWheel: event => root.changeMonth(event.angleDelta.y > 0 ? -1 : 1)
                    }

                    Column {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 11

                        Text {
                            text: "DATE / TIME"
                            color: root.grey
                            font.family: "monospace"
                            font.pixelSize: 10
                        }

                        Text {
                            text: Qt.formatDate(root.now, "dddd")
                            font.pixelSize: 24
                            font.bold: true
                            color: root.white
                            font.family: "monospace"
                        }

                        Text {
                            text: Qt.formatDate(root.now, "dd MMMM yyyy")
                            color: root.grey
                            font.pixelSize: 11
                            font.family: "monospace"
                        }

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: root.border
                        }

                        // MONTH NAVIGATION (click the title to jump to today)

                        Item {
                            width: parent.width
                            height: 26

                            Rectangle {
                                width: 28
                                height: 26
                                color: hover3.containsMouse ? root.surface : root.black
                                border.color: root.border
                                border.width: 1
                                radius: 7
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Text {
                                    anchors.centerIn: parent
                                    text: "<"
                                    color: root.white
                                    font.family: "monospace"
                                    font.pixelSize: 10
                                }
                                MouseArea {
                                    id: hover3
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.changeMonth(-1)
                                }
                            }

                            Text {
                                anchors.centerIn: parent
                                text: Qt.formatDate(
                                    new Date(root.calendarYear, root.calendarMonth, 1),
                                    "MMMM yyyy"
                                ).toUpperCase()
                                font.pixelSize: 11
                                font.bold: true
                                color: root.white
                                font.family: "monospace"
                            }

                            MouseArea {
                                anchors.centerIn: parent
                                width: 180
                                height: 26
                                onClicked: root.showToday()
                            }

                            Rectangle {
                                anchors.right: parent.right
                                width: 28
                                height: 26
                                color: hover4.containsMouse ? root.surface : root.black
                                border.color: root.border
                                border.width: 1
                                radius: 7
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Text {
                                    anchors.centerIn: parent
                                    text: ">"
                                    color: root.white
                                    font.family: "monospace"
                                    font.pixelSize: 10
                                }
                                MouseArea {
                                    id: hover4
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.changeMonth(1)
                                }
                            }
                        }

                        // WEEKDAYS

                        Grid {
                            columns: 7
                            spacing: 3

                            Repeater {
                                model: ["SU", "MO", "TU", "WE", "TH", "FR", "SA"]

                                Text {
                                    required property string modelData
                                    width: 36
                                    height: 20
                                    text: modelData
                                    color: root.grey
                                    font.pixelSize: 9
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    font.family: "monospace"
                                }
                            }
                        }

                        // DAYS

                        Grid {
                            columns: 7
                            spacing: 3

                            Repeater {
                                model: 42

                                Rectangle {
                                    id: cell
                                    required property int index

                                    readonly property int day: index - root.firstDay() + 1
                                    readonly property bool inMonth:
                                        day > 0 && day <= root.daysInMonth()
                                    readonly property bool today:
                                        inMonth && root.isToday(day)

                                    width: 36
                                    height: 29

                                    // opacity, not visible: Grid skips invisible
                                    // items, which shifted day 1 to Sunday
                                    opacity: inMonth ? 1 : 0

                                    radius: 8
                                    color: today ? root.accent : root.surface
                                    border.color: today ? root.accent : root.border
                                    border.width: 1

                                    Text {
                                        anchors.centerIn: parent
                                        text: cell.day
                                        color: cell.today ? "#000000" : "#aaaaaa"
                                        font.bold: cell.today
                                        font.family: "monospace"
                                        font.pixelSize: 10
                                    }
                                }
                            }
                        }

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: root.border
                        }

                        Text {
                            text: "PALPASA × LOKI / CALENDAR"
                            color: "#555555"
                            font.pixelSize: 9
                            font.family: "monospace"
                        }
                    }
                }
            }

            // WIFI DROPDOWN

            PopupWindow {
                id: networkPopup

                anchor.window: bar
                anchor.rect.x: bar.width - networkPopup.implicitWidth
                anchor.rect.y: bar.height + 8

                implicitWidth: 340
                implicitHeight: 470

                visible: root.openPanel === "network" &&
                         root.openScreen === bar.modelData
                onVisibleChanged: {
                    if (visible) netFade.restart()
                    else root.dismissed("network", bar.modelData)
                }
                color: "transparent"
                grabFocus: true

                Rectangle {
                    id: netPanel
                    anchors.fill: parent
                    color: root.black
                    radius: 14
                    border.color: Qt.alpha(root.accent, 0.35)

                    NumberAnimation {
                        id: netFade
                        target: netPanel
                        property: "opacity"
                        from: 0
                        to: 1
                        duration: 160
                    }
                    border.width: 1

                    focus: true
                    Keys.onEscapePressed: root.openPanel = ""

                    Column {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 11

                        Text {
                            text: "NETWORK MANAGER"
                            font.pixelSize: 13
                            font.bold: true
                            color: root.white
                            font.family: "monospace"
                        }

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: root.border
                        }

                        Text {
                            text: "CONNECTED NETWORK"
                            color: root.grey
                            font.pixelSize: 9
                            font.family: "monospace"
                        }

                        Rectangle {
                            width: parent.width
                            height: 44
                            color: root.surface
                            radius: 10
                            border.color: root.border

                            Text {
                                anchors.centerIn: parent
                                width: parent.width - 18
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: root.connectedName()
                                font.pixelSize: 12
                                color: root.white
                                font.family: "monospace"
                            }
                        }

                        // WIFI TOGGLE

                        Item {
                            width: parent.width
                            height: 28

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "WIRELESS RADIO"
                                color: root.grey
                                font.family: "monospace"
                                font.pixelSize: 10
                            }

                            Rectangle {
                                anchors.right: parent.right
                                width: 65
                                height: 26
                                color: Networking.wifiEnabled
                                       ? (hover5.containsMouse ? Qt.lighter(root.accent, 1.15) : root.accent)
                                       : (hover5.containsMouse ? root.surface : root.black)
                                border.color: root.border
                                border.width: 1
                                radius: 7
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Text {
                                    anchors.centerIn: parent
                                    text: Networking.wifiEnabled ? "ON" : "OFF"
                                    color: Networking.wifiEnabled ? "#000000" : root.white
                                    font.family: "monospace"
                                    font.pixelSize: 10
                                    font.bold: Networking.wifiEnabled
                                }
                                MouseArea {
                                    id: hover5
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: Networking.wifiEnabled = !Networking.wifiEnabled
                                }
                            }
                        }

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: root.border
                        }

                        Text {
                            text: "AVAILABLE NETWORKS  (■ SAVED)"
                            color: root.grey
                            font.pixelSize: 9
                            font.family: "monospace"
                        }

                        ListView {
                            id: networkList

                            width: parent.width
                            // shrink to make room for the password box
                            height: root.selectedNetwork ? 90 : 180
                            clip: true
                            spacing: 4
                            boundsBehavior: Flickable.StopAtBounds

                            // connected, then saved, then signal strength
                            model: ScriptModel {
                                values: root.wifiDevice
                                    ? [...root.wifiDevice.networks.values].sort((a, b) =>
                                        (b.connected - a.connected) ||
                                        (b.known - a.known) ||
                                        (Math.round(b.signalStrength * 4) -
                                         Math.round(a.signalStrength * 4)) ||
                                        a.name.localeCompare(b.name))
                                    : []
                            }

                            Text {
                                parent: networkList
                                anchors.centerIn: parent
                                visible: networkList.count === 0
                                text: Networking.wifiEnabled ? "SCANNING..." : "RADIO IS OFF"
                                color: root.grey
                                font.family: "monospace"
                                font.pixelSize: 10
                            }

                            delegate: Rectangle {
                                id: netRow
                                required property var modelData

                                width: networkList.width
                                height: 38

                                radius: 9
                                color: modelData.connected ? "#132a1d"
                                     : rowArea.containsMouse ? root.surface : root.black
                                border.color: modelData.connected ? root.accent : root.border

                                Behavior on color { ColorAnimation { duration: 120 } }

                                Row {
                                    anchors {
                                        left: parent.left
                                        leftMargin: 9
                                        verticalCenter: parent.verticalCenter
                                    }
                                    spacing: 8

                                    Text {
                                        text: netRow.modelData.known ? "■" : "□"
                                        color: netRow.modelData.known ? root.accent : root.grey
                                        font.pixelSize: 9
                                        font.family: "monospace"
                                    }

                                    Text {
                                        width: 220
                                        elide: Text.ElideRight
                                        text: netRow.modelData.name
                                        color: root.white
                                        font.family: "monospace"
                                        font.pixelSize: 10
                                    }
                                }

                                // signal bars
                                Row {
                                    anchors {
                                        right: parent.right
                                        rightMargin: 10
                                        verticalCenter: parent.verticalCenter
                                    }
                                    height: 14
                                    spacing: 2

                                    Repeater {
                                        model: 4

                                        Rectangle {
                                            required property int index
                                            width: 3
                                            height: 5 + index * 3
                                            y: 14 - height
                                            color: netRow.modelData.stateChanging ? root.grey
                                                 : netRow.modelData.signalStrength > index * 0.25
                                                   ? root.accent : root.border
                                        }
                                    }
                                }

                                MouseArea {
                                    id: rowArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.selectNetwork(netRow.modelData)
                                }
                            }
                        }

                        // PASSWORD

                        Rectangle {
                            width: parent.width
                            height: 34
                            color: root.surface
                            radius: 9
                            border.color: passwordInput.activeFocus ? root.accent : root.border
                            visible: root.selectedNetwork !== null

                            TextInput {
                                id: passwordInput

                                anchors.fill: parent
                                anchors.leftMargin: 9
                                anchors.rightMargin: 9
                                verticalAlignment: TextInput.AlignVCenter
                                clip: true

                                color: root.white
                                font.family: "monospace"
                                font.pixelSize: 11
                                echoMode: TextInput.Password
                                passwordCharacter: "*"

                                text: root.wifiPassword
                                onTextChanged: root.wifiPassword = text
                                onVisibleChanged: if (visible) forceActiveFocus()
                                onAccepted: root.connectWithPassword()

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: passwordInput.text.length === 0
                                    text: "PASSWORD..."
                                    color: "#555555"
                                    font.family: "monospace"
                                    font.pixelSize: 10
                                }
                            }
                        }

                        // CONNECT / CANCEL

                        Row {
                            width: parent.width
                            spacing: 6
                            visible: root.selectedNetwork !== null

                            Rectangle {
                                width: parent.width - 116
                                height: 29
                                color: true
                                       ? (hover6.containsMouse ? Qt.lighter(root.accent, 1.15) : root.accent)
                                       : (hover6.containsMouse ? root.surface : root.black)
                                border.color: root.border
                                border.width: 1
                                radius: 7
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Text {
                                    anchors.centerIn: parent
                                    text: "CONNECT"
                                    color: true ? "#000000" : root.white
                                    font.family: "monospace"
                                    font.pixelSize: 10
                                    font.bold: true
                                }
                                MouseArea {
                                    id: hover6
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.connectWithPassword()
                                }
                            }

                            Rectangle {
                                width: 110
                                height: 29
                                color: hover7.containsMouse ? root.surface : root.black
                                border.color: root.border
                                border.width: 1
                                radius: 7
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Text {
                                    anchors.centerIn: parent
                                    text: "CANCEL"
                                    color: root.white
                                    font.family: "monospace"
                                    font.pixelSize: 10
                                }
                                MouseArea {
                                    id: hover7
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: {
                                        root.cancelPassword()
                                        root.networkMessage = ""
                                    }
                                }
                            }
                        }

                        Text {
                            text: root.networkMessage
                            color: "#aaaaaa"
                            font.pixelSize: 9
                            visible: root.networkMessage.length > 0
                            font.family: "monospace"
                        }

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: root.border
                        }

                        Text {
                            text: "PALPASA × LOKI / NETWORK"
                            color: "#555555"
                            font.pixelSize: 9
                            font.family: "monospace"
                        }
                    }
                }
            }
        }
    }

    // ---------- CONTROL CENTER (ControlCenter.qml) ----------

    Variants {
        model: Quickshell.screens

        ControlCenter {
            required property var modelData
            screen: modelData
            shell: root
        }
    }
}
