import QtQuick
import QtQuick.Shapes
import "Util.js" as U

// Кольцо нагрузки: риски, дорожка, дуга со свечением, точка на конце, значение в центре
Item {
    id: ring

    property real pct: 0
    property bool ok: true
    property string sub: ""

    // плавное «доезжание»
    property real shown: pct
    Behavior on shown { NumberAnimation { duration: 700; easing.type: Easing.OutCubic } }

    readonly property real cx: width / 2
    readonly property real cy: 94
    readonly property real rad: 42
    readonly property real lw: 9
    readonly property real p: ok ? U.clamp(shown / 100) : 0
    readonly property var col: ok ? U.loadRgb(shown) : U.mix(U.SUBTEXT, U.TINT, 0.4)
    readonly property real sweep: 360 * p

    // риски
    Repeater {
        model: 40
        delegate: Item {
            x: ring.cx; y: ring.cy
            rotation: index * 9
            Rectangle {
                readonly property bool major: index % 5 === 0
                width: major ? 1.4 : 1.0
                height: major ? 5 : 3
                x: -width / 2
                y: -(ring.rad + ring.lw / 2 + 4 + height)
                color: (ring.ok && (index + 0.5) / 40 <= ring.shown / 100)
                       ? U.rgba(ring.col, 0.60) : Qt.rgba(1, 1, 1, 0.09)
            }
        }
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        // дорожка
        ShapePath {
            strokeColor: Qt.rgba(1, 1, 1, 0.07); strokeWidth: ring.lw
            fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: ring.cx; centerY: ring.cy; radiusX: ring.rad; radiusY: ring.rad
                           startAngle: 0; sweepAngle: 360 }
        }
        // свечение (широкое)
        ShapePath {
            strokeColor: ring.p > 0.004 ? U.rgba(ring.col, 0.08) : "transparent"
            strokeWidth: ring.lw + 9
            fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: ring.cx; centerY: ring.cy; radiusX: ring.rad; radiusY: ring.rad
                           startAngle: -90; sweepAngle: ring.sweep }
        }
        // свечение (узкое)
        ShapePath {
            strokeColor: ring.p > 0.004 ? U.rgba(ring.col, 0.12) : "transparent"
            strokeWidth: ring.lw + 4
            fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: ring.cx; centerY: ring.cy; radiusX: ring.rad; radiusY: ring.rad
                           startAngle: -90; sweepAngle: ring.sweep }
        }
        // основа
        ShapePath {
            strokeColor: ring.p > 0.004 ? U.rgba(ring.col, 0.95) : "transparent"
            strokeWidth: ring.lw
            fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: ring.cx; centerY: ring.cy; radiusX: ring.rad; radiusY: ring.rad
                           startAngle: -90; sweepAngle: ring.sweep }
        }
        // блик
        ShapePath {
            strokeColor: ring.p > 0.004 ? U.rgba(U.mix(ring.col, U.WHITE, 0.55), 0.35) : "transparent"
            strokeWidth: ring.lw * 0.32
            fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: ring.cx; centerY: ring.cy
                           radiusX: ring.rad - ring.lw * 0.17; radiusY: ring.rad - ring.lw * 0.17
                           startAngle: -90; sweepAngle: ring.sweep }
        }
    }

    // точка на конце дуги
    Item {
        x: ring.cx; y: ring.cy
        rotation: -90 + ring.sweep
        visible: ring.p > 0.004
        Rectangle {
            x: ring.rad - width / 2; y: -height / 2
            width: ring.lw * 0.4; height: width; radius: width / 2
            color: Qt.rgba(1, 1, 1, 0.92)
        }
    }

    // значение в центре
    Row {
        visible: ring.ok
        x: ring.cx - width / 2; y: ring.cy - 22
        spacing: 2
        Text {
            text: Math.round(ring.shown)
            color: U.rgba(U.TEXT, 0.98)
            font.family: U.FONT; font.pixelSize: 26; font.bold: true
        }
        Text {
            text: "%"
            topPadding: 9
            color: U.rgba(U.SUBTEXT, 0.80)
            font.family: U.FONT; font.pixelSize: 12; font.bold: true
        }
    }
    Text {
        visible: ring.ok && ring.sub !== ""
        x: ring.cx - width / 2; y: ring.cy + 12
        text: ring.sub
        color: U.rgba(U.SUBTEXT, 0.70)
        font.family: U.FONT; font.pixelSize: 10
    }
    Text {
        visible: !ring.ok
        x: ring.cx - width / 2; y: ring.cy - 22
        text: "—"
        color: U.rgba(U.SUBTEXT, 0.5)
        font.family: U.FONT; font.pixelSize: 24; font.bold: true
    }
    Text {
        visible: !ring.ok
        x: ring.cx - width / 2; y: ring.cy + 8
        text: "нет данных"
        color: U.rgba(U.SUBTEXT, 0.5)
        font.family: U.FONT; font.pixelSize: 10
    }
}
