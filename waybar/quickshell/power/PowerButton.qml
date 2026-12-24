import QtQuick

Item {
    id: b

    // ── данные ──
    property string bid: ""
    property string kind: "full"          // full | left | right
    property color acc: Theme.blue
    property string iconKind: "power"
    property string title: ""
    property string tag: ""
    property string sub: ""
    property string keyLabel: ""
    property int order: 0                 // для каскадного появления

    // ── состояние снаружи ──
    property real enter: 0                // 0..1, каскад
    property real fade: 1                 // 1 - прогресс подтверждения
    property bool kbFocus: false
    property bool interactive: true
    property real t: 0

    // ── вспышка после нажатия ──
    property bool flashing: false
    property string flashText: ""
    property color flashColor: Theme.green

    signal activated()
    signal mouseEntered()
    signal mouseExited()

    readonly property bool full: kind === "full"
    readonly property var rd: ({
        "full":  [16, 16, 16, 16],
        "left":  [16, 6, 6, 16],
        "right": [6, 16, 16, 6]
    })[kind]

    readonly property bool active: (ma.containsMouse && interactive) || kbFocus
    property real hover: active ? 1 : 0
    Behavior on hover { SpringAnimation { spring: 3.4; damping: 0.30; epsilon: 0.002 } }

    property real press: 0
    Behavior on press { id: pressBeh; SpringAnimation { spring: 5.0; damping: 0.28; epsilon: 0.002 } }

    readonly property real hv: Math.max(0, Math.min(1.2, hover))
    readonly property real ease: 1 - Math.pow(1 - enter, 3)

    function pulse() {                    // короткий «клик» пружиной
        pressBeh.enabled = false
        press = 0.9
        pressBeh.enabled = true
        press = 0
    }

    function flash(text, color) {
        flashText = text
        flashColor = color
        flashing = true
        flashTimer.restart()
    }

    function playEnter() {
        enterAnim.stop()
        enter = 0
        enterAnim.restart()
    }

    Timer { id: flashTimer; interval: 1400; onTriggered: b.flashing = false }

    SequentialAnimation {
        id: enterAnim
        PauseAnimation { duration: 100 + b.order * 55 }
        NumberAnimation { target: b; property: "enter"; from: 0; to: 1; duration: 380 }
    }

    // ── всё содержимое (масштаб / сдвиг / прозрачность) ──
    Item {
        id: body
        anchors.fill: parent
        opacity: b.ease * b.fade
        visible: opacity > 0.002
        scale: 1 + 0.010 * b.hv - 0.030 * b.press
        transform: Translate { y: (1 - b.ease) * 14 }

        // свечение цветом кнопки
        Repeater {
            model: 6
            Rectangle {
                required property int index
                readonly property real e: 10 * (6 - index) / 6
                visible: b.hv > 0.02
                x: -e; y: -e
                width: b.width + 2 * e
                height: b.height + 2 * e
                topLeftRadius: b.rd[0] + e
                topRightRadius: b.rd[1] + e
                bottomRightRadius: b.rd[2] + e
                bottomLeftRadius: b.rd[3] + e
                color: Theme.alpha(b.acc, 0.20 * b.hv / 6)
            }
        }

        // тёмная подложка
        Rectangle {
            anchors.fill: parent
            topLeftRadius: b.rd[0]; topRightRadius: b.rd[1]
            bottomRightRadius: b.rd[2]; bottomLeftRadius: b.rd[3]
            color: Qt.rgba(0, 0, 0, 0.22)
        }

        // градиент цветом кнопки
        Rectangle {
            anchors.fill: parent
            topLeftRadius: b.rd[0]; topRightRadius: b.rd[1]
            bottomRightRadius: b.rd[2]; bottomLeftRadius: b.rd[3]
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.alpha(b.acc, 0.10 + 0.16 * b.hv) }
                GradientStop { position: 0.6; color: Qt.rgba(1, 1, 1, 0.040 + 0.030 * b.hv) }
                GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.030 + 0.025 * b.hv) }
            }
        }

        // рамка (+ кольцо фокуса с клавиатуры)
        Rectangle {
            anchors.fill: parent
            topLeftRadius: b.rd[0]; topRightRadius: b.rd[1]
            bottomRightRadius: b.rd[2]; bottomLeftRadius: b.rd[3]
            color: "transparent"
            border.width: b.kbFocus ? 1.6 : 1
            border.color: Theme.alpha(Theme.mix(b.acc, Theme.white, 0.25),
                                      Math.min(1, 0.10 + 0.55 * b.hv + (b.kbFocus ? 0.30 : 0)))
        }

        // плитка иконки
        Rectangle {
            id: tile
            readonly property real bs: b.full ? 34 : 30
            x: b.full ? 10 : 9
            y: (b.height - bs) / 2
            width: bs; height: bs
            radius: b.full ? 11 : 10
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.alpha(b.acc, 0.34 + 0.18 * b.hv) }
                GradientStop { position: 1; color: Theme.alpha(b.acc, 0.12 + 0.10 * b.hv) }
            }
            border.width: 1
            border.color: Theme.alpha(b.acc, 0.30 + 0.35 * b.hv)

            ActionIcon {
                anchors.centerIn: parent
                kind: b.iconKind
                col: Theme.mix(b.acc, Theme.white, 0.30)
                alpha: 0.95
                hover: b.hv
                tt: b.t
                scale: b.full ? 1.0 : 0.88
            }
        }

        // текст
        readonly property real tx: tile.x + tile.bs + (b.full ? 12 : 10)

        Text {
            id: titleText
            x: body.tx
            y: b.height / 2 - (b.full ? 18 : 16)
            text: b.title
            color: Theme.text
            opacity: 0.97
            font.family: Theme.font
            font.bold: true
            font.pixelSize: b.full ? 14 : 13
        }

        Text {
            visible: b.tag !== ""
            x: body.tx + titleText.width + 8
            y: titleText.y + 3.5
            text: b.tag
            color: Theme.subtext
            opacity: 0.45
            font.family: Theme.font
            font.pixelSize: 10
        }

        Text {
            x: body.tx
            y: b.height / 2 + (b.full ? 3 : 2)
            text: b.flashing ? b.flashText : b.sub
            color: b.flashing ? b.flashColor : Theme.mix(Theme.subtext, b.acc, 0.55 * Math.min(1, b.hv))
            opacity: b.flashing ? 1 : 0.62 + 0.18 * Math.min(1, b.hv)
            font.family: Theme.font
            font.pixelSize: b.full ? 11 : 10
            Behavior on color { ColorAnimation { duration: 150 } }
        }

        // клавиша-подсказка
        Rectangle {
            visible: b.full
            x: b.width - 30
            y: b.height / 2 - 10
            width: 20; height: 20
            radius: 7
            color: Qt.rgba(1, 1, 1, 0.05 + 0.06 * b.hv)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.08)
            Text {
                anchors.centerIn: parent
                text: b.keyLabel
                color: Theme.subtext
                opacity: 0.55 + 0.30 * Math.min(1, b.hv)
                font.family: Theme.font
                font.pixelSize: 11
            }
        }
        Text {
            visible: !b.full
            x: b.width - 11 - width
            y: 7
            text: b.keyLabel
            color: Theme.subtext
            opacity: 0.30 + 0.30 * Math.min(1, b.hv)
            font.family: Theme.font
            font.pixelSize: 10
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        enabled: b.interactive && body.visible
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onEntered: b.mouseEntered()
        onExited: b.mouseExited()
        onPressedChanged: b.press = pressed ? 1 : 0
        onClicked: b.activated()
    }
}
