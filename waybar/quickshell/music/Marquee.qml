import QtQuick
import QtQuick.Effects
import "Util.js" as U

// Строка текста. Влезает — стоит неподвижно (x привязан к 0, двинуть её нечем).
// Не влезает — после паузы бежит по кругу (или «маятником», если bounce: true).
Item {
    id: m

    property string text: ""
    property int pixelSize: 14
    property bool bold: false
    property color color: "white"
    property real textAlpha: 1.0

    property bool scrollable: true       // false — строка никогда не двигается, длинный текст обрезается «…»
    property bool bounce: false          // false — по кругу, true — туда-обратно на величину «не влезло»
    property bool animateEnter: true     // лёгкое появление при смене текста (fade + небольшой подъём)
    property bool debug: false           // true → пишет в лог ширины при смене текста

    readonly property real gap: 24       // зазор между концом текста и его повтором
    readonly property real speed: 38     // px/с
    readonly property real hold: 1.8     // пауза в начале, с
    readonly property real tw: t1.implicitWidth
    readonly property real overflow: tw - width
    readonly property bool scrolling: scrollable && overflow > 2 && width > 0

    height: Math.ceil(pixelSize * 1.45)
    clip: true

    // «время» бега; растёт только пока строка реально не влезает
    property real t: 0
    FrameAnimation {
        running: m.scrolling && m.visible
        onTriggered: m.t += frameTime
    }

    function ease(p) { return p < 0.5 ? 2 * p * p : 1 - 2 * (1 - p) * (1 - p) }
    function offsetAt(time) {
        if (!scrolling) return 0
        if (!bounce) {
            var trv = (tw + gap) / speed
            var u = time % (hold + trv)
            return u < hold ? 0 : -(u - hold) * speed
        }
        var d = overflow + 8
        var tr = d / speed
        var back = 1.5
        var cyc = hold + tr + back + tr
        var v = time % cyc
        if (v < hold) return 0
        v -= hold
        if (v < tr) return -d * ease(v / tr)
        v -= tr
        if (v < back) return -d
        v -= back
        return -d * (1 - ease(v / tr))
    }

    onTextChanged: {
        t = 0
        if (animateEnter) enter.restart()
        if (debug) console.log("Marquee:", JSON.stringify(text), "tw=", tw, "width=", width, "scrolling=", scrolling)
    }
    onScrollingChanged: t = 0

    ParallelAnimation {
        id: enter
        NumberAnimation { target: body; property: "y"; from: 5; to: 0; duration: 380; easing.type: Easing.OutCubic }
        NumberAnimation { target: body; property: "opacity"; from: 0; to: 1; duration: 380; easing.type: Easing.OutCubic }
    }

    Item {
        id: body
        width: m.width; height: m.height

        // плавное затухание по краям — только пока строка бежит
        layer.enabled: m.scrolling
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: fadeMask
        }

        Item {
            id: strip
            height: parent.height
            x: m.offsetAt(m.t)               // единственный источник x — никаких императивных присваиваний

            Text {
                id: t1
                width: m.scrollable ? implicitWidth : Math.min(implicitWidth, m.width)
                elide: m.scrollable ? Text.ElideNone : Text.ElideRight
                text: m.text
                color: m.color; opacity: m.textAlpha
                font.family: U.FONT; font.pixelSize: m.pixelSize; font.bold: m.bold
            }
            Text {
                visible: m.scrolling && !m.bounce
                x: m.tw + m.gap
                text: m.text
                color: m.color; opacity: m.textAlpha
                font.family: U.FONT; font.pixelSize: m.pixelSize; font.bold: m.bold
            }
        }
    }

    Item {
        id: fadeMask
        width: m.width; height: m.height
        visible: false
        layer.enabled: true
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 1.0 - Math.min(1.0, -strip.x / 10)) }
                GradientStop { position: Math.min(0.45, 16 / Math.max(1, m.width)); color: "black" }
                GradientStop { position: 1.0 - Math.min(0.45, 16 / Math.max(1, m.width)); color: "black" }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.0) }
            }
        }
    }
}
