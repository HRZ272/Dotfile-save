import QtQuick
import QtQuick.Shapes

Tile {
    id: root
    property var cur: null
    property string moon: ""
    readonly property var c: cur || ({ kind: "cloud", desc: "", temp: 0, feels: 0, humid: 0, wspd: 0, wdir: "", wdeg: 0, vis: 0, pres: 0, uv: 0 })
    acc: Theme.condColor(c.kind)

    property real wig: 0
    SequentialAnimation on wig {
        loops: Animation.Infinite
        running: root.visible
        NumberAnimation { to: 5.7; duration: 1963; easing.type: Easing.InOutSine }
        NumberAnimation { to: -5.7; duration: 1963; easing.type: Easing.InOutSine }
    }

    readonly property var cells: [
        { lab: "ВЛАЖНОСТЬ", val: String(c.humid), unit: "%", col: Theme.text },
        { lab: "ВЕТЕР", val: String(c.wspd), unit: "км/ч " + c.wdir, col: Theme.text },
        { lab: "ВИДИМОСТЬ", val: String(c.vis), unit: "км", col: Theme.text },
        { lab: "ДАВЛЕНИЕ", val: String(c.pres), unit: "гПа", col: Theme.text },
        { lab: "УФ-ИНДЕКС", val: c.uv.toFixed(0), unit: "индекс", col: Theme.uvCol(c.uv) }
    ]

    // ореол + иконка
    Vec {
        FillPath {
            fillGradient: RadialGradient {
                centerX: 58; centerY: 52; centerRadius: 52
                focalX: 58; focalY: 52
                GradientStop { position: 0; color: Theme.a(root.acc, 0.20 + 0.08 * root.hov) }
                GradientStop { position: 1; color: Theme.a(root.acc, 0) }
            }
            PathSvg { path: Theme.circ(58, 52, 52) }
        }
    }
    WeatherIcon { x: 58; y: 52; sz: 1.9; kind: root.c.kind; phase: root.moon; running: root.visible }

    // температура и описание
    Lbl { px: 116; py: 11; text: "СЕЙЧАС"; sz: 9; col: Theme.subtext; al: 0.5; bold: true; spacing: 1.6 }
    Lbl { px: 114; py: 22; text: Theme.tStr(root.c.temp); sz: 34; col: Theme.tempCol(root.c.temp); al: 0.98; bold: true }
    Lbl { px: 116; py: 70; text: root.c.desc; sz: 13; al: 0.92; bold: true; maxw: 228 }
    Lbl { px: 116; py: 87; text: "ощущается " + Theme.tStr(root.c.feels); sz: 10; col: Theme.subtext; al: 0.65 }

    // показатели
    Repeater {
        model: root.cells
        Item {
            id: cell
            required property var modelData
            required property int index
            x: 352 + index * 76
            width: 76
            height: root.height

            Rectangle {
                visible: cell.index > 0
                x: 0; y: 20; width: 1; height: 64
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0) }
                    GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.10) }
                    GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0) }
                }
            }
            Lbl { px: 38; py: 24; align: "c"; text: cell.modelData.lab; sz: 8; col: Theme.subtext; al: 0.55; bold: true; spacing: 0.6 }
            Lbl { px: 38; py: 40; align: "c"; text: cell.modelData.val; sz: 17; col: cell.modelData.col; al: 0.98; bold: true }
            Lbl { px: 38; py: 64; align: "c"; text: cell.modelData.unit; sz: 9; col: Theme.subtext; al: 0.62 }

            // стрелка: куда дует ветер
            Item {
                visible: cell.index === 1
                x: 64; y: 29
                width: 0; height: 0
                rotation: root.c.wdeg + 180 + root.wig
                Vec {
                    FillPath {
                        fillColor: Theme.a(Theme.mix(Theme.sky, Theme.white, 0.2), 0.9)
                        PathSvg { path: "M 0 -4.6 L 3.2 3.4 L 0 1.6 L -3.2 3.4 Z" }
                    }
                }
            }
        }
    }
}
