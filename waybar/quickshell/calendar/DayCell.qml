import QtQuick

// Одна ячейка дня в сетке месяца
Item {
    id: c

    property int dayNum: 1
    property bool other: false         // день соседнего месяца
    property bool weekend: false
    property bool isToday: false
    property bool selected: false
    property real selPop: 1
    property real t: 0
    signal clicked()

    property real hv: ma.containsMouse ? 1 : 0
    Behavior on hv { SpringAnimation { spring: 3.4; damping: 0.30; epsilon: 0.002 } }
    readonly property real h: Math.max(0, Math.min(1, hv))
    readonly property real p: Math.max(0, Math.min(1.2, selPop))

    // свечение «сегодня» (с лёгкой пульсацией)
    Repeater {
        model: 6
        Rectangle {
            required property int index
            readonly property real e: 8 * (6 - index) / 6
            visible: c.isToday
            x: -e; y: -e
            width: c.width + 2 * e; height: c.height + 2 * e
            radius: 10 + e
            color: Theme.alpha(Theme.lavender,
                               (c.isToday ? 0.32 + 0.07 * Math.sin(c.t * 2.0) + 0.12 * c.h : 0) / 6)
        }
    }
    Rectangle {
        visible: c.isToday
        anchors.fill: parent
        radius: 10
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.mix(Theme.lavender, Theme.white, 0.25) }
            GradientStop { position: 1; color: Theme.mauve }
        }
    }

    // наведение
    Rectangle {
        visible: !c.isToday && c.h > 0.01
        anchors.fill: parent
        radius: 10
        color: Qt.rgba(1, 1, 1, 0.08 * c.h)
        border.width: 1
        border.color: Theme.alpha(Theme.mix(Theme.lavender, Theme.white, 0.25), 0.35 * c.h)
    }

    // выбранный день
    Rectangle {
        visible: c.selected && !c.isToday
        anchors.fill: parent
        radius: 10
        color: Theme.alpha(Theme.lavender, 0.12 * c.p)
        border.width: 1.5
        border.color: Theme.alpha(Theme.lavender, 0.85 * Math.min(c.p, 1))
    }
    Rectangle {                         // выбранный «сегодня» — кольцо снаружи
        visible: c.selected && c.isToday
        x: -2; y: -2
        width: c.width + 4; height: c.height + 4
        radius: 12
        color: "transparent"
        border.width: 1.2
        border.color: Theme.alpha(Theme.mix(Theme.lavender, Theme.white, 0.5), 0.8 * Math.min(c.p, 1))
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: c.height / 2 - 8
        text: String(c.dayNum)
        font.family: Theme.font
        font.pixelSize: 13
        font.bold: c.isToday
        color: c.isToday ? Theme.dark
             : c.other ? Theme.subtext
             : c.weekend ? Theme.red : Theme.text
        opacity: c.isToday ? 0.95
               : c.other ? 0.28 + 0.45 * c.h
               : c.weekend ? 0.92 : 0.95
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: c.clicked()
    }
}
