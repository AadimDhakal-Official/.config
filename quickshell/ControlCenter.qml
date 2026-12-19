import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Networking
import Quickshell.Bluetooth
import Quickshell.Services.UPower
import Quickshell.Services.Pipewire

// The full control center window. "shell" is the ShellRoot from shell.qml, which holds the shared state.
PanelWindow {
    id: win

    property var shell

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    visible: shell.openPanel === "settings" && shell.openScreen === win.screen
    color: "#88000000"

    readonly property int sidebarW: 248
    readonly property color sidebarColor: "#090707"

    onVisibleChanged: {
        if (visible) {
            searchInput.text = ""
            searchInput.forceActiveFocus()
        } else {
            win.setScan(false)
        }
    }

    // ---------- values used by several pages ----------

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var mic: Pipewire.defaultAudioSource
    readonly property real volume: sink && sink.audio ? sink.audio.volume : 0
    readonly property bool muted: !!(sink && sink.audio && sink.audio.muted)
    readonly property real micVolume: mic && mic.audio ? mic.audio.volume : 0
    readonly property bool micMuted: !!(mic && mic.audio && mic.audio.muted)
    readonly property bool bluetoothOn: !!(Bluetooth.defaultAdapter && Bluetooth.defaultAdapter.enabled)
    readonly property bool scanning: !!(Bluetooth.defaultAdapter && Bluetooth.defaultAdapter.discovering)
    readonly property real battery: UPower.displayDevice.ready ? UPower.displayDevice.percentage : 0
    readonly property string wifiName: shell.connectedName() === "OFFLINE" ? "Not connected" : shell.connectedName()

    // every audio device, so the Sound page can offer a choice of output and input
    PwObjectTracker { objects: Pipewire.nodes.values }
    readonly property var outputs: [...Pipewire.nodes.values].filter(n => n.audio && n.isSink && !n.isStream)
    readonly property var inputs: [...Pipewire.nodes.values].filter(n => n.audio && !n.isSink && !n.isStream)

    function deviceName(node, fallback) {
        if (!node) return fallback
        return node.nickname || node.description || node.name || fallback
    }

    function connectedBluetooth() {
        var list = Bluetooth.devices.values
        for (var i = 0; i < list.length; i++) {
            if (list[i].connected) return list[i].name
        }
        return ""
    }

    // scanning drains the battery, so it only runs while the Bluetooth page is open
    function setScan(on) {
        var a = Bluetooth.defaultAdapter
        if (a && a.enabled)
            a.discovering = on
    }

    Connections {
        target: win.shell
        function onSettingsPageChanged() {
            if (win.shell.settingsPage !== "BLUETOOTH")
                win.setScan(false)
        }
    }

    // ---------- about this computer (read once when the window first opens) ----------

    property var about: ({})
    property bool aboutLoaded: false

    function info(key) {
        return about[key] !== undefined && about[key] !== "" ? about[key] : "..."
    }

    Process {
        command: ["sh", "-c",
            ". /etc/os-release; " +
            "echo \"user=$(id -un)\"; " +
            "echo \"host=$(cat /etc/hostname 2>/dev/null || hostname)\"; " +
            "echo \"os=$PRETTY_NAME\"; " +
            "echo \"kernel=$(uname -r)\"; " +
            "echo \"cpu=$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | sed 's/^ //')\"; " +
            "echo \"mem=$(free -h | awk '/Mem:/ {print $2}')\"; " +
            "echo \"disk=$(df -h / | awk 'NR==2 {print $2}')\""]
        running: win.visible && !win.aboutLoaded
        stdout: SplitParser {
            onRead: line => {
                var i = line.indexOf("=")
                if (i <= 0) return
                var copy = Object.assign({}, win.about)
                copy[line.substring(0, i)] = line.substring(i + 1).trim()
                win.about = copy
            }
        }
        onExited: win.aboutLoaded = true
    }

    function greeting() {
        var h = shell.now.getHours()
        return h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening"
    }

    // ---------- power ----------

    property string powerProfile: ""      // stays empty when power-profiles-daemon is not installed

    Process {
        command: ["powerprofilesctl", "get"]
        running: win.visible && shell.settingsPage === "SYSTEM"
        stdout: SplitParser { onRead: line => win.powerProfile = line.trim() }
    }

    function setProfile(name) {
        Quickshell.execDetached(["powerprofilesctl", "set", name])
        powerProfile = name
    }

    function session(cmd) {
        shell.openPanel = ""
        shell.confirmAction = ""
        if (cmd === "lock")
            Quickshell.execDetached(["sh", "-c", "pidof hyprlock || hyprlock"])
        else if (cmd === "logout")
            Quickshell.execDetached(["hyprctl", "dispatch", "exit"])
        else
            Quickshell.execDetached(["systemctl", cmd])
    }

    // ---------- display: night light and monitors ----------

    property bool hasSunset: true         // turns false if hyprsunset is not installed
    property bool nightOn: false          // remembered here: hyprsunset cannot be asked reliably
    property int nightTemp: 4000
    property var monitors: []

    Process {
        command: ["sh", "-c", "command -v hyprsunset >/dev/null 2>&1"]
        running: win.visible && shell.settingsPage === "DISPLAY"
        onExited: (code, status) => win.hasSunset = (code === 0)
    }

    // starts the hyprsunset daemon if it is not running, then sets the colour temperature
    function setNight(on, kelvin) {
        nightOn = on
        if (kelvin > 0)
            nightTemp = kelvin
        Quickshell.execDetached(["sh", "-c", on
            ? 'pgrep -x hyprsunset >/dev/null || { setsid -f hyprsunset >/dev/null 2>&1; sleep 0.5; }; hyprctl hyprsunset temperature "$1"'
            : 'hyprctl hyprsunset identity',
            "sh", String(nightTemp)])
    }

    // refresh rates this monitor supports at its current resolution, highest first
    function ratesFor(m) {
        var seen = {}
        var out = []
        var modes = m.availableModes || []
        for (var i = 0; i < modes.length; i++) {
            var r = modes[i].match(/^(\d+)x(\d+)@([\d.]+)Hz$/)
            if (!r || parseInt(r[1]) !== m.width || parseInt(r[2]) !== m.height)
                continue
            var key = parseFloat(r[3]).toFixed(2)
            if (seen[key])
                continue
            seen[key] = true
            out.push(key)
        }
        out.sort((a, b) => parseFloat(b) - parseFloat(a))
        return out
    }

    function loadMonitors() {
        if (!monitorProc.running)
            monitorProc.running = true
    }

    Process {
        id: monitorProc
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    win.monitors = JSON.parse(text).map(m => ({
                        name: m.name,
                        width: m.width,
                        height: m.height,
                        x: m.x,
                        y: m.y,
                        scale: m.scale,
                        refresh: m.refreshRate,
                        rates: win.ratesFor(m)
                    }))
                } catch (e) {
                    win.monitors = []
                }
            }
        }
    }

    // keeps the list fresh while the Display page is open (also picks up plugged-in monitors)
    Timer {
        interval: 2000
        repeat: true
        triggeredOnStart: true
        running: win.visible && shell.settingsPage === "DISPLAY"
        onTriggered: win.loadMonitors()
    }

    // Changes only the refresh rate: same resolution, position and scale.
    // Hyprland uses a Lua config here, so this goes through hyprctl eval (hyprctl keyword does not work).
    // It lasts until Hyprland reloads its config.
    function setRefresh(m, rate) {
        if (!/^[A-Za-z0-9_-]+$/.test(m.name) || !/^[0-9.]+$/.test(rate))
            return

        var lua = 'hl.monitor({ output = "' + m.name + '", mode = "' + m.width + "x" + m.height + "@" + rate +
                  '", position = "' + m.x + "x" + m.y + '", scale = ' + m.scale + ' })'
        Quickshell.execDetached(["hyprctl", "eval", lua])

        // show the new rate right away; the next poll confirms it
        monitors = monitors.map(x => x.name === m.name
                                ? Object.assign({}, x, { refresh: parseFloat(rate) }) : x)
    }

    // ---------- pages and sidebar search ----------

    readonly property var pages: [
        { key: "HOME",          title: "Overview",      group: "",             words: "home summary dashboard" },
        { key: "WI-FI",         title: "Wi-Fi",         group: "Connectivity", words: "wifi wireless network internet" },
        { key: "BLUETOOTH",     title: "Bluetooth",     group: "Connectivity", words: "devices pair headphones" },
        { key: "SOUND",         title: "Sound",         group: "Device",       words: "audio volume speaker microphone output input mute" },
        { key: "DISPLAY",       title: "Display",       group: "Device",       words: "brightness screen" },
        { key: "SYSTEM",        title: "Power",         group: "Device",       words: "battery shutdown restart sleep lock logout profile performance" },
        { key: "NOTIFICATIONS", title: "Notifications", group: "Desktop",      words: "dnd do not disturb swaync" },
        { key: "CLIPBOARD",     title: "Clipboard",     group: "Desktop",      words: "history copy paste" },
        { key: "SCREENSHOT",    title: "Screenshot",    group: "Desktop",      words: "capture grim area" },
        { key: "PACKAGES",      title: "Packages",      group: "Software",     words: "pacman install remove apps software store" },
        { key: "UPDATE",        title: "Updates",       group: "Software",     words: "upgrade yay aur pacman" },
        { key: "ABOUT",         title: "About",         group: "System",       words: "info kernel hostname cpu memory disk os" }
    ]

    property string query: ""

    // flat list for the sidebar: group headers and pages (headers are hidden while searching)
    readonly property var sideModel: {
        var q = query.trim().toLowerCase()
        var out = []
        var last = ""
        for (var i = 0; i < pages.length; i++) {
            var p = pages[i]
            if (q !== "" && (p.title + " " + p.words).toLowerCase().indexOf(q) < 0)
                continue
            if (q === "" && p.group !== "" && p.group !== last)
                out.push({ kind: "header", title: p.group, key: "" })
            if (q === "")
                last = p.group
            out.push({ kind: "page", title: p.title, key: p.key })
        }
        return out
    }

    function pageTitle() {
        for (var i = 0; i < pages.length; i++) {
            if (pages[i].key === shell.settingsPage) return pages[i].title
        }
        return ""
    }

    function openFirstMatch() {
        for (var i = 0; i < sideModel.length; i++) {
            if (sideModel[i].kind === "page") {
                shell.settingsPage = sideModel[i].key
                shell.confirmAction = ""
                searchInput.text = ""
                return
            }
        }
    }

    // click outside the window to close
    MouseArea {
        anchors.fill: parent
        onClicked: shell.openPanel = ""
    }

    Rectangle {
        id: panel

        property real appear: win.visible ? 1 : 0
        Behavior on appear { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

        anchors.centerIn: parent
        width: 1000
        height: 660
        radius: 16
        color: shell.black
        border.color: shell.border
        border.width: 1
        opacity: appear
        scale: 0.97 + 0.03 * appear

        focus: true
        Keys.onEscapePressed: shell.openPanel = ""

        MouseArea { anchors.fill: parent }   // stops clicks closing the window

        // ---------- sidebar ----------

        Rectangle {
            x: 1; y: 1
            width: win.sidebarW - 1
            height: parent.height - 2
            radius: 15
            color: win.sidebarColor
        }
        Rectangle {                           // squares off the sidebar's right side
            x: win.sidebarW - 20; y: 1
            width: 20
            height: parent.height - 2
            color: win.sidebarColor
        }
        Rectangle { x: win.sidebarW; y: 1; width: 1; height: parent.height - 2; color: shell.border }

        // who you are: the same crooked stamp as the bar
        Item {
            x: 22
            y: 22
            width: 34
            height: 34
            rotation: -6

            Rectangle {
                anchors.fill: parent
                radius: 8
                color: "transparent"
                border.width: 2
                border.color: shell.accent
            }
            Text {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 1
                text: "प"
                color: shell.accent
                font.pixelSize: 21
                font.bold: true
            }
        }

        Column {
            x: 68
            y: 22
            spacing: 2

            Text {
                text: win.info("user")
                color: shell.white
                font.family: Theme.ui
                font.pixelSize: 15
                font.weight: Font.DemiBold
            }
            Text {
                text: "Control center"
                color: shell.grey
                font.family: Theme.ui
                font.pixelSize: 11
            }
        }

        // search
        Rectangle {
            x: 16
            y: 76
            width: win.sidebarW - 32
            height: 34
            radius: 8
            color: Theme.surface
            border.color: searchInput.activeFocus ? Theme.red : Theme.line

            TextInput {
                id: searchInput
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                color: Theme.paper
                selectionColor: Theme.redDim
                font.family: Theme.ui
                font.pixelSize: 13

                onTextChanged: win.query = text
                onAccepted: win.openFirstMatch()
                Keys.onEscapePressed: event => {
                    if (text.length > 0) {
                        text = ""
                        event.accepted = true
                    } else {
                        event.accepted = false
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: searchInput.text.length === 0
                    text: "Search settings"
                    color: Theme.dim
                    font.family: Theme.ui
                    font.pixelSize: 13
                }
            }
        }

        ListView {
            x: 12
            y: 122
            width: win.sidebarW - 24
            height: parent.height - 122 - 16
            clip: true
            spacing: 2
            boundsBehavior: Flickable.StopAtBounds
            model: win.sideModel

            Text {
                parent: ListView.view
                anchors.centerIn: parent
                visible: win.sideModel.length === 0
                text: "No settings found"
                color: Theme.dim
                font.family: Theme.ui
                font.pixelSize: 12
            }

            delegate: Item {
                id: entry
                required property var modelData

                width: ListView.view.width
                height: modelData.kind === "header" ? 32 : 36

                Text {
                    visible: entry.modelData.kind === "header"
                    x: 14
                    y: 12
                    text: entry.modelData.title.toUpperCase()
                    color: Theme.dim
                    font.family: Theme.ui
                    font.pixelSize: 10
                    font.letterSpacing: 1.2
                }

                SideItem {
                    visible: entry.modelData.kind === "page"
                    width: parent.width
                    height: 36
                    label: entry.modelData.title
                    active: shell.settingsPage === entry.modelData.key
                    onClicked: {
                        shell.settingsPage = entry.modelData.key
                        shell.confirmAction = ""
                    }
                }
            }
        }

        // ---------- header ----------

        Text {
            x: win.sidebarW + 28
            y: 20
            text: win.pageTitle()
            color: shell.white
            font.family: Theme.head
            font.pixelSize: 28
            font.letterSpacing: 1
            font.capitalization: Font.AllUppercase
        }

        Rectangle { x: win.sidebarW + 30; y: 58; width: 28; height: 2; color: shell.accent }

        Btn {
            anchors { top: parent.top; right: parent.right; margins: 22 }
            width: 70
            label: "Close"
            onClicked: shell.openPanel = ""
        }

        // ---------- pages ----------

        Item {
            id: content
            x: win.sidebarW + 28
            y: 84
            width: parent.width - win.sidebarW - 28 - 28
            height: parent.height - 84 - 24

            // pages ease in when you switch
            ParallelAnimation {
                id: pageFade
                NumberAnimation { target: content; property: "opacity"; from: 0; to: 1; duration: 170 }
                NumberAnimation { target: content; property: "y"; from: 94; to: 84; duration: 190; easing.type: Easing.OutCubic }
            }

            Connections {
                target: win.shell
                function onSettingsPageChanged() { pageFade.restart() }
            }

            // OVERVIEW
            Column {
                visible: shell.settingsPage === "HOME"
                width: parent.width
                spacing: 14

                Rectangle {
                    width: parent.width
                    height: 84
                    radius: 12
                    color: Theme.surface
                    border.color: Theme.line

                    Item {
                        x: 20
                        anchors.verticalCenter: parent.verticalCenter
                        width: 46
                        height: 46
                        rotation: -6

                        Rectangle {
                            anchors.fill: parent
                            radius: 11
                            color: "transparent"
                            border.width: 3
                            border.color: shell.accent
                        }
                        Text {
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: 2
                            text: "प"
                            color: shell.accent
                            font.pixelSize: 28
                            font.bold: true
                        }
                    }

                    Column {
                        x: 86
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 5

                        Text {
                            text: win.greeting() + (win.about.user ? ", " + win.about.user : "")
                            color: shell.white
                            font.family: Theme.ui
                            font.pixelSize: 20
                            font.weight: Font.DemiBold
                        }
                        Text {
                            text: win.info("os") + "   ·   up " + shell.uptimeText
                            color: shell.grey
                            font.family: Theme.ui
                            font.pixelSize: 12
                        }
                    }

                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 22
                        anchors.verticalCenter: parent.verticalCenter
                        text: Qt.formatDate(shell.now, "ddd d MMM")
                        color: shell.grey
                        font.family: Theme.mono
                        font.pixelSize: 13
                    }
                }

                Row {
                    spacing: 10

                    Tile {
                        width: (parent.parent.width - 30) / 4
                        title: "Wi-Fi"
                        subtitle: Networking.wifiEnabled ? win.wifiName : "Off"
                        active: Networking.wifiEnabled
                        onClicked: Networking.wifiEnabled = !Networking.wifiEnabled
                    }

                    Tile {
                        width: (parent.parent.width - 30) / 4
                        title: "Bluetooth"
                        subtitle: !win.bluetoothOn ? "Off"
                                  : win.connectedBluetooth() !== "" ? win.connectedBluetooth() : "On"
                        active: win.bluetoothOn
                        onClicked: if (Bluetooth.defaultAdapter)
                            Bluetooth.defaultAdapter.enabled = !Bluetooth.defaultAdapter.enabled
                    }

                    Tile {
                        width: (parent.parent.width - 30) / 4
                        title: "Do not disturb"
                        subtitle: shell.dnd ? "On" : "Off"
                        active: shell.dnd
                        onClicked: Quickshell.execDetached(["swaync-client", "-d", "-sw"])
                    }

                    Tile {
                        width: (parent.parent.width - 30) / 4
                        title: "Sound"
                        subtitle: win.muted ? "Muted" : "Volume " + Math.round(win.volume * 100) + "%"
                        active: !win.muted
                        onClicked: if (win.sink && win.sink.audio)
                            win.sink.audio.muted = !win.sink.audio.muted
                    }
                }

                Card {
                    width: parent.width
                    title: "Quick controls"

                    Row {
                        spacing: 24

                        Slide {
                            width: (parent.parent.width - 24) / 2
                            label: "Volume"
                            value: win.volume
                            onMoved: v => shell.setVolume(v)
                        }

                        Slide {
                            width: (parent.parent.width - 24) / 2
                            label: "Brightness"
                            value: shell.brightness / 100
                            onMoved: v => shell.setBrightness(v)
                        }
                    }
                }

                Row {
                    spacing: 10

                    StatCard { width: (parent.parent.width - 30) / 4; title: "Processor"; value: shell.cpuUsage / 100 }
                    StatCard { width: (parent.parent.width - 30) / 4; title: "Memory";    value: shell.ramUsage / 100 }
                    StatCard { width: (parent.parent.width - 30) / 4; title: "Storage";   value: shell.diskUsage / 100 }
                    StatCard { width: (parent.parent.width - 30) / 4; title: "Battery";   value: win.battery; lowIsBad: true }
                }
            }

            // SOUND
            Column {
                visible: shell.settingsPage === "SOUND"
                width: parent.width
                spacing: 14

                Card {
                    width: parent.width
                    title: "Output"

                    Flow {
                        width: parent.width
                        spacing: 8

                        Repeater {
                            model: win.outputs

                            Btn {
                                required property var modelData
                                width: 210
                                label: win.deviceName(modelData, "Device")
                                active: !!(win.sink && modelData.id === win.sink.id)
                                onClicked: Pipewire.preferredDefaultAudioSink = modelData
                            }
                        }
                    }

                    Text {
                        visible: win.outputs.length === 0
                        text: "No output device"
                        color: shell.grey
                        font.family: Theme.ui
                        font.pixelSize: 11
                    }

                    Slide {
                        width: parent.width
                        label: "Volume"
                        value: win.volume
                        onMoved: v => shell.setVolume(v)
                    }

                    ToggleSwitch {
                        width: parent.width
                        label: "Mute output"
                        checked: win.muted
                        onToggled: if (win.sink && win.sink.audio)
                            win.sink.audio.muted = !win.sink.audio.muted
                    }
                }

                Card {
                    width: parent.width
                    title: "Input"

                    Flow {
                        width: parent.width
                        spacing: 8

                        Repeater {
                            model: win.inputs

                            Btn {
                                required property var modelData
                                width: 210
                                label: win.deviceName(modelData, "Device")
                                active: !!(win.mic && modelData.id === win.mic.id)
                                onClicked: Pipewire.preferredDefaultAudioSource = modelData
                            }
                        }
                    }

                    Text {
                        visible: win.inputs.length === 0
                        text: "No input device"
                        color: shell.grey
                        font.family: Theme.ui
                        font.pixelSize: 11
                    }

                    Slide {
                        width: parent.width
                        label: "Microphone"
                        value: win.micVolume
                        onMoved: v => { if (win.mic && win.mic.audio) win.mic.audio.volume = v }
                    }

                    ToggleSwitch {
                        width: parent.width
                        label: "Mute microphone"
                        checked: win.micMuted
                        onToggled: if (win.mic && win.mic.audio)
                            win.mic.audio.muted = !win.mic.audio.muted
                    }
                }
            }

            // DISPLAY
            Column {
                visible: shell.settingsPage === "DISPLAY"
                width: parent.width
                spacing: 14

                Card {
                    width: parent.width
                    title: "Brightness"

                    Slide {
                        width: parent.width
                        label: "Screen"
                        value: shell.brightness / 100
                        onMoved: v => shell.setBrightness(v)
                    }

                    Row {
                        spacing: 10

                        Repeater {
                            model: [0.25, 0.5, 0.75, 1]

                            Btn {
                                required property real modelData
                                width: 100
                                label: Math.round(modelData * 100) + "%"
                                onClicked: shell.setBrightness(modelData)
                            }
                        }
                    }
                }

                Card {
                    width: parent.width
                    title: "Night light"

                    ToggleSwitch {
                        visible: win.hasSunset
                        width: parent.width
                        label: "Night light"
                        sub: win.nightOn ? "On  ·  " + win.nightTemp + " K" : "Off"
                        checked: win.nightOn
                        onToggled: win.setNight(!win.nightOn, 0)
                    }

                    Row {
                        visible: win.hasSunset
                        spacing: 10

                        Repeater {
                            model: [
                                { label: "Soft",      kelvin: 5000 },
                                { label: "Warm",      kelvin: 4000 },
                                { label: "Very warm", kelvin: 3000 }
                            ]

                            Btn {
                                required property var modelData
                                width: 140
                                label: modelData.label
                                active: win.nightOn && win.nightTemp === modelData.kelvin
                                onClicked: win.setNight(true, modelData.kelvin)
                            }
                        }
                    }

                    Text {
                        visible: !win.hasSunset
                        text: "Night light needs hyprsunset:  sudo pacman -S hyprsunset"
                        color: shell.grey
                        font.family: Theme.ui
                        font.pixelSize: 12
                    }
                }

                Card {
                    width: parent.width
                    title: "Monitors"

                    Column {
                        width: parent.width

                        Repeater {
                            model: win.monitors

                            Column {
                                id: mon
                                required property var modelData
                                required property int index
                                width: parent.width
                                spacing: 8

                                InfoRow {
                                    width: parent.width
                                    label: mon.modelData.name
                                    value: mon.modelData.width + "x" + mon.modelData.height + " @ " +
                                           Math.round(mon.modelData.refresh) + " Hz  ·  scale " +
                                           (Math.round(mon.modelData.scale * 100) / 100)
                                    last: mon.modelData.rates.length > 1 ||
                                          mon.index === win.monitors.length - 1
                                }

                                Row {
                                    visible: mon.modelData.rates.length > 1
                                    spacing: 8

                                    Repeater {
                                        model: mon.modelData.rates

                                        Btn {
                                            required property string modelData
                                            width: 96
                                            height: 30
                                            label: parseFloat(modelData) + " Hz"
                                            active: Math.abs(mon.modelData.refresh - parseFloat(modelData)) < 0.03
                                            onClicked: win.setRefresh(mon.modelData, modelData)
                                        }
                                    }
                                }

                                Item { width: 1; height: 6 }
                            }
                        }
                    }

                    Text {
                        visible: win.monitors.some(m => m.rates.length > 1)
                        text: "Refresh rate changes last until Hyprland reloads. To keep one, set it in hyprland.lua."
                        color: shell.grey
                        font.family: Theme.ui
                        font.pixelSize: 11
                    }

                    Text {
                        visible: win.monitors.length === 0
                        text: "No monitor information available"
                        color: shell.grey
                        font.family: Theme.ui
                        font.pixelSize: 12
                    }
                }
            }

            // WI-FI
            Column {
                visible: shell.settingsPage === "WI-FI"
                width: parent.width
                spacing: 14

                Card {
                    width: parent.width
                    title: "Wi-Fi"

                    ToggleSwitch {
                        width: parent.width
                        label: "Wi-Fi"
                        sub: Networking.wifiEnabled ? win.wifiName : "Off"
                        checked: Networking.wifiEnabled
                        onToggled: Networking.wifiEnabled = !Networking.wifiEnabled
                    }
                }

                Card {
                    width: parent.width
                    title: "Networks  (click one to connect)"

                    ListView {
                        id: wifiList
                        width: parent.width
                        height: shell.selectedNetwork ? 120 : 270
                        clip: true
                        spacing: 6
                        boundsBehavior: Flickable.StopAtBounds

                        // connected first, then saved, then signal strength
                        model: ScriptModel {
                            values: shell.wifiDevice
                                ? [...shell.wifiDevice.networks.values].sort((a, b) =>
                                    (b.connected - a.connected) ||
                                    (b.known - a.known) ||
                                    (Math.round(b.signalStrength * 4) -
                                     Math.round(a.signalStrength * 4)) ||
                                    a.name.localeCompare(b.name))
                                : []
                        }

                        Text {
                            parent: wifiList
                            anchors.centerIn: parent
                            visible: wifiList.count === 0
                            text: Networking.wifiEnabled ? "Scanning..." : "Wi-Fi is off"
                            color: Theme.dim
                            font.family: Theme.ui
                            font.pixelSize: 12
                        }

                        delegate: Rectangle {
                            id: ap
                            required property var modelData

                            width: wifiList.width
                            height: 46
                            radius: 10
                            color: modelData.connected ? Theme.redWash
                                 : apArea.containsMouse ? Theme.hover : Theme.raised
                            border.color: modelData.connected ? Theme.redDim : Theme.line
                            Behavior on color { ColorAnimation { duration: 110 } }

                            Column {
                                x: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2

                                Text {
                                    width: ap.width - 120
                                    elide: Text.ElideRight
                                    text: ap.modelData.name
                                    color: Theme.paper
                                    font.family: Theme.ui
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }

                                Text {
                                    text: ap.modelData.connected ? "Connected"
                                        : ap.modelData.stateChanging ? "Connecting..."
                                        : ap.modelData.known ? "Saved"
                                        : ap.modelData.security === WifiSecurityType.Open ? "Open" : "Secured"
                                    color: ap.modelData.connected ? Theme.red : Theme.grey
                                    font.family: Theme.ui
                                    font.pixelSize: 11
                                }
                            }

                            // signal bars
                            Row {
                                anchors {
                                    right: parent.right
                                    rightMargin: 16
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
                                        color: ap.modelData.stateChanging ? Theme.grey
                                             : ap.modelData.signalStrength > index * 0.25
                                               ? Theme.red : Theme.line
                                    }
                                }
                            }

                            MouseArea {
                                id: apArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: shell.selectNetwork(ap.modelData)
                            }
                        }
                    }

                    // password for the network you picked
                    Rectangle {
                        width: parent.width
                        height: 36
                        radius: 9
                        color: Theme.surface
                        border.color: wifiPassInput.activeFocus ? Theme.red : Theme.line
                        visible: shell.selectedNetwork !== null

                        TextInput {
                            id: wifiPassInput
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            verticalAlignment: TextInput.AlignVCenter
                            clip: true
                            color: Theme.paper
                            font.family: Theme.ui
                            font.pixelSize: 13
                            echoMode: TextInput.Password
                            passwordCharacter: "*"

                            text: shell.wifiPassword
                            onTextChanged: shell.wifiPassword = text
                            onVisibleChanged: if (visible) forceActiveFocus()
                            onAccepted: shell.connectWithPassword()

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: wifiPassInput.text.length === 0
                                text: "Password"
                                color: Theme.dim
                                font.family: Theme.ui
                                font.pixelSize: 13
                            }
                        }
                    }

                    Row {
                        width: parent.width
                        spacing: 8
                        visible: shell.selectedNetwork !== null

                        Btn {
                            width: parent.width - 108
                            label: "Connect"
                            active: true
                            onClicked: shell.connectWithPassword()
                        }

                        Btn {
                            width: 100
                            label: "Cancel"
                            onClicked: {
                                shell.cancelPassword()
                                shell.networkMessage = ""
                            }
                        }
                    }

                    Text {
                        visible: shell.networkMessage.length > 0
                        text: shell.networkMessage
                        color: Theme.grey
                        font.family: Theme.ui
                        font.pixelSize: 11
                    }
                }
            }

            // BLUETOOTH
            Column {
                visible: shell.settingsPage === "BLUETOOTH"
                width: parent.width
                spacing: 14

                Card {
                    width: parent.width
                    title: "Bluetooth"

                    ToggleSwitch {
                        width: parent.width
                        label: "Bluetooth"
                        sub: win.bluetoothOn ? "On" : "Off"
                        checked: win.bluetoothOn
                        onToggled: if (Bluetooth.defaultAdapter)
                            Bluetooth.defaultAdapter.enabled = !Bluetooth.defaultAdapter.enabled
                    }

                    ToggleSwitch {
                        width: parent.width
                        label: "Scan for devices"
                        sub: !win.bluetoothOn ? "Turn Bluetooth on first"
                             : win.scanning ? "Scanning..." : "Off"
                        checked: win.scanning
                        onToggled: win.setScan(!win.scanning)
                    }
                }

                Card {
                    width: parent.width
                    title: "Devices  (click to connect, pair or disconnect)"

                    ListView {
                        id: btList
                        width: parent.width
                        height: 240
                        clip: true
                        spacing: 8
                        boundsBehavior: Flickable.StopAtBounds

                        // connected first, then paired, then new devices.
                        // Unnamed new devices (just a MAC address) are hidden.
                        model: ScriptModel {
                            values: [...Bluetooth.devices.values]
                                .filter(d => d.connected || d.paired ||
                                             !/^([0-9A-F]{2}-){5}[0-9A-F]{2}$/i.test(d.name))
                                .sort((a, b) =>
                                    (b.connected - a.connected) ||
                                    (b.paired - a.paired) ||
                                    a.name.localeCompare(b.name))
                        }

                        Text {
                            parent: btList
                            anchors.centerIn: parent
                            visible: btList.count === 0
                            text: !win.bluetoothOn ? "Bluetooth is off"
                                : win.scanning ? "Looking for devices..."
                                : "No devices. Turn on scanning to find some."
                            color: Theme.dim
                            font.family: Theme.ui
                            font.pixelSize: 12
                        }

                        delegate: Tile {
                            id: dev
                            required property var modelData
                            property bool connectAfterPair: false

                            width: ListView.view.width
                            height: 52
                            title: modelData.name
                            subtitle: modelData.connected
                                      ? "Connected" + (modelData.batteryAvailable
                                                       ? "  ·  " + Math.round(modelData.battery * 100) + "%" : "")
                                      : modelData.pairing ? "Pairing..."
                                      : modelData.paired ? "Paired" : "New device"
                            active: modelData.connected
                            onClicked: {
                                if (modelData.connected) {
                                    modelData.disconnect()
                                } else if (modelData.paired) {
                                    modelData.connect()
                                } else if (!modelData.pairing) {
                                    connectAfterPair = true
                                    modelData.pair()
                                }
                            }

                            // connect straight after a pairing that you started here
                            Connections {
                                target: dev.modelData
                                ignoreUnknownSignals: true
                                function onPairedChanged() {
                                    if (dev.connectAfterPair && dev.modelData.paired) {
                                        dev.connectAfterPair = false
                                        dev.modelData.connect()
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        text: "Pairing works for devices that need no PIN, like most headphones and speakers"
                        color: shell.grey
                        font.family: Theme.ui
                        font.pixelSize: 11
                    }
                }
            }

            // NOTIFICATIONS
            Column {
                visible: shell.settingsPage === "NOTIFICATIONS"
                width: parent.width
                spacing: 14

                Card {
                    width: parent.width
                    title: "Notifications"

                    ToggleSwitch {
                        width: parent.width
                        label: "Do not disturb"
                        sub: "Hide pop-ups and keep them in the panel"
                        checked: shell.dnd
                        onToggled: Quickshell.execDetached(["swaync-client", "-d", "-sw"])
                    }

                    Row {
                        spacing: 10

                        Btn {
                            width: 180
                            label: "Clear all"
                            onClicked: Quickshell.execDetached(["swaync-client", "-C", "-sw"])
                        }

                        Btn {
                            width: 180
                            label: "Open panel"
                            onClicked: {
                                shell.openPanel = ""
                                Quickshell.execDetached(["swaync-client", "-t", "-sw"])
                            }
                        }
                    }
                }
            }

            // CLIPBOARD
            Column {
                visible: shell.settingsPage === "CLIPBOARD"
                width: parent.width
                spacing: 14

                Card {
                    width: parent.width
                    title: "History  (click an item to copy it again)"

                    Btn {
                        width: 180
                        label: "Clear history"
                        onClicked: {
                            Quickshell.execDetached(["cliphist", "wipe"])
                            shell.clipItems = []
                        }
                    }

                    Text {
                        visible: shell.clipItems.length === 0
                        text: "Nothing here yet (needs cliphist and wl-clipboard)"
                        color: shell.grey
                        font.family: Theme.ui
                        font.pixelSize: 11
                    }

                    ListView {
                        width: parent.width
                        height: 300
                        clip: true
                        spacing: 6
                        boundsBehavior: Flickable.StopAtBounds
                        model: shell.clipItems

                        delegate: Btn {
                            required property var modelData
                            width: ListView.view.width
                            height: 32
                            label: modelData.text
                            onClicked: {
                                Quickshell.execDetached(["sh", "-c",
                                    'cliphist decode "$1" | wl-copy', "sh", modelData.id])
                                shell.openPanel = ""
                            }
                        }
                    }
                }
            }

            // SCREENSHOT
            Column {
                visible: shell.settingsPage === "SCREENSHOT"
                width: parent.width
                spacing: 14

                Card {
                    width: parent.width
                    title: "Capture"

                    Text {
                        text: "Saved to ~/Pictures/Screenshots and copied to the clipboard"
                        color: shell.grey
                        font.family: Theme.ui
                        font.pixelSize: 11
                    }

                    Row {
                        spacing: 10

                        Btn {
                            width: 180
                            label: "Full screen"
                            onClicked: shell.takeScreenshot(false)
                        }

                        Btn {
                            width: 180
                            label: "Select area"
                            onClicked: shell.takeScreenshot(true)
                        }

                        Btn {
                            width: 180
                            label: "Open folder"
                            onClicked: {
                                shell.openPanel = ""
                                Quickshell.execDetached(["sh", "-c",
                                    'mkdir -p "$HOME/Pictures/Screenshots"; xdg-open "$HOME/Pictures/Screenshots"'])
                            }
                        }
                    }
                }
            }

            // UPDATES
            Column {
                visible: shell.settingsPage === "UPDATE"
                width: parent.width
                spacing: 14

                Card {
                    width: parent.width
                    title: "Waiting"

                    Row {
                        spacing: 60

                        Column {
                            spacing: 4
                            Text {
                                text: shell.pacmanUpdates
                                color: shell.accent
                                font.family: Theme.ui
                                font.pixelSize: 26
                                font.bold: true
                            }
                            Text {
                                text: "Pacman"
                                color: shell.grey
                                font.family: Theme.ui
                                font.pixelSize: 10
                            }
                        }

                        Column {
                            spacing: 4
                            Text {
                                text: shell.aurUpdates
                                color: shell.accent
                                font.family: Theme.ui
                                font.pixelSize: 26
                                font.bold: true
                            }
                            Text {
                                text: "AUR"
                                color: shell.grey
                                font.family: Theme.ui
                                font.pixelSize: 10
                            }
                        }
                    }
                }

                Card {
                    width: parent.width
                    title: "Install updates"

                    Btn {
                        width: 300
                        label: "Update all (pacman + AUR)"
                        onClicked: shell.runUpdate("yay -Syu")
                    }

                    Btn {
                        width: 300
                        label: "Pacman only"
                        onClicked: shell.runUpdate("sudo pacman -Syu")
                    }

                    Btn {
                        width: 300
                        label: "AUR / yay only"
                        onClicked: shell.runUpdate("yay -Sua")
                    }

                    Text {
                        text: "Opens a terminal so you can enter your password"
                        color: shell.grey
                        font.family: Theme.ui
                        font.pixelSize: 11
                    }
                }
            }

            // PACKAGES
            PackagesPage {
                shell: win.shell
                visible: shell.settingsPage === "PACKAGES"
                width: parent.width
                height: parent.height
            }

            // POWER
            Column {
                visible: shell.settingsPage === "SYSTEM"
                width: parent.width
                spacing: 14

                Card {
                    width: parent.width
                    title: "Battery"

                    Slide {
                        width: parent.width
                        interactive: false
                        label: UPower.onBattery ? "On battery" : "Plugged in"
                        value: win.battery
                    }

                    Text {
                        text: "Uptime  " + shell.uptimeText
                        color: shell.grey
                        font.family: Theme.ui
                        font.pixelSize: 11
                    }
                }

                Card {
                    visible: win.powerProfile !== ""
                    width: parent.width
                    title: "Power mode"

                    Row {
                        spacing: 10

                        Repeater {
                            model: [
                                { label: "Power saver",  value: "power-saver" },
                                { label: "Balanced",     value: "balanced" },
                                { label: "Performance",  value: "performance" }
                            ]

                            Btn {
                                required property var modelData
                                width: (parent.parent.width - 20) / 3
                                label: modelData.label
                                active: win.powerProfile === modelData.value
                                onClicked: win.setProfile(modelData.value)
                            }
                        }
                    }
                }

                Card {
                    width: parent.width
                    title: "Session"

                    Row {
                        spacing: 10

                        Repeater {
                            model: [
                                { label: "Lock",     command: "lock",     confirm: false },
                                { label: "Log out",  command: "logout",   confirm: true },
                                { label: "Sleep",    command: "suspend",  confirm: false },
                                { label: "Restart",  command: "reboot",   confirm: true },
                                { label: "Shut down", command: "poweroff", confirm: true }
                            ]

                            Btn {
                                required property var modelData
                                width: (parent.parent.width - 40) / 5
                                active: shell.confirmAction === modelData.command
                                label: active ? "Sure?" : modelData.label
                                onClicked: {
                                    if (modelData.confirm && !active) {
                                        shell.confirmAction = modelData.command
                                        return
                                    }
                                    win.session(modelData.command)
                                }
                            }
                        }
                    }
                }
            }

            // ABOUT
            Column {
                visible: shell.settingsPage === "ABOUT"
                width: parent.width
                spacing: 14

                Card {
                    width: parent.width
                    title: "This computer"

                    Column {
                        width: parent.width

                        InfoRow { width: parent.width; label: "Device name";      value: win.info("host") }
                        InfoRow { width: parent.width; label: "Operating system"; value: win.info("os") }
                        InfoRow { width: parent.width; label: "Kernel";           value: win.info("kernel") }
                        InfoRow { width: parent.width; label: "Processor";        value: win.info("cpu") }
                        InfoRow { width: parent.width; label: "Memory";           value: win.info("mem") }
                        InfoRow { width: parent.width; label: "Storage";          value: win.info("disk") }
                        InfoRow { width: parent.width; label: "Uptime";           value: shell.uptimeText }
                        InfoRow { width: parent.width; label: "Desktop";          value: "Hyprland + Quickshell"; last: true }
                    }
                }
            }
        }
    }
}
