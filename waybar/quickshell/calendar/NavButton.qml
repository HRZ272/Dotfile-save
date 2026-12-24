import QtQuick
import QtQuick.Shapes

// Кнопка ‹ / › для смены месяца
Item {
    id: b
    property int dir: -1               // -1 влево, +1 вправо
    signal clicked()

    property real hv: ma.containsMouse ? 1 : 0
    Behavior on hv { SpringAnimation { spring: 3.4; damping: 0.30; epsilon: 0.002 } }
    readonly property real h: Math.max(0, Math.min(1, hv))

    Rectangle {
        anchors.fill: parent
        radius: 10
        color: Qt.rgba(1, 1, 1, 0.05 + 0.08 * b.h)
        border.width: 1
        border.color: Theme.alpha(Theme.mix(Theme.white, Theme.lavender, 0.6), 0.08 + 0.40 * b.h)
    }

    Shape {
        id: ch
        readonly property real cx: b.width / 2 + b.dir * 1.6 * b.h
        readonly property real cy: b.height / 2
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: Theme.alpha(Theme.mix(Theme.lavender, Theme.white, 0.2), 0.75 + 0.2 * b.h)
            strokeWidth: 2
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            startX: ch.cx - b.dir * 2.2; startY: ch.cy - 4.5
            PathLine { x: ch.cx + b.dir * 2.2; y: ch.cy }
            PathLine { x: ch.cx - b.dir * 2.2; y: ch.cy + 4.5 }
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: b.clicked()
    }
}
