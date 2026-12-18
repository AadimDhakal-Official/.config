import QtQuick
import Quickshell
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

    // ---------- values used by several pages ----------

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var mic: Pipewire.defaultAudioSource
    readonly property real volume: sink && sink.audio ? sink.audio.volume : 0
    readonly property bool muted: !!(sink && sink.audio && sink.audio.muted)
    readonly property real micVolume: mic && mic.audio ? mic.audio.volume : 0
    readonly property bool micMuted: !!(mic && mic.audio && mic.audio.muted)
    readonly property bool bluetoothOn: !!(Bluetooth.defaultAdapter && Bluetooth.defaultAdapter.enabled)
    readonly property real battery: UPower.displayDevice.ready ? UPower.displayDevice.percentage : 0
    readonly property string wifiName: shell.connectedName() === "OFFLINE" ? "Not connected" : shell.connectedName()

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

    readonly property var pages: [
        { key: "HOME",          title: "Overview",      header: "" },
        { key: "SOUND",         title: "Sound",         header: "DEVICES" },
        { key: "DISPLAY",       title: "Display",       header: "" },
        { key: "WI-FI",         title: "Wi-Fi",         header: "" },
        { key: "BLUETOOTH",     title: "Bluetooth",     header: "" },
        { key: "NOTIFICATIONS", title: "Notifications", header: "SYSTEM" },
        { key: "CLIPBOARD",     title: "Clipboard",     header: "" },
        { key: "SCREENSHOT",    title: "Screenshot",    header: "" },
        { key: "UPDATE",        title: "Updates",       header: "" },
        { key: "SYSTEM",        title: "Power",         header: "" }
    ]

    function pageTitle() {
        for (var i = 0; i < pages.length; i++) {
            if (pages[i].key === shell.settingsPage) return pages[i].title
        }
        return ""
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
        width: 880
        height: 600
        radius: 18
        color: shell.black
        border.color: Qt.alpha(shell.accent, 0.35)
        border.width: 1
        opacity: appear
        scale: 0.97 + 0.03 * appear

        focus: true
        Keys.onEscapePressed: shell.openPanel = ""

        MouseArea { anchors.fill: parent }   // stops clicks closing the window

        // ---------- sidebar ----------

        Text {
            x: 24
            y: 24
            text: "CONTROL CENTER"
            color: shell.accent
            font.family: "monospace"
            font.pixelSize: 14
            font.bold: true
        }

        Column {
            x: 20
            y: 70
            spacing: 2

            Repeater {
                model: win.pages

                Item {
                    id: entry
                    required property var modelData

                    width: 176
                    height: (modelData.header !== "" ? 28 : 0) + 38

                    Text {
                        visible: entry.modelData.header !== ""
                        x: 16
                        y: 10
                        text: entry.modelData.header
                        color: shell.grey
                        font.family: "monospace"
                        font.pixelSize: 9
                        font.bold: true
                        font.letterSpacing: 1.5
                    }

                    SideItem {
                        y: entry.modelData.header !== "" ? 28 : 0
                        label: entry.modelData.title
                        active: shell.settingsPage === entry.modelData.key
                        onClicked: {
                            shell.settingsPage = entry.modelData.key
                            shell.confirmAction = ""
                        }
                    }
                }
            }
        }

        Rectangle { x: 216; y: 20; width: 1; height: parent.height - 40; color: shell.border }

        // ---------- header ----------

        Text {
            x: 244
            y: 24
            text: win.pageTitle()
            color: shell.white
            font.family: "monospace"
            font.pixelSize: 20
            font.bold: true
        }

        Btn {
            anchors { top: parent.top; right: parent.right; margins: 22 }
            width: 34
            label: "X"
            onClicked: shell.openPanel = ""
        }

        // ---------- pages ----------

        Item {
            x: 244
            y: 76
            width: parent.width - 244 - 24
            height: parent.height - 76 - 24

            // OVERVIEW
            Column {
                visible: shell.settingsPage === "HOME"
                width: parent.width
                spacing: 14

                Grid {
                    columns: 2
                    spacing: 10

                    Tile {
                        width: (parent.parent.width - 10) / 2
                        title: "Wi-Fi"
                        subtitle: Networking.wifiEnabled ? win.wifiName : "Off"
                        active: Networking.wifiEnabled
                        onClicked: Networking.wifiEnabled = !Networking.wifiEnabled
                    }

                    Tile {
                        width: (parent.parent.width - 10) / 2
                        title: "Bluetooth"
                        subtitle: !win.bluetoothOn ? "Off"
                                  : win.connectedBluetooth() !== "" ? win.connectedBluetooth() : "On"
                        active: win.bluetoothOn
                        onClicked: if (Bluetooth.defaultAdapter)
                            Bluetooth.defaultAdapter.enabled = !Bluetooth.defaultAdapter.enabled
                    }

                    Tile {
                        width: (parent.parent.width - 10) / 2
                        title: "Do not disturb"
                        subtitle: shell.dnd ? "On" : "Off"
                        active: shell.dnd
                        glow: shell.dnd
                        onClicked: Quickshell.execDetached(["swaync-client", "-d", "-sw"])
                    }

                    Tile {
                        width: (parent.parent.width - 10) / 2
                        title: "Sound"
                        subtitle: win.muted ? "Muted" : "Volume " + Math.round(win.volume * 100) + "%"
                        active: !win.muted
                        onClicked: if (win.sink && win.sink.audio)
                            win.sink.audio.muted = !win.sink.audio.muted
                    }
                }

                Card {
                    width: parent.width
                    title: "SOUND AND DISPLAY"

                    Slide {
                        width: parent.width
                        label: "VOLUME"
                        value: win.volume
                        onMoved: v => shell.setVolume(v)
                    }

                    Slide {
                        width: parent.width
                        label: "BRIGHTNESS"
                        value: shell.brightness / 100
                        onMoved: v => shell.setBrightness(v)
                    }
                }

                Card {
                    width: parent.width
                    title: "SYSTEM"

                    Row {
                        spacing: 16

                        Slide { width: (parent.parent.width - 48) / 4; interactive: false; label: "CPU";     value: shell.cpuUsage / 100 }
                        Slide { width: (parent.parent.width - 48) / 4; interactive: false; label: "MEMORY";  value: shell.ramUsage / 100 }
                        Slide { width: (parent.parent.width - 48) / 4; interactive: false; label: "DISK";    value: shell.diskUsage / 100 }
                        Slide { width: (parent.parent.width - 48) / 4; interactive: false; label: "BATTERY"; value: win.battery }
                    }

                    Text {
                        text: "Uptime  " + shell.uptimeText
                        color: shell.grey
                        font.family: "monospace"
                        font.pixelSize: 11
                    }
                }
            }

            // SOUND
            Column {
                visible: shell.settingsPage === "SOUND"
                width: parent.width
                spacing: 14

                Card {
                    width: parent.width
                    title: "OUTPUT"

                    Text {
                        text: win.deviceName(win.sink, "No output device")
                        color: shell.grey
                        font.family: "monospace"
                        font.pixelSize: 11
                    }

                    Slide {
                        width: parent.width
                        label: "VOLUME"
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
                    title: "INPUT"

                    Text {
                        text: win.deviceName(win.mic, "No input device")
                        color: shell.grey
                        font.family: "monospace"
                        font.pixelSize: 11
                    }

                    Slide {
                        width: parent.width
                        label: "MICROPHONE"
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
                    title: "BRIGHTNESS"

                    Slide {
                        width: parent.width
                        label: "SCREEN"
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
            }

            // WI-FI
            Column {
                visible: shell.settingsPage === "WI-FI"
                width: parent.width
                spacing: 14

                Card {
                    width: parent.width
                    title: "WI-FI"

                    ToggleSwitch {
                        width: parent.width
                        label: "Wi-Fi"
                        sub: Networking.wifiEnabled ? win.wifiName : "Off"
                        checked: Networking.wifiEnabled
                        onToggled: Networking.wifiEnabled = !Networking.wifiEnabled
                    }

                    Btn {
                        width: 220
                        label: "CHOOSE NETWORK"
                        onClicked: shell.togglePanel("network", win.screen)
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
                    title: "BLUETOOTH"

                    ToggleSwitch {
                        width: parent.width
                        label: "Bluetooth"
                        sub: win.bluetoothOn ? "On" : "Off"
                        checked: win.bluetoothOn
                        onToggled: if (Bluetooth.defaultAdapter)
                            Bluetooth.defaultAdapter.enabled = !Bluetooth.defaultAdapter.enabled
                    }
                }

                Card {
                    width: parent.width
                    title: "DEVICES  (click to connect or disconnect)"

                    ListView {
                        width: parent.width
                        height: 260
                        clip: true
                        spacing: 8
                        boundsBehavior: Flickable.StopAtBounds
                        model: Bluetooth.devices

                        delegate: Tile {
                            required property var modelData
                            width: ListView.view.width
                            height: 52
                            title: modelData.name
                            subtitle: modelData.connected ? "Connected" : "Not connected"
                            active: modelData.connected
                            onClicked: modelData.connected ? modelData.disconnect()
                                                           : modelData.connect()
                        }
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
                    title: "NOTIFICATIONS"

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
                            label: "CLEAR ALL"
                            onClicked: Quickshell.execDetached(["swaync-client", "-C", "-sw"])
                        }

                        Btn {
                            width: 180
                            label: "OPEN PANEL"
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
                    title: "HISTORY  (click an item to copy it again)"

                    Btn {
                        width: 180
                        label: "CLEAR HISTORY"
                        onClicked: {
                            Quickshell.execDetached(["cliphist", "wipe"])
                            shell.clipItems = []
                        }
                    }

                    Text {
                        visible: shell.clipItems.length === 0
                        text: "Nothing here yet (needs cliphist and wl-clipboard)"
                        color: shell.grey
                        font.family: "monospace"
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
                    title: "CAPTURE"

                    Text {
                        text: "Saved to ~/Pictures/Screenshots and copied to the clipboard"
                        color: shell.grey
                        font.family: "monospace"
                        font.pixelSize: 11
                    }

                    Row {
                        spacing: 10

                        Btn {
                            width: 180
                            label: "FULL SCREEN"
                            onClicked: shell.takeScreenshot(false)
                        }

                        Btn {
                            width: 180
                            label: "SELECT AREA"
                            onClicked: shell.takeScreenshot(true)
                        }

                        Btn {
                            width: 180
                            label: "OPEN FOLDER"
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
                    title: "WAITING"

                    Row {
                        spacing: 60

                        Column {
                            spacing: 4
                            Text {
                                text: shell.pacmanUpdates
                                color: shell.accent
                                font.family: "monospace"
                                font.pixelSize: 26
                                font.bold: true
                            }
                            Text {
                                text: "PACMAN"
                                color: shell.grey
                                font.family: "monospace"
                                font.pixelSize: 10
                            }
                        }

                        Column {
                            spacing: 4
                            Text {
                                text: shell.aurUpdates
                                color: shell.accent
                                font.family: "monospace"
                                font.pixelSize: 26
                                font.bold: true
                            }
                            Text {
                                text: "AUR"
                                color: shell.grey
                                font.family: "monospace"
                                font.pixelSize: 10
                            }
                        }
                    }
                }

                Card {
                    width: parent.width
                    title: "INSTALL UPDATES"

                    Btn {
                        width: 300
                        label: "UPDATE ALL (PACMAN + AUR)"
                        onClicked: shell.runUpdate("yay -Syu")
                    }

                    Btn {
                        width: 300
                        label: "PACMAN ONLY"
                        onClicked: shell.runUpdate("sudo pacman -Syu")
                    }

                    Btn {
                        width: 300
                        label: "AUR / YAY ONLY"
                        onClicked: shell.runUpdate("yay -Sua")
                    }

                    Text {
                        text: "Opens a terminal so you can enter your password"
                        color: shell.grey
                        font.family: "monospace"
                        font.pixelSize: 11
                    }
                }
            }

            // POWER
            Column {
                visible: shell.settingsPage === "SYSTEM"
                width: parent.width
                spacing: 14

                Card {
                    width: parent.width
                    title: "STATUS"

                    Slide {
                        width: parent.width
                        interactive: false
                        label: "BATTERY"
                        value: win.battery
                    }

                    Text {
                        text: "Uptime  " + shell.uptimeText
                        color: shell.grey
                        font.family: "monospace"
                        font.pixelSize: 11
                    }
                }

                Card {
                    width: parent.width
                    title: "POWER"

                    Row {
                        spacing: 10

                        Repeater {
                            model: [
                                { label: "SLEEP",    command: "suspend",  confirm: false },
                                { label: "RESTART",  command: "reboot",   confirm: true },
                                { label: "SHUTDOWN", command: "poweroff", confirm: true }
                            ]

                            Btn {
                                required property var modelData
                                width: 180
                                active: shell.confirmAction === modelData.command
                                label: active ? "CLICK TO CONFIRM" : modelData.label
                                onClicked: {
                                    if (modelData.confirm && !active) {
                                        shell.confirmAction = modelData.command
                                        return
                                    }
                                    shell.openPanel = ""
                                    shell.confirmAction = ""
                                    Quickshell.execDetached(["systemctl", modelData.command])
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
