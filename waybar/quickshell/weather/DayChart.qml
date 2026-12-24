import QtQuick
import QtQuick.Shapes

// График температуры по часам + осадки столбиками
Item {
    id: root
    property var day: null
    property real grow: 1
    property real tw: Theme.dayW
    property bool hovered: false
    property real hx: -1
    property real hy: -1
    property bool today: false
    property real nowH: 12
    property real ringR: 5.2

    readonly property var hrs: day ? day.hours : []
    readonly property int n: hrs.length
    readonly property real base: Theme.plotTop + Theme.plotH
    readonly property var vals: hrs.map(h => h.t)
    readonly property var span: {
        if (n === 0) return [0, 1]
        let lo = Math.min.apply(null, vals), hi = Math.max.apply(null, vals)
        if (hi - lo < 4) { const mid = (hi + lo) / 2; lo = mid - 2; hi = mid + 2 }
        return [lo, hi]
    }
    readonly property var xs: hrs.map((h, i) => n > 1 ? Theme.chX0 + i * (tw - 2 * Theme.chX0) / (n - 1) : tw / 2)
    readonly property var ys: vals.map(v => base - (v - span[0]) / (span[1] - span[0]) * Theme.plotH * grow)
    readonly property real maxmm: Math.max(3, Math.max.apply(null, hrs.map(h => h.p).concat([0])))
    readonly property color topCol: Theme.tempCol(n > 0 ? Math.max.apply(null, vals) : 0)

    readonly property int hidx: {
        if (!hovered || n < 1) return -1
        if (hy < Theme.lblY - 8 || hy > Theme.barBase + 6) return -1
        let best = 0, bd = 1e9
        for (let i = 0; i < n; i++) {
            const d = Math.abs(xs[i] - hx)
            if (d < bd) { bd = d; best = i }
        }
        return best
    }
    readonly property int nowIdx: {
        if (!today || n < 1) return -1
        let best = 0, bd = 1e9
        for (let i = 0; i < n; i++) {
            const d = Math.abs(hrs[i].h - nowH)
            if (d < bd) { bd = d; best = i }
        }
        return best
    }

    // Catmull-Rom → кубическая Безье
    function seg(i) {
        const a = i > 0 ? i - 1 : i
        const b = i + 2 < n ? i + 2 : i + 1
        const x1 = xs[i], y1 = ys[i], x2 = xs[i + 1], y2 = ys[i + 1]
        const c1x = x1 + (x2 - xs[a]) / 6, c1y = y1 + (y2 - ys[a]) / 6
        const c2x = x2 - (xs[b] - x1) / 6, c2y = y2 - (ys[b] - y1) / 6
        return `C ${c1x} ${c1y} ${c2x} ${c2y} ${x2} ${y2} `
    }
    function segPath(i) {
        if (i + 1 >= n) return ""
        return `M ${xs[i]} ${ys[i]} ` + seg(i)
    }
    function areaPath() {
        if (n < 2) return ""
        let d = `M ${xs[0]} ${ys[0]} `
        for (let i = 0; i < n - 1; i++) d += seg(i)
        return d + `L ${xs[n - 1]} ${base} L ${xs[0]} ${base} Z`
    }

    SequentialAnimation on ringR {
        loops: Animation.Infinite
        running: root.visible && root.today
        NumberAnimation { to: 6.8; duration: 1047; easing.type: Easing.InOutSine }
        NumberAnimation { to: 3.6; duration: 1047; easing.type: Easing.InOutSine }
    }

    // направляющая под курсором
    Rectangle {
        visible: root.hidx >= 0
        x: root.hidx >= 0 ? root.xs[root.hidx] - 0.5 : 0
        y: Theme.lblY - 4; width: 1; height: Theme.barBase - Theme.lblY + 4
        color: Qt.rgba(1, 1, 1, 0.09)
    }

    // заливка под кривой
    Vec {
        FillPath {
            fillGradient: LinearGradient {
                x1: 0; y1: Theme.plotTop; x2: 0; y2: root.base
                GradientStop { position: 0; color: Theme.a(root.topCol, 0.26 * root.grow) }
                GradientStop { position: 1; color: Theme.a(root.topCol, 0) }
            }
            PathSvg { path: root.areaPath() }
        }
    }

    // линия: цвет каждого сегмента — по средней температуре
    Repeater {
        model: Math.max(0, root.n - 1)
        Vec {
            id: sg
            required property int index
            readonly property color col: Theme.tempCol((root.vals[index] + root.vals[index + 1]) / 2)
            LinePath {
                strokeColor: Theme.a(sg.col, 0.10)
                strokeWidth: 6
                capStyle: ShapePath.FlatCap
                PathSvg { path: root.segPath(sg.index) }
            }
            LinePath {
                strokeColor: Theme.a(sg.col, 0.95)
                strokeWidth: 2
                PathSvg { path: root.segPath(sg.index) }
            }
        }
    }

    // точки, подписи, часы, осадки
    Repeater {
        model: root.n
        Item {
            id: pt
            required property int index
            readonly property real cx: root.xs[index]
            readonly property real cy: root.ys[index]
            readonly property bool hot: index === root.hidx
            readonly property bool isNow: index === root.nowIdx
            readonly property color col: Theme.tempCol(root.vals[index])
            readonly property real mm: root.hrs[index].p
            readonly property real dr: hot ? 3.3 : 2.5
            readonly property color pcol: root.hrs[index].snowy ? Theme.mix(Theme.lavender, Theme.white, 0.55) : Theme.sky
            readonly property real bh: Math.max(3, mm / root.maxmm * Theme.barH) * root.grow

            Rectangle {
                x: pt.cx - pt.dr; y: pt.cy - pt.dr; width: pt.dr * 2; height: pt.dr * 2; radius: pt.dr
                color: Theme.a(pt.col, 0.95)
            }
            Rectangle {
                x: pt.cx - 1; y: pt.cy - 1; width: 2; height: 2; radius: 1
                color: Qt.rgba(1, 1, 1, 0.9)
            }
            Rectangle {
                visible: pt.isNow && root.hidx < 0
                x: pt.cx - root.ringR; y: pt.cy - root.ringR
                width: root.ringR * 2; height: root.ringR * 2; radius: root.ringR
                color: "transparent"
                border.width: 1.2
                border.color: Theme.a(pt.col, 0.60)
            }
            Lbl {
                px: pt.cx; py: pt.cy - 17; align: "c"
                text: Theme.tStr(root.vals[pt.index]); sz: 8.5
                col: (pt.hot || pt.isNow) ? Theme.text : Theme.subtext
                al: (pt.hot ? 0.98 : 0.85) * root.grow
                bold: pt.hot || pt.isNow
            }
            Lbl {
                px: pt.cx; py: Theme.hrY; align: "c"
                text: String(root.hrs[pt.index].h).padStart(2, "0"); sz: 8.5
                col: pt.hot ? Theme.text : Theme.subtext
                al: pt.hot ? 0.95 : 0.5
                bold: pt.hot
            }

            // осадки
            Rectangle {
                x: pt.cx - 5; y: Theme.barBase - 2; width: 10; height: 2; radius: 1
                color: Qt.rgba(1, 1, 1, 0.07)
            }
            Rectangle {
                visible: pt.mm > 0.05
                x: pt.cx - 5; y: Theme.barBase - pt.bh; width: 10; height: pt.bh; radius: 3
                color: Theme.a(pt.pcol, pt.hot ? 0.90 : 0.68)
            }
            Lbl {
                visible: pt.hot && pt.mm > 0.05
                px: pt.cx; py: Theme.barBase - pt.bh - 12; align: "c"
                text: pt.mm.toFixed(1); sz: 8; col: pt.pcol; al: 0.98; bold: true
            }
        }
    }
}
