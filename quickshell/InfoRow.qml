import QtQuick

// A label on the left, a value on the right, and a thin line under it (like the About page in GNOME settings)
Item {
    id: row

    property string label: ""
    property string value: ""
    property bool last: false

    width: 300
    height: 36

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: row.label
        color: Theme.grey
        font.family: Theme.ui
        font.pixelSize: 13
    }

    Text {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - 170
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
        text: row.value
        color: Theme.paper
        font.family: Theme.mono
        font.pixelSize: 12
    }

    Rectangle {
        visible: !row.last
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Theme.line
    }
}
