import QtQuick

// Базовая плитка: рамка, hover-пружина, каскадное появление.
Item {
    id: root
    default property alias content: body.data
    property color acc: Theme.lavender
    property int order: 0
    property real enter: 0      // 0..1 появление
    property real grow: 0       // 0..1 «вырастание» графика
    property bool clickable: false   // плитка реагирует на клик
    property bool selected: false    // подсвечена как «открытая»
    signal clicked()

    property real hv: hh.hovered ? 1 : 0
    Behavior on hv { SpringAnimation { spring: 3.2; damping: 0.28; epsilon: 0.004 } }
    property real sel: selected ? 1 : 0
    Behavior on sel { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    readonly property real hov: Math.max(0, Math.min(1.2, hv))
    readonly property bool hovered: hh.hovered
    readonly property point hpos: hh.point.position

    function play() {
        enter = 0
        grow = 0
        anim.restart()
    }

    // перерисовать только «вырастание» графика (смена выбранного дня)
    function replayGrow() {
        growOnly.stop()
        grow = 0
        growOnly.restart()
    }

    visible: enter > 0.002
    opacity: enter
    transform: Translate { y: (1 - root.enter) * 14 }

    ParallelAnimation {
        id: anim
        SequentialAnimation {
            PauseAnimation { duration: 100 + root.order * 80 }
            NumberAnimation { target: root; property: "enter"; from: 0; to: 1; duration: 380; easing.type: Easing.OutCubic }
        }
        SequentialAnimation {
            PauseAnimation { duration: 280 + root.order * 80 }
            NumberAnimation { target: root; property: "grow"; from: 0; to: 1; duration: 750; easing.type: Easing.OutCubic }
        }
    }

    NumberAnimation { id: growOnly; target: root; property: "grow"; from: 0; to: 1; duration: 750; easing.type: Easing.OutCubic }

    HoverHandler { id: hh }
    HoverHandler { enabled: root.clickable; cursorShape: Qt.PointingHandCursor }   // «рука» только у кликабельных
    TapHandler { enabled: root.clickable; acceptedButtons: Qt.LeftButton; onTapped: root.clicked() }

    SoftShadow {
        anchors.fill: parent
        rgb: root.acc; alpha: 0.16 * root.hov + 0.10 * root.sel; spread: 9; steps: 6; r: 16
    }
    Rectangle { anchors.fill: parent; radius: 16; color: Qt.rgba(0, 0, 0, 0.22) }
    Rectangle {
        anchors.fill: parent; radius: 16
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Theme.a(root.acc, 0.08 + 0.10 * root.hov + 0.10 * root.sel) }
            GradientStop { position: 0.6; color: Qt.rgba(1, 1, 1, 0.035 + 0.030 * root.hov) }
            GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.025 + 0.020 * root.hov) }
        }
    }
    Rectangle {
        anchors.fill: parent; radius: 16
        color: "transparent"
        border.width: 1
        border.color: Theme.a(Theme.mix(root.acc, Theme.white, 0.25), Math.min(1, 0.10 + 0.45 * root.hov + 0.45 * root.sel))
    }

    Item { id: body; anchors.fill: parent }
}
