import QtQuick

// Мягкая тень / свечение из расходящихся скруглённых прямоугольников
Item {
    id: root
    property color rgb: "black"
    property real alpha: 0.3
    property real spread: 12
    property real r: 16
    property int steps: 8
    property real yOff: 0

    visible: alpha > 0.002

    Repeater {
        model: root.steps
        Rectangle {
            required property int index
            readonly property real e: root.spread * (root.steps - index) / root.steps
            x: -e
            y: -e + root.yOff
            width: root.width + 2 * e
            height: root.height + 2 * e
            radius: root.r + e
            color: Qt.rgba(root.rgb.r, root.rgb.g, root.rgb.b, root.alpha / root.steps)
        }
    }
}
