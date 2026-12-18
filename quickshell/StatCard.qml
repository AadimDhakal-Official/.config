import QtQuick

// A small meter card: title, big percentage, thin bar. Turns amber when it needs attention.
Rectangle {
    id: card

    property string title: ""
    property real value: 0              // 0 to 1
    property bool lowIsBad: false       // true for battery: amber when nearly empty

    readonly property real clamped: Math.max(0, Math.min(1, value))
    readonly property bool warn: lowIsBad ? clamped < 0.15 : clamped > 0.85

    width: 160
    height: 84
    radius: 12
    color: Theme.surface
    border.color: Theme.line

    Text {
        x: 16
        y: 14
        text: card.title
        color: Theme.grey
        font.family: Theme.ui
        font.pixelSize: 12
    }

    Text {
        id: big
        x: 16
        y: 32
        text: Math.round(card.clamped * 100)
        color: card.warn ? Theme.amber : Theme.paper
        font.family: Theme.mono
        font.pixelSize: 24
        font.bold: true

        Text {
            anchors.left: parent.right
            anchors.leftMargin: 3
            anchors.baseline: parent.baseline
            text: "%"
            color: Theme.grey
            font.family: Theme.mono
            font.pixelSize: 12
        }
    }

    Rectangle {
        id: track
        x: 16
        y: parent.height - 16
        width: parent.width - 32
        height: 4
        radius: 2
        color: Theme.line

        Rectangle {
            width: track.width * card.clamped
            height: parent.height
            radius: 2
            color: card.warn ? Theme.amber : Theme.red
            Behavior on width { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        }
    }
}
