import QtQuick

Rectangle {
    id: btn
    property string label: ""
    property bool active: false
    property bool glow: false      // kept so older code still works; no visual any more
    signal clicked()

    width: 130
    height: 34
    radius: 8
    color: active ? Theme.red
         : area.pressed ? Theme.line
         : area.containsMouse ? Theme.hover : Theme.raised
    border.color: active ? Theme.red : area.containsMouse ? Theme.dim : Theme.line
    border.width: 1
    Behavior on color { ColorAnimation { duration: 110 } }
    Behavior on border.color { ColorAnimation { duration: 110 } }

    Text {
        anchors.centerIn: parent
        width: parent.width - 16
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: btn.label
        color: btn.active ? Theme.textOnRed : Theme.paper
        font.family: Theme.ui
        font.pixelSize: 13
        font.weight: btn.active ? Font.DemiBold : Font.Normal
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: btn.clicked()
    }
}
