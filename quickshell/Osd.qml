import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// The small pill that pops up at the bottom of the screen when volume, microphone or brightness changes.
// It ignores the mouse, so it never gets in the way.
PanelWindow {
    id: osd

    property var shell

    // only show on the monitor you are using
    readonly property bool onThisScreen: Hyprland.focusedMonitor
        ? Hyprland.focusedMonitor.name === screen.name
        : screen === Quickshell.screens[0]

    // not while the control center is open: it already shows these values
    property real appear: shell.osdShown && onThisScreen && shell.openPanel !== "settings" ? 1 : 0
    Behavior on appear { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }

    visible: appear > 0.01

    anchors { bottom: true }
    margins { bottom: 90 }
    implicitWidth: 340
    implicitHeight: 84

    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "palpasa-osd"
    color: "transparent"
    mask: Region {}

    Rectangle {
        id: card
        anchors.fill: parent
        radius: 16
        color: Qt.rgba(0.043, 0.035, 0.035, 0.94)
        border.color: Theme.line
        opacity: osd.appear
        transform: Translate { y: (1 - osd.appear) * 14 }

        readonly property string kind: osd.shell.osdKind
        readonly property real value: osd.shell.osdValue
        readonly property bool muted: osd.shell.osdMuted
        readonly property bool over: kind === "volume" && value > 1.001      // volume boosted past 100%
        readonly property color tint: muted ? Theme.dim : over ? Theme.amber : Theme.red

        Text {
            x: 22
            y: 18
            text: card.kind === "mic" ? "MICROPHONE" : card.kind === "brightness" ? "BRIGHTNESS" : "VOLUME"
            color: Theme.grey
            font.family: Theme.head
            font.pixelSize: 13
            font.letterSpacing: 1.6
        }

        Text {
            anchors.right: parent.right
            anchors.rightMargin: 22
            y: 10
            text: card.muted ? "MUTED" : Math.round(card.value * 100) + "%"
            color: card.muted ? Theme.amber : Theme.paper
            font.family: Theme.mono
            font.pixelSize: 20
            font.bold: true
        }

        Rectangle {
            id: track
            x: 22
            y: parent.height - 28
            width: parent.width - 44
            height: 6
            radius: 3
            color: Theme.line

            Rectangle {
                width: track.width * Math.max(0, Math.min(1, card.value))
                height: parent.height
                radius: 3
                color: card.tint
                Behavior on width { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 120 } }
            }
        }
    }
}
