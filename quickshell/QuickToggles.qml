import QtQuick
import Quickshell
import Quickshell.Networking
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire

// Wi-Fi, Bluetooth, Do Not Disturb and Mute buttons, shared by the quick settings and the control center
Grid {
    id: toggles

    property bool dnd: false
    property int buttonWidth: 120

    columns: 2
    spacing: 8

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property bool muted: !!(sink && sink.audio && sink.audio.muted)
    readonly property bool bluetoothOn: !!(Bluetooth.defaultAdapter && Bluetooth.defaultAdapter.enabled)

    Btn {
        width: toggles.buttonWidth
        label: "Wi-Fi"
        active: Networking.wifiEnabled
        onClicked: Networking.wifiEnabled = !Networking.wifiEnabled
    }

    Btn {
        width: toggles.buttonWidth
        label: "Bluetooth"
        active: toggles.bluetoothOn
        onClicked: if (Bluetooth.defaultAdapter)
            Bluetooth.defaultAdapter.enabled = !Bluetooth.defaultAdapter.enabled
    }

    Btn {
        width: toggles.buttonWidth
        label: "Do not disturb"
        active: toggles.dnd
        glow: toggles.dnd
        onClicked: Quickshell.execDetached(["swaync-client", "-d", "-sw"])
    }

    Btn {
        width: toggles.buttonWidth
        label: "Mute"
        active: toggles.muted
        onClicked: if (toggles.sink && toggles.sink.audio)
            toggles.sink.audio.muted = !toggles.sink.audio.muted
    }
}
