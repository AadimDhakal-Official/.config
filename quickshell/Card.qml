import QtQuick

// A titled section box. Anything placed inside is stacked vertically.
Rectangle {
    id: card

    property string title: ""
    default property alias content: body.data

    color: "#0d110e"
    radius: 12
    border.color: "#202a24"
    border.width: 1
    implicitHeight: body.implicitHeight + (title !== "" ? 56 : 32)

    Text {
        visible: card.title !== ""
        x: 16
        y: 15
        text: card.title
        color: "#728078"
        font.family: "monospace"
        font.pixelSize: 10
        font.bold: true
        font.letterSpacing: 1.5
    }

    Column {
        id: body
        x: 16
        y: card.title !== "" ? 40 : 16
        width: card.width - 32
        spacing: 12
    }
}
