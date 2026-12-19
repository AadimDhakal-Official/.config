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

    // Colours live in Theme.qml. These names stay so the rest of the shell keeps working.
    readonly property color accent: Theme.red
    readonly property color black: Theme.black
    readonly property color surface: Theme.surface
    readonly property color white: Theme.paper
    readonly property color grey: Theme.grey
    readonly property color border: Theme.line
    readonly property color warn: Theme.amber
    readonly property color selected: Theme.redWash
    readonly property color textOnAccent: Theme.textOnRed

    // what each workspace is for (index 0 is workspace 1). Change these to suit your workflow.
    readonly property var workspaceNames: ["term", "code", "web", "docs", "git", "db", "test", "chat", "music", "misc"]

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
                  (root.settingsPage === "HOME" || root.settingsPage === "DISPLAY" ||
                   root.settingsPage === "SYSTEM" || root.settingsPage === "ABOUT"))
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

    // ---------- on-screen display (Osd.qml): pops up when volume, mic or brightness changes ----------

    property string osdKind: ""           // "volume", "mic" or "brightness"
    property real osdValue: 0             // 0 to 1 (volume can go above 1)
    property bool osdMuted: false
    property bool osdShown: false
    property bool osdArmed: false         // the first changes at startup are not shown

    Timer { interval: 2500; running: true; onTriggered: root.osdArmed = true }
    Timer { id: osdHide; interval: 1600; onTriggered: root.osdShown = false }

    function showOsd(kind, value, muted) {
        if (!osdArmed)
            return
        osdKind = kind
        osdValue = value
        osdMuted = muted
        osdShown = true
        osdHide.restart()
    }

    function volumeOsd() {
        var a = Pipewire.defaultAudioSink ? Pipewire.defaultAudioSink.audio : null
        if (a) showOsd("volume", a.volume, a.muted)
    }

    function micOsd() {
        var a = Pipewire.defaultAudioSource ? Pipewire.defaultAudioSource.audio : null
        if (a) showOsd("mic", a.volume, a.muted)
    }

    Connections {
        target: Pipewire.defaultAudioSink ? Pipewire.defaultAudioSink.audio : null
        ignoreUnknownSignals: true
        function onVolumeChanged() { root.volumeOsd() }
        function onMutedChanged() { root.volumeOsd() }
    }

    Connections {
        target: Pipewire.defaultAudioSource ? Pipewire.defaultAudioSource.audio : null
        ignoreUnknownSignals: true
        function onVolumeChanged() { root.micOsd() }
        function onMutedChanged() { root.micOsd() }
    }

    // brightness has no change signal, so the backlight file is read a few times a second
    property string backlightName: ""
    property real backlightMax: 0
    property real backlightLast: -1

    Process {
        command: ["sh", "-c", "ls /sys/class/backlight 2>/dev/null | head -n1"]
        running: true
        stdout: SplitParser { onRead: line => root.backlightName = line.trim() }
    }

    FileView {
        path: root.backlightName !== "" ? "/sys/class/backlight/" + root.backlightName + "/max_brightness" : ""
        onLoaded: root.backlightMax = parseInt(text())
    }

    FileView {
        id: backlightFile
        path: root.backlightName !== "" ? "/sys/class/backlight/" + root.backlightName + "/brightness" : ""
        onLoaded: {
            var v = parseInt(text())
            if (isNaN(v) || root.backlightMax <= 0)
                return
            if (root.backlightLast >= 0 && v !== root.backlightLast)
                root.showOsd("brightness", v / root.backlightMax, false)
            root.backlightLast = v
        }
    }

    Timer {
        interval: 250
        repeat: true
        running: root.backlightName !== ""
        onTriggered: backlightFile.reload()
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

    // the screen of the monitor that has focus (falls back to the first one)
    function focusedScreen() {
        var m = Hyprland.focusedMonitor
        if (m) {
            for (var i = 0; i < Quickshell.screens.length; i++) {
                if (Quickshell.screens[i].name === m.name)
                    return Quickshell.screens[i]
            }
        }
        return Quickshell.screens[0]
    }

    // lets a keybind open the control center:  qs ipc call controlcenter toggle
    IpcHandler {
        target: "controlcenter"
        function toggle(): void { root.togglePanel("settings", root.focusedScreen()) }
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

    // scan for networks while the dropdown or the control center Wi-Fi page is open
    function updateScanner() {
        if (wifiDevice)
            wifiDevice.scannerEnabled = openPanel === "network" ||
                                        (openPanel === "settings" && settingsPage === "WI-FI")
    }

    onOpenPanelChanged: updateScanner()
    onSettingsPageChanged: updateScanner()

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

    function connectedBluetooth() {
        var list = Bluetooth.devices.values

        for (var i = 0; i < list.length; i++) {
            if (list[i].connected)
                return list[i].name
        }

        return ""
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

            // The bar is three floating islands (left, clock, right) with the wallpaper showing between them.
            readonly property color islandColor: Qt.rgba(0.043, 0.035, 0.035, 0.92)

            Rectangle {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: leftRow.width + 24
                height: 34
                radius: 12
                color: bar.islandColor
                border.color: root.border
            }

            Rectangle {
                anchors.centerIn: parent
                width: clockRow.width + 32
                height: 34
                radius: 12
                color: bar.islandColor
                border.color: root.border
            }

            Rectangle {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: rightRow.width + 16
                height: 34
                radius: 12
                color: bar.islandColor
                border.color: root.border
            }

            // LEFT: wordmark and workspaces

            Row {
                id: leftRow
                anchors {
                    left: parent.left
                    leftMargin: 12
                    verticalCenter: parent.verticalCenter
                }
                spacing: 12

                // A small ink stamp, like a seal pressed on a letter: the "pa" of Palpasa.
                // It sits a little crooked on purpose and straightens when you hover it.
                Item {
                    id: stamp
                    anchors.verticalCenter: parent.verticalCenter
                    width: 26
                    height: 26
                    rotation: stampArea.containsMouse ? 0 : -6
                    Behavior on rotation { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }

                    Rectangle {
                        anchors.fill: parent
                        radius: 6
                        color: "transparent"
                        border.width: 2
                        border.color: root.accent
                    }

                    Text {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: 1
                        text: "प"
                        color: root.accent
                        font.pixelSize: 16
                        font.bold: true
                    }

                    MouseArea {
                        id: stampArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.togglePanel("settings", bar.modelData)
                    }
                }

                Rectangle { width: 1; height: 16; color: root.border; anchors.verticalCenter: parent.verticalCenter }

                Row {
                    id: wsRow
                    spacing: 2
                    anchors.verticalCenter: parent.verticalCenter

                    // workspaces 1 to 10, each always showing its purpose (see workspaceNames).
                    // dim = empty, white = has windows, red pill = where you are.
                    Repeater {
                        model: 10

                        Item {
                            id: ws
                            required property int index
                            readonly property int wsId: index + 1
                            readonly property string wsName: root.workspaceNames[index] || ""

                            // the Hyprland workspace with this number, or null while it is empty
                            readonly property var hw: {
                                var list = Hyprland.workspaces.values
                                for (var i = 0; i < list.length; i++) {
                                    if (list[i].id === wsId)
                                        return list[i]
                                }
                                return null
                            }
                            readonly property bool focused: hw !== null && hw.focused
                            readonly property bool urgent: hw !== null && hw.urgent
                            readonly property bool occupied: hw !== null

                            height: 26
                            width: label.width + 16

                            Rectangle {
                                anchors.fill: parent
                                radius: 8
                                color: ws.focused ? root.accent
                                     : wsArea.containsMouse ? root.surface : "transparent"
                                Behavior on color { ColorAnimation { duration: 120 } }
                            }

                            Row {
                                id: label
                                anchors.centerIn: parent
                                spacing: 5

                                Text {
                                    anchors.baseline: nameText.baseline
                                    text: ws.wsId === 10 ? "0" : ws.wsId
                                    font.family: Theme.mono
                                    font.pixelSize: 9
                                    color: ws.focused ? root.textOnAccent : Theme.dim
                                    opacity: ws.focused ? 0.7 : 1
                                }

                                Text {
                                    id: nameText
                                    text: ws.wsName
                                    font.family: Theme.mono
                                    font.pixelSize: 11
                                    font.bold: ws.focused
                                    color: ws.focused ? root.textOnAccent
                                         : ws.urgent ? root.warn
                                         : (ws.occupied || wsArea.containsMouse) ? root.white : Theme.dim
                                }
                            }

                            MouseArea {
                                id: wsArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (ws.hw) ws.hw.activate()
                                    else Hyprland.dispatch("workspace " + ws.wsId)
                                }
                            }
                        }
                    }
                }

                // ACTIVE WINDOW TITLE (hidden while no window is focused or when there is no room)

                Rectangle {
                    visible: winTitle.show
                    width: 1
                    height: 16
                    color: root.border
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    id: winTitle

                    // space between the workspaces and the clock island (less the paddings and gaps)
                    readonly property real room: bar.width / 2 - (clockRow.width + 32) / 2 - wsRow.width - 108
                    readonly property bool show: text !== "" && room >= 60

                    visible: show
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(220, room)
                    elide: Text.ElideRight
                    text: Hyprland.activeToplevel ? Hyprland.activeToplevel.title : ""
                    color: root.grey
                    font.family: Theme.ui
                    font.pixelSize: 12
                }
            }

            // CENTER CLOCK

            Row {
                id: clockRow
                anchors.centerIn: parent

                Text {
                    id: hm
                    text: Qt.formatDateTime(root.now, "HH:mm")
                    font.family: Theme.mono
                    font.pixelSize: 15
                    font.bold: true
                    color: root.white
                }

                Text {
                    anchors.baseline: hm.baseline
                    text: Qt.formatDateTime(root.now, ":ss")
                    font.family: Theme.mono
                    font.pixelSize: 11
                    color: root.grey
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

            // RIGHT: network, battery, date

            Row {
                id: rightRow
                anchors {
                    right: parent.right
                    rightMargin: 8
                    verticalCenter: parent.verticalCenter
                }
                spacing: 4

                // VOLUME INDICATOR

                Rectangle {
                    id: volItem

                    readonly property var audio: Pipewire.defaultAudioSink
                                                 ? Pipewire.defaultAudioSink.audio : null
                    readonly property bool muted: audio ? audio.muted : false

                    width: volRow.width + 20
                    height: 28
                    radius: 8
                    color: "transparent"

                    Row {
                        id: volRow
                        anchors.centerIn: parent
                        spacing: 6

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "VOL"
                            color: Theme.dim
                            font.family: Theme.mono
                            font.pixelSize: 9
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: !volItem.audio ? "--"
                                : volItem.muted ? "Muted"
                                : Math.round(volItem.audio.volume * 100) + "%"
                            color: volItem.muted ? root.warn : root.white
                            font.family: Theme.mono
                            font.pixelSize: 12
                        }
                    }
                }

                // BLUETOOTH INDICATOR (filled dot = a device is connected)

                Rectangle {
                    id: btItem

                    readonly property bool on: !!(Bluetooth.defaultAdapter && Bluetooth.defaultAdapter.enabled)
                    readonly property string device: root.connectedBluetooth()

                    width: btRow.width + 20
                    height: 28
                    radius: 8
                    color: "transparent"

                    Row {
                        id: btRow
                        anchors.centerIn: parent
                        spacing: 8

                        Rectangle {
                            width: 7
                            height: 7
                            radius: 3.5
                            anchors.verticalCenter: parent.verticalCenter
                            color: btItem.device !== "" ? root.accent : "transparent"
                            border.width: btItem.device !== "" ? 0 : 1
                            border.color: root.grey
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, 110)
                            elide: Text.ElideRight
                            text: !btItem.on ? "BT off"
                                : btItem.device !== "" ? btItem.device : "BT on"
                            color: btItem.on ? root.white : Theme.dim
                            font.family: Theme.ui
                            font.pixelSize: 12
                        }
                    }
                }

                // NETWORK

                Rectangle {
                    id: netBtn
                    readonly property bool offline: root.connectedName() === "OFFLINE"

                    width: netRow.width + 20
                    height: 28
                    radius: 8
                    color: (root.openPanel === "network" && root.openScreen === bar.modelData)
                           ? root.selected
                           : hover1.containsMouse ? root.surface : "transparent"
                    Behavior on color { ColorAnimation { duration: 110 } }

                    Row {
                        id: netRow
                        anchors.centerIn: parent
                        spacing: 8

                        Rectangle {
                            width: 7
                            height: 7
                            radius: 3.5
                            anchors.verticalCenter: parent.verticalCenter
                            color: netBtn.offline ? "transparent" : root.accent
                            border.width: netBtn.offline ? 1 : 0
                            border.color: root.grey
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, 140)
                            elide: Text.ElideRight
                            text: netBtn.offline ? "Offline" : root.connectedName()
                            color: root.white
                            font.family: Theme.ui
                            font.pixelSize: 12
                        }
                    }

                    MouseArea {
                        id: hover1
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.togglePanel("network", bar.modelData)
                    }
                }

                // DATE

                Rectangle {
                    width: dateText.width + 20
                    height: 28
                    radius: 8
                    color: (root.openPanel === "calendar" && root.openScreen === bar.modelData)
                           ? root.selected
                           : hover2.containsMouse ? root.surface : "transparent"
                    Behavior on color { ColorAnimation { duration: 110 } }

                    Text {
                        id: dateText
                        anchors.centerIn: parent
                        text: Qt.formatDate(root.now, "ddd d MMM")
                        color: root.white
                        font.family: Theme.ui
                        font.pixelSize: 12
                    }

                    MouseArea {
                        id: hover2
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.togglePanel("calendar", bar.modelData)
                    }
                }

                // BATTERY (turns amber at 15% or less)

                Rectangle {
                    id: battery

                    readonly property bool low:
                        UPower.displayDevice.ready && UPower.onBattery &&
                        UPower.displayDevice.percentage <= 0.15

                    width: batRow.width + 20
                    height: 28
                    radius: 8
                    color: low ? root.warn
                         : (root.openPanel === "quick" && root.openScreen === bar.modelData)
                           ? root.selected
                           : batteryArea.containsMouse ? root.surface : "transparent"
                    Behavior on color { ColorAnimation { duration: 110 } }

                    MouseArea {
                        id: batteryArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.togglePanel("quick", bar.modelData)
                    }

                    Row {
                        id: batRow
                        anchors.centerIn: parent
                        spacing: 7

                        Text {
                            text: UPower.displayDevice.ready
                                ? Math.round(UPower.displayDevice.percentage * 100) + "%"
                                : "--"
                            color: battery.low ? root.black : root.white
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: Theme.mono
                            font.pixelSize: 12
                        }

                        Rectangle {
                            width: 19
                            height: 10
                            radius: 2
                            color: "transparent"
                            border.color: battery.low ? root.black : root.grey
                            anchors.verticalCenter: parent.verticalCenter

                            Rectangle {
                                x: 2
                                y: 2
                                height: 6
                                width: UPower.displayDevice.ready
                                       ? 15 * UPower.displayDevice.percentage : 0
                                color: battery.low ? root.black
                                     : UPower.onBattery ? root.white : root.accent
                            }
                        }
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
                    border.color: root.border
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
                                text: "Quick settings"
                                color: root.white
                                font.family: Theme.ui
                                font.pixelSize: 13
                                font.bold: true
                            }

                            Text {
                                anchors.right: parent.right
                                text: "Battery " + (UPower.displayDevice.ready
                                      ? Math.round(UPower.displayDevice.percentage * 100) + "%" : "--")
                                color: root.grey
                                font.family: Theme.ui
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
                            label: "Volume"
                            value: Pipewire.defaultAudioSink && Pipewire.defaultAudioSink.audio
                                   ? Pipewire.defaultAudioSink.audio.volume : 0
                            onMoved: v => root.setVolume(v)
                        }

                        Slide {
                            width: parent.width
                            label: "Brightness"
                            value: root.brightness / 100
                            onMoved: v => root.setBrightness(v)
                        }

                        Rectangle { width: parent.width; height: 1; color: root.border }

                        Row {
                            spacing: 7

                            Repeater {
                                model: [
                                    { label: "Sleep",    command: "suspend",  confirm: false },
                                    { label: "Restart",  command: "reboot",   confirm: true },
                                    { label: "Shut down", command: "poweroff", confirm: true }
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
                    border.color: root.border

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
                            text: "Date and time"
                            color: root.grey
                            font.family: Theme.ui
                            font.pixelSize: 10
                        }

                        Text {
                            text: Qt.formatDate(root.now, "dddd")
                            font.pixelSize: 24
                            font.bold: true
                            color: root.white
                            font.family: Theme.ui
                        }

                        Text {
                            text: Qt.formatDate(root.now, "dd MMMM yyyy")
                            color: root.grey
                            font.pixelSize: 11
                            font.family: Theme.ui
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
                                    font.family: Theme.ui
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
                                font.family: Theme.ui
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
                                    font.family: Theme.ui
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
                                    font.family: Theme.ui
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
                                        color: cell.today ? root.textOnAccent : root.grey
                                        font.bold: cell.today
                                        font.family: Theme.ui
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
                            text: "Calendar"
                            color: Theme.dim
                            font.pixelSize: 9
                            font.family: Theme.ui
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
                    border.color: root.border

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
                            text: "Network manager"
                            font.pixelSize: 13
                            font.bold: true
                            color: root.white
                            font.family: Theme.ui
                        }

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: root.border
                        }

                        Text {
                            text: "Connected network"
                            color: root.grey
                            font.pixelSize: 9
                            font.family: Theme.ui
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
                                font.family: Theme.ui
                            }
                        }

                        // WIFI TOGGLE

                        Item {
                            width: parent.width
                            height: 28

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Wireless radio"
                                color: root.grey
                                font.family: Theme.ui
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
                                    color: Networking.wifiEnabled ? root.textOnAccent : root.white
                                    font.family: Theme.ui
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
                            text: "Available networks  (■ saved)"
                            color: root.grey
                            font.pixelSize: 9
                            font.family: Theme.ui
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
                                font.family: Theme.ui
                                font.pixelSize: 10
                            }

                            delegate: Rectangle {
                                id: netItem
                                required property var modelData

                                width: networkList.width
                                height: 38

                                radius: 9
                                color: modelData.connected ? root.selected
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
                                        text: netItem.modelData.known ? "■" : "□"
                                        color: netItem.modelData.known ? root.accent : root.grey
                                        font.pixelSize: 9
                                        font.family: Theme.ui
                                    }

                                    Text {
                                        width: 220
                                        elide: Text.ElideRight
                                        text: netItem.modelData.name
                                        color: root.white
                                        font.family: Theme.ui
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
                                            color: netItem.modelData.stateChanging ? root.grey
                                                 : netItem.modelData.signalStrength > index * 0.25
                                                   ? root.accent : root.border
                                        }
                                    }
                                }

                                MouseArea {
                                    id: rowArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.selectNetwork(netItem.modelData)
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
                                font.family: Theme.ui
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
                                    text: "Password…"
                                    color: Theme.dim
                                    font.family: Theme.ui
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
                                color: hover6.containsMouse ? Qt.lighter(root.accent, 1.15) : root.accent
                                border.color: root.border
                                border.width: 1
                                radius: 7
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Text {
                                    anchors.centerIn: parent
                                    text: "Connect"
                                    color: root.textOnAccent
                                    font.family: Theme.ui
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
                                    text: "Cancel"
                                    color: root.white
                                    font.family: Theme.ui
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
                            color: root.grey
                            font.pixelSize: 9
                            visible: root.networkMessage.length > 0
                            font.family: Theme.ui
                        }

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: root.border
                        }

                        Text {
                            text: "Network"
                            color: Theme.dim
                            font.pixelSize: 9
                            font.family: Theme.ui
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

    // ---------- ON-SCREEN DISPLAY (Osd.qml) ----------

    Variants {
        model: Quickshell.screens

        Osd {
            required property var modelData
            screen: modelData
            shell: root
        }
    }
}
