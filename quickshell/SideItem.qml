import QtQuick

// One entry in the control center sidebar
Item {
    id: item

    property string label: ""
    property bool active: false
    signal clicked()

    width: 176
    height: 38

    Rectangle {
        anchors.fill: parent
        radius: 8
        color: item.active ? "#132a1d" : area.containsMouse ? "#111512" : "transparent"
        Behavior on color { ColorAnimation { duration: 120 } }
    }

    Rectangle {
        visible: item.active
        x: 0
        y: 9
        width: 3
        height: 20
        radius: 2
        color: "#3dff8b"
    }

    Text {
        x: 16
        anchors.verticalCenter: parent.verticalCenter
        text: item.label
        color: item.active ? "#3dff8b" : "#e8eee9"
        font.family: "monospace"
        font.pixelSize: 12
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: item.clicked()
    }
}
