import QtQuick

// A titled section. Anything placed inside is stacked vertically.
Rectangle {
    id: card

    property string title: ""
    default property alias content: body.data

    color: Theme.surface
    radius: 12
    implicitHeight: body.implicitHeight + (title !== "" ? 62 : 36)

    Text {
        visible: card.title !== ""
        x: 18
        y: 16
        text: card.title
        color: Theme.paper
        font.family: Theme.ui
        font.pixelSize: 13
        font.weight: Font.DemiBold
    }

    Column {
        id: body
        x: 18
        y: card.title !== "" ? 44 : 18
        width: card.width - 36
        spacing: 14
    }
}
