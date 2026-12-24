import QtQuick

Item {
    id: b

    property string bid: ""
    property string kind: "cl"            // cl (отмена) | cr (выполнить)
    property bool yes: false
    property color acc: Theme.red
    property string title: ""
    property string keyLabel: ""
    property real sleepy: 1               // «сонность» кнопки сразу после появления
    property bool kbFocus: false
    property bool interactive: true

    signal activated()

    readonly property var rd: ({
        "cl": [14, 6, 6, 14],
        "cr": [6, 14, 14, 6]
    })[kind]

    readonly property bool active: (ma.containsMouse && interactive) || kbFocus
    property real hover: active ? 1 : 0
    Behavior on hover { SpringAnimation { spring: 3.4; damping: 0.30; epsilon: 0.002 } }

    property real press: 0
    Behavior on press { id: pressBeh; SpringAnimation { spring: 5.0; damping: 0.28; epsilon: 0.002 } }

    readonly property real hv: Math.max(0, Math.min(1.2, hover))

    function pulse() {
        pressBeh.enabled = false
        press = 0.9
        pressBeh.enabled = true
        press = 0
    }

    Item {
        anchors.fill: parent
        scale: 1 + 0.010 * b.hv - 0.030 * b.press

        // свечение только у «выполнить»
        Repeater {
            model: 6
            Rectangle {
                required property int index
                readonly property real e: 10 * (6 - index) / 6
                visible: b.yes && b.hv > 0.02
                x: -e; y: -e
                width: b.width + 2 * e
                height: b.height + 2 * e
                topLeftRadius: b.rd[0] + e
                topRightRadius: b.rd[1] + e
                bottomRightRadius: b.rd[2] + e
                bottomLeftRadius: b.rd[3] + e
                color: Theme.alpha(b.acc, 0.24 * b.hv * b.sleepy / 6)
            }
        }

        Rectangle {
            anchors.fill: parent
            topLeftRadius: b.rd[0]; topRightRadius: b.rd[1]
            bottomRightRadius: b.rd[2]; bottomLeftRadius: b.rd[3]
            color: Qt.rgba(0, 0, 0, 0.22 * b.sleepy)
        }

        Rectangle {
            anchors.fill: parent
            topLeftRadius: b.rd[0]; topRightRadius: b.rd[1]
            bottomRightRadius: b.rd[2]; bottomLeftRadius: b.rd[3]
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: b.yes ? Theme.alpha(b.acc, (0.34 + 0.18 * b.hv) * b.sleepy)
                                 : Qt.rgba(1, 1, 1, (0.07 + 0.05 * b.hv) * b.sleepy)
                }
                GradientStop {
                    position: 1
                    color: b.yes ? Theme.alpha(b.acc, (0.16 + 0.10 * b.hv) * b.sleepy)
                                 : Qt.rgba(1, 1, 1, (0.03 + 0.03 * b.hv) * b.sleepy)
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            topLeftRadius: b.rd[0]; topRightRadius: b.rd[1]
            bottomRightRadius: b.rd[2]; bottomLeftRadius: b.rd[3]
            color: "transparent"
            border.width: b.kbFocus ? 1.6 : 1
            border.color: b.yes
                ? Theme.alpha(Theme.mix(b.acc, Theme.white, 0.25),
                              Math.min(1, (0.45 + 0.50 * b.hv + (b.kbFocus ? 0.30 : 0)) * b.sleepy))
                : Qt.rgba(1, 1, 1, Math.min(1, (0.10 + 0.18 * b.hv + (b.kbFocus ? 0.30 : 0)) * b.sleepy))
        }

        Text {
            x: 14
            y: b.height / 2 - 8
            text: b.title
            color: b.yes ? Theme.mix(b.acc, Theme.white, 0.78) : Theme.text
            opacity: 0.97 * b.sleepy
            font.family: Theme.font
            font.bold: true
            font.pixelSize: 13
        }

        Text {
            x: b.width - 11 - width
            y: b.height / 2 - 5
            text: b.keyLabel
            color: Theme.subtext
            opacity: (0.35 + 0.30 * Math.min(1, b.hv)) * b.sleepy
            font.family: Theme.font
            font.pixelSize: 10
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        enabled: b.interactive
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onPressedChanged: b.press = pressed ? 1 : 0
        onClicked: b.activated()
    }
}
