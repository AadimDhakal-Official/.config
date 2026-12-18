import QtQuick

Rectangle {
    id: btn
    property string label: ""
    property bool active: false
    property bool glow: false
    signal clicked()

    width: 130
    height: 34
    radius: 8
    color: active ? "#3dff8b" : area.containsMouse ? "#111512" : "#080a09"
    border.color: "#202a24"
    border.width: 1

    // soft halo around the button
    Repeater {
        model: 3

        Rectangle {
            required property int index
            z: -1
            visible: btn.glow
            anchors.fill: parent
            anchors.margins: -2 * (index + 1)
            radius: btn.radius + 2 * (index + 1)
            color: "transparent"
            border.width: 2
            border.color: Qt.rgba(0.24, 1, 0.55, 0.35 - index * 0.1)
        }
    }

    Text {
        anchors.centerIn: parent
        width: parent.width - 12
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: btn.label
        color: btn.active ? "#000000" : "#e8eee9"
        font.family: "monospace"
        font.pixelSize: 11
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        onClicked: btn.clicked()
    }
}
