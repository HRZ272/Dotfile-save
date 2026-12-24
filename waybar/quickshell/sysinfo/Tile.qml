import QtQuick
import QtQuick.Effects
import "Util.js" as U

// Блок с рамкой, шапкой (иконка + заголовок + значение справа) и каскадным появлением
Item {
    id: tile

    property var accent: U.LAVENDER
    property string glyph: ""
    property string title: ""
    property string rightText: ""
    property var rightColor: U.SUBTEXT
    property int idx: 0

    default property alias content: body.data

    property real enter: 0
    property real hv: hover.hovered ? 1 : 0
    readonly property real hvc: Math.max(0, Math.min(1.2, hv))

    // пружинный отклик на hover
    Behavior on hv { SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.004 } }

    opacity: enter
    transform: Translate { y: (1 - tile.enter) * 14 }

    SequentialAnimation on enter {
        running: true
        PauseAnimation { duration: 100 + tile.idx * 55 }
        NumberAnimation { to: 1; duration: 380; easing.type: Easing.OutCubic }
    }

    HoverHandler { id: hover }

    // свечение при hover
    RectangularShadow {
        anchors.fill: parent
        radius: 16
        blur: 18
        color: U.rgba(tile.accent, 0.35)
        opacity: tile.hvc
        visible: tile.hvc > 0.02
    }

    Rectangle { anchors.fill: parent; radius: 16; color: Qt.rgba(0, 0, 0, 0.22) }

    Rectangle {
        anchors.fill: parent
        radius: 16
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: U.rgba(tile.accent, 0.08 + 0.10 * tile.hvc) }
            GradientStop { position: 0.6; color: Qt.rgba(1, 1, 1, 0.035 + 0.030 * tile.hvc) }
            GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.025 + 0.020 * tile.hvc) }
        }
        border.width: 1
        border.color: U.rgba(U.mix(tile.accent, U.WHITE, 0.25), 0.10 + 0.45 * tile.hvc)
    }

    // иконка-бейдж
    Rectangle {
        x: 10; y: 8; width: 22; height: 22; radius: 8
        gradient: Gradient {
            GradientStop { position: 0.0; color: U.rgba(tile.accent, 0.34 + 0.18 * tile.hvc) }
            GradientStop { position: 1.0; color: U.rgba(tile.accent, 0.12 + 0.10 * tile.hvc) }
        }
        border.width: 1
        border.color: U.rgba(tile.accent, 0.30 + 0.35 * tile.hvc)

        Text {
            anchors.centerIn: parent
            text: tile.glyph
            color: U.rgba(U.mix(tile.accent, U.WHITE, 0.30), 0.95)
            font.family: U.FONT
            font.pixelSize: 13
            scale: 1.0 + 0.15 * tile.hvc
        }
    }

    Text {
        x: 41; y: 9
        text: tile.title
        color: U.rgba(U.TEXT, 0.92)
        font.family: U.FONT; font.pixelSize: 11; font.bold: true; font.letterSpacing: 1.2
    }

    Text {
        anchors.right: parent.right; anchors.rightMargin: 12
        y: 8
        text: tile.rightText
        color: U.rgba(tile.rightColor, 0.95)
        font.family: U.FONT; font.pixelSize: 11; font.bold: true
    }

    Item { id: body; anchors.fill: parent }
}
