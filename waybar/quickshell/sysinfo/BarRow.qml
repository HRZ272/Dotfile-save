import QtQuick
import "Util.js" as U

// Строка «подпись … значение» + полоска. Высота 36.
Item {
    id: row

    property string name: ""
    property string mid: ""
    property string info: ""
    property real value: 0                 // 0..100
    property var fixedColor: null          // null → цвет по нагрузке

    property real v: value
    Behavior on v { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }

    readonly property var col: fixedColor ? fixedColor : U.loadRgb(v)

    width: parent ? parent.width : 0
    height: 36

    Text {
        id: nameT
        x: 12; y: 0
        text: row.name
        color: U.rgba(U.TEXT, 0.92)
        font.family: U.FONT; font.pixelSize: 11; font.bold: true
    }
    Text {
        visible: row.mid !== ""
        x: 12 + nameT.implicitWidth + 8; y: 1
        text: row.mid
        color: U.rgba(U.SUBTEXT, 0.65)
        font.family: U.FONT; font.pixelSize: 10
    }
    Text {
        id: pctT
        anchors.right: parent.right; anchors.rightMargin: 12; y: 0
        text: Math.round(row.v) + "%"
        color: U.rgba(row.col, 0.95)
        font.family: U.FONT; font.pixelSize: 11; font.bold: true
    }
    Text {
        visible: row.info !== ""
        anchors.right: pctT.left; anchors.rightMargin: 8; y: 1
        text: row.info
        color: U.rgba(U.SUBTEXT, 0.60)
        font.family: U.FONT; font.pixelSize: 10
    }

    Rectangle {
        id: track
        x: 12; y: 19; width: row.width - 24; height: 7; radius: 3.5
        color: Qt.rgba(1, 1, 1, 0.07)

        Rectangle {
            visible: row.v > 0.4
            width: Math.max(track.height, track.width * U.clamp(row.v / 100))
            height: track.height; radius: track.height / 2
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: U.rgba(row.col, 0.80) }
                GradientStop { position: 1.0; color: U.rgba(U.mix(row.col, U.WHITE, 0.35), 0.98) }
            }
        }
    }
}
