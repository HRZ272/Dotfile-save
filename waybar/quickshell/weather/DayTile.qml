import QtQuick
import QtQuick.Shapes

Tile {
    id: root
    property int idx: 0
    property var day: null
    property real nowH: 12
    readonly property var d: day || ({ kind: "cloud", hours: [], max: 0, min: 0, desc: "", date: new Date(),
                                       sunrise: "", sunset: "", moon: "", uv: 0, precip: 0 })
    acc: Theme.condColor(d.kind)
    clickable: true
    readonly property string label: idx === 0 ? "СЕГОДНЯ" : idx === 1 ? "ЗАВТРА" : Theme.weekdays[(d.date.getDay() + 6) % 7]

    // шапка: плитка с числом + название дня + дата
    Rectangle {
        x: 10; y: 8; width: 22; height: 22; radius: 8
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.a(root.acc, 0.34 + 0.18 * root.hov) }
            GradientStop { position: 1; color: Theme.a(root.acc, 0.12 + 0.10 * root.hov) }
        }
        border.width: 1
        border.color: Theme.a(root.acc, 0.30 + 0.35 * root.hov)
    }
    Lbl { px: 21; py: 12.5; align: "c"; text: String(root.d.date.getDate()); sz: 11; col: Theme.mix(root.acc, Theme.white, 0.6); al: 0.98; bold: true }
    Lbl { px: 41; py: 12; text: root.label; sz: 10.5; al: 0.92; bold: true; spacing: 1.2 }
    Lbl { id: dateLbl; px: root.width - 12; py: 12; align: "r"; text: root.d.date.getDate() + " " + Theme.months[root.d.date.getMonth() + 1]; sz: 10; col: Theme.subtext; al: 0.6 }
    // шеврон: клик по дню раскрывает все часы
    Chevron { x: dateLbl.x - 11; y: 19; up: root.selected; al: 0.45 + 0.35 * root.hov + 0.2 * root.sel }

    // иконка + температуры + описание
    WeatherIcon { x: 38; y: 72; sz: 1.5; kind: root.d.kind; phase: root.d.moon; running: root.visible }
    Lbl { id: mx; px: 78; py: 44; text: "▲ " + Theme.tStr(root.d.max); sz: 14; col: Theme.red; al: 0.98; bold: true }
    Lbl { px: 78 + mx.width + 12; py: 44; text: "▼ " + Theme.tStr(root.d.min); sz: 14; col: Theme.sky; al: 0.98; bold: true }
    Lbl { px: 78; py: 70; text: root.d.desc; sz: 10.5; al: 0.85; maxw: root.width - 78 - 12; lines: 2 }

    DayChart {
        anchors.fill: parent
        day: root.day
        grow: root.grow
        tw: root.width
        hovered: root.hovered
        hx: root.hpos.x
        hy: root.hpos.y
        today: root.idx === 0
        nowH: root.nowH
    }

    // футер
    Rectangle {
        x: 12; y: Theme.footDiv; width: root.width - 24; height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0) }
            GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.10) }
            GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0) }
        }
    }
    MiniSun { x: 19; y: Theme.footY + 7; rising: true; col: Theme.yellow }
    Lbl { px: 29; py: Theme.footY; text: root.d.sunrise; sz: 9; al: 0.80 }
    MiniSun { x: 80; y: Theme.footY + 7; rising: false; col: Theme.peach }
    Lbl { px: 90; py: Theme.footY; text: root.d.sunset; sz: 9; al: 0.80 }
    Moon { x: 133; y: Theme.footY + 6; phase: root.d.moon; r: 6; glow: false }
    Vec {
        x: 154; y: Theme.footY + 6
        FillPath {
            fillColor: Theme.a(Theme.sky, 0.95)
            PathSvg { path: "M 0 -5 C 0.5 -3 3.2 -0.6 3.2 1.6 A 3.2 3.2 0 0 1 -3.2 1.6 C -3.2 -0.6 -0.5 -3 0 -5 Z" }
        }
    }
    Lbl { px: 163; py: Theme.footY; text: root.d.precip >= 0.05 ? root.d.precip.toFixed(1) + " мм" : "сухо"; sz: 9; al: 0.80 }
    Lbl { px: root.width - 12; py: Theme.footY; align: "r"; text: "UV " + root.d.uv.toFixed(0); sz: 9; col: Theme.uvCol(root.d.uv); al: 0.95; bold: true }
}
