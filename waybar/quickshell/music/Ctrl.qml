import QtQuick
import "Util.js" as U

// Круглая кнопка-иконка (prev / next / shuffle / loop) с hover- и press-пружинами
Item {
    id: b

    property real cx: 0
    property real cy: 0
    property real r: 18
    property string glyph: ""
    property int glyphSize: 14
    property color glyphColor: "white"
    property real glyphAlpha: 0.8
    property real hoverRing: 0.10          // яркость подсветки при hover
    property string badge: ""              // маленький символ поверх иконки (например «1»)
    property bool dot: false               // точка-индикатор «включено»
    property color dotColor: "white"
    property bool enabledLook: true
    signal clicked()

    x: cx - r; y: cy - r
    width: 2 * r; height: 2 * r

    readonly property real hv: area.containsMouse ? 1 : 0
    property real hvs: hv
    property real prs: area.pressed ? 1 : 0
    Behavior on hvs { SpringAnimation { spring: 5; damping: 0.4; epsilon: 0.004 } }
    Behavior on prs { SpringAnimation { spring: 6; damping: 0.45; epsilon: 0.004 } }

    Rectangle {
        anchors.centerIn: parent
        width: 2 * b.r * (1 + 0.1 * b.hvs); height: width; radius: width / 2
        color: Qt.rgba(1, 1, 1, b.hoverRing * Math.max(0, b.hvs))
        visible: b.hvs > 0.01 && b.enabledLook
    }
    Text {
        anchors.centerIn: parent
        text: b.glyph
        color: b.glyphColor
        opacity: b.glyphAlpha
        font.family: U.FONT; font.pixelSize: b.glyphSize
        scale: 1.0 + 0.08 * b.hvs - 0.14 * b.prs
    }
    Text {
        visible: b.badge !== ""
        anchors.centerIn: parent
        text: b.badge
        color: b.glyphColor
        font.family: U.FONT; font.pixelSize: 8; font.bold: true
    }
    Rectangle {
        visible: b.dot
        x: b.r - 1.7; y: b.r + 14.5 - 1.7
        width: 3.4; height: 3.4; radius: 1.7
        color: b.dotColor
    }

    MouseArea {
        id: area
        anchors.fill: parent
        anchors.margins: -5
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: b.clicked()
    }
}
