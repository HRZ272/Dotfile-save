import QtQuick

// Маленькая плашка: «esc», «сегодня»
Item {
    id: p
    property string label: ""
    property real a: 1                 // общая прозрачность (появление)
    property bool active: false        // кликабельна
    signal clicked()

    property real hv: (ma.containsMouse && active) ? 1 : 0
    Behavior on hv { SpringAnimation { spring: 3.4; damping: 0.30; epsilon: 0.002 } }
    readonly property real h: Math.max(0, Math.min(1, hv))

    opacity: a
    visible: a > 0.02

    Rectangle {
        anchors.fill: parent
        radius: 7
        color: Qt.rgba(1, 1, 1, 0.06 + 0.07 * p.h)
        border.width: 1
        border.color: Theme.alpha(Theme.mix(Theme.white, Theme.lavender, p.h), 0.09 + 0.30 * p.h)
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 3
        text: p.label
        color: Theme.mix(Theme.subtext, Theme.text, p.h)
        opacity: 0.65 + 0.30 * p.h
        font.family: Theme.font
        font.pixelSize: 10
    }
    MouseArea {
        id: ma
        anchors.fill: parent
        enabled: p.active
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: p.clicked()
    }
}
