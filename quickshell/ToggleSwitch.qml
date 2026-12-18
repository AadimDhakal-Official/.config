import QtQuick

// A row with a label on the left and an on/off switch on the right
Item {
    id: sw

    property string label: ""
    property string sub: ""
    property bool checked: false
    signal toggled()

    width: 300
    height: 48

    Column {
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3

        Text {
            text: sw.label
            color: Theme.paper
            font.family: Theme.ui
            font.pixelSize: 14
        }

        Text {
            visible: sw.sub !== ""
            text: sw.sub
            color: Theme.grey
            font.family: Theme.ui
            font.pixelSize: 12
        }
    }

    Rectangle {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: 44
        height: 24
        radius: 12
        color: sw.checked ? Theme.red : Theme.raised
        border.color: sw.checked ? Theme.red : Theme.line
        Behavior on color { ColorAnimation { duration: 130 } }

        Rectangle {
            y: 3
            x: sw.checked ? 23 : 3
            width: 18
            height: 18
            radius: 9
            color: sw.checked ? Theme.textOnRed : Theme.grey
            Behavior on x { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
        }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: sw.toggled()
    }
}
