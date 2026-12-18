import QtQuick

// A row with a label on the left and an on/off switch on the right
Item {
    id: sw

    property string label: ""
    property string sub: ""
    property bool checked: false
    signal toggled()

    width: 300
    height: 44

    Column {
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3

        Text {
            text: sw.label
            color: "#e8eee9"
            font.family: "monospace"
            font.pixelSize: 12
        }

        Text {
            visible: sw.sub !== ""
            text: sw.sub
            color: "#728078"
            font.family: "monospace"
            font.pixelSize: 10
        }
    }

    Rectangle {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: 42
        height: 22
        radius: 11
        color: sw.checked ? "#3dff8b" : "#202a24"
        Behavior on color { ColorAnimation { duration: 140 } }

        Rectangle {
            y: 3
            x: sw.checked ? 23 : 3
            width: 16
            height: 16
            radius: 8
            color: sw.checked ? "#000000" : "#e8eee9"
            Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: sw.toggled()
    }
}
