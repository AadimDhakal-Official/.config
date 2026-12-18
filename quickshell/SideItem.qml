import QtQuick

// One entry in the control center sidebar
Item {
    id: item

    property string label: ""
    property bool active: false
    signal clicked()

    width: 176
    height: 40

    Rectangle {
        anchors.fill: parent
        radius: 8
        color: item.active ? Theme.surface : area.containsMouse ? Theme.surface : "transparent"
    }

    Rectangle {
        visible: item.active
        x: 0
        y: 11
        width: 3
        height: 18
        radius: 2
        color: Theme.red
    }

    Text {
        x: 18
        anchors.verticalCenter: parent.verticalCenter
        text: item.label
        color: item.active ? Theme.paper : Theme.grey
        font.family: Theme.ui
        font.pixelSize: 14
        font.weight: item.active ? Font.DemiBold : Font.Normal
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: item.clicked()
    }
}
