import QtQuick

// A labelled bar. Click or drag to set it, or set interactive: false to only display a value.
Item {
    id: slide

    property string label: ""
    property real value: 0          // 0 to 1
    property bool interactive: true
    signal moved(real value)

    width: 200
    height: 36

    Text {
        text: slide.label + "  " + Math.round(slide.value * 100) + "%"
        color: "#728078"
        font.family: "monospace"
        font.pixelSize: 11
    }

    Rectangle {
        y: 20
        width: parent.width
        height: 14
        radius: 7
        color: "#111512"

        Rectangle {
            width: parent.width * Math.max(0, Math.min(1, slide.value))
            height: parent.height
            radius: 7
            color: "#3dff8b"
        }

        MouseArea {
            anchors.fill: parent
            enabled: slide.interactive
            onPressed: mouse => slide.moved(Math.max(0, Math.min(1, mouse.x / width)))
            onPositionChanged: mouse => slide.moved(Math.max(0, Math.min(1, mouse.x / width)))
        }
    }
}
