import QtQuick

// Плитка карточки: тёмная подложка, градиент, рамка, свечение при наведении, каскадное появление.
Item {
    id: t

    property color acc: Theme.lavender
    property int order: 0
    property real enter: 0
    property real grow: 0

    default property alias content: body.data

    readonly property real ease: 1 - Math.pow(1 - enter, 3)
    readonly property bool hovered: hh.hovered
    property real hv: hovered ? 1 : 0
    Behavior on hv { SpringAnimation { spring: 3.2; damping: 0.28; epsilon: 0.004 } }
    readonly property real hov: Math.max(0, Math.min(1.2, hv))

    function play() {
        anim.stop()
        enter = 0
        grow = 0
        anim.restart()
    }

    ParallelAnimation {
        id: anim
        SequentialAnimation {
            PauseAnimation { duration: 100 + t.order * 90 }
            NumberAnimation { target: t; property: "enter"; from: 0; to: 1; duration: 380 }
        }
        SequentialAnimation {
            PauseAnimation { duration: 300 + t.order * 90 }
            NumberAnimation { target: t; property: "grow"; from: 0; to: 1; duration: 800 }
        }
    }

    opacity: ease
    visible: ease > 0.002
    layer.enabled: enter < 0.999          // групповая прозрачность на время появления
    transform: Translate { y: (1 - t.ease) * 14 }

    HoverHandler { id: hh }

    // свечение при наведении
    Repeater {
        model: 6
        Rectangle {
            required property int index
            readonly property real e: 9 * (6 - index) / 6
            visible: t.hov > 0.02
            x: -e; y: -e
            width: t.width + 2 * e; height: t.height + 2 * e
            radius: 16 + e
            color: Theme.alpha(t.acc, 0.12 * t.hov / 6)
        }
    }

    Rectangle { anchors.fill: parent; radius: 16; color: Qt.rgba(0, 0, 0, 0.22) }
    Rectangle {
        anchors.fill: parent; radius: 16
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Theme.alpha(t.acc, 0.08 + 0.08 * t.hov) }
            GradientStop { position: 0.6; color: Qt.rgba(1, 1, 1, 0.035 + 0.025 * t.hov) }
            GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.025 + 0.015 * t.hov) }
        }
    }
    Rectangle {
        anchors.fill: parent; radius: 16
        color: "transparent"
        border.width: 1
        border.color: Theme.alpha(Theme.mix(t.acc, Theme.white, 0.25), Math.min(1, 0.10 + 0.35 * t.hov))
    }

    Item { id: body; anchors.fill: parent }
}
