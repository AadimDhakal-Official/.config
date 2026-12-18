import QtQuick

// A toggle tile: title, status line, and a red marker when it is on
Rectangle {
    id: tile

    property string title: ""
    property string subtitle: ""
    property bool active: false
    property bool glow: false      // kept so older code still works; no visual any more
    signal clicked()

    width: 200
    height: 64
    radius: 10
    color: active ? Theme.redWash : area.containsMouse ? Theme.hover : Theme.raised
    border.color: active ? Theme.redDim : Theme.line
    border.width: 1
    Behavior on color { ColorAnimation { duration: 110 } }

    Rectangle {
        visible: tile.active
        x: 0
        y: 14
        width: 3
        height: parent.height - 28
        radius: 2
        color: Theme.red
    }

    Column {
        x: 18
        width: parent.width - 32
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3

        Text {
            width: parent.width
            elide: Text.ElideRight
            text: tile.title
            color: Theme.paper
            font.family: Theme.ui
            font.pixelSize: 14
            font.weight: Font.DemiBold
        }

        Text {
            width: parent.width
            elide: Text.ElideRight
            text: tile.subtitle
            color: Theme.grey
            font.family: Theme.ui
            font.pixelSize: 12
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
