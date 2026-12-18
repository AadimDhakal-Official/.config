import QtQuick

// A large toggle tile with a title and a status line
Rectangle {
    id: tile

    property string title: ""
    property string subtitle: ""
    property bool active: false
    property bool glow: false
    signal clicked()

    width: 200
    height: 64
    radius: 12
    color: active ? "#132a1d" : area.containsMouse ? "#111512" : "#0d110e"
    border.color: active ? "#3dff8b" : "#202a24"
    border.width: 1
    Behavior on color { ColorAnimation { duration: 120 } }

    Repeater {
        model: 3

        Rectangle {
            required property int index
            z: -1
            visible: tile.glow
            anchors.fill: parent
            anchors.margins: -2 * (index + 1)
            radius: tile.radius + 2 * (index + 1)
            color: "transparent"
            border.width: 2
            border.color: Qt.rgba(0.24, 1, 0.55, 0.35 - index * 0.1)
        }
    }

    Column {
        x: 16
        width: parent.width - 32
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        Text {
            width: parent.width
            elide: Text.ElideRight
            text: tile.title
            color: tile.active ? "#3dff8b" : "#e8eee9"
            font.family: "monospace"
            font.pixelSize: 12
            font.bold: true
        }

        Text {
            width: parent.width
            elide: Text.ElideRight
            text: tile.subtitle
            color: "#728078"
            font.family: "monospace"
            font.pixelSize: 10
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: tile.clicked()
    }
}
