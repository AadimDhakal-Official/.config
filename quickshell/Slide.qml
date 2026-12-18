import QtQuick

// A labelled bar. Controls (interactive) are red with a handle; read-only meters are grey.
Item {
    id: slide

    property string label: ""
    property real value: 0          // 0 to 1
    property bool interactive: true
    signal moved(real value)

    readonly property real clamped: Math.max(0, Math.min(1, value))

    width: 200
    height: 40

    Text {
        text: slide.label
        color: Theme.grey
        font.family: Theme.ui
        font.pixelSize: 13
    }

    Text {
        anchors.right: parent.right
        text: Math.round(slide.clamped * 100) + "%"
        color: Theme.paper
        font.family: Theme.mono
        font.pixelSize: 12
    }

    Rectangle {
        id: track
        y: 26
        width: parent.width
        height: 6
        radius: 3
        color: Theme.line

        Rectangle {
            width: track.width * slide.clamped
            height: parent.height
            radius: 3
            color: slide.interactive ? Theme.red : Theme.grey
        }

        Rectangle {
            visible: slide.interactive
            width: 16
            height: 16
            radius: 8
            y: -5
            x: Math.max(0, Math.min(track.width - width, track.width * slide.clamped - width / 2))
            color: Theme.paper
        }

        MouseArea {
            anchors { fill: parent; topMargin: -9; bottomMargin: -9 }
            enabled: slide.interactive
            cursorShape: Qt.PointingHandCursor
            onPressed: mouse => slide.moved(Math.max(0, Math.min(1, mouse.x / width)))
            onPositionChanged: mouse => slide.moved(Math.max(0, Math.min(1, mouse.x / width)))
        }
    }
}
