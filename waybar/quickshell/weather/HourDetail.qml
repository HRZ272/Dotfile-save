import QtQuick
import QtQuick.Shapes

// Все 24 часа выбранного дня: температура, иконки, осадки, шанс осадков, ветер.
// Наведи курсор на час — сверху появятся подробности.
Tile {
    id: root
    property var day: null
    property real nowH: 12
    property bool today: false
    property real ringR: 5.2
    signal closeRequested()

    acc: day ? Theme.condColor(day.kind) : Theme.lavender

    // ── геометрия внутри панели ──
    readonly property real x0: 62
    readonly property real x1: width - 22
    readonly property real plotTop: 68
    readonly property real plotH: 48
    readonly property real base: plotTop + plotH
    readonly property real hrY: 128
    readonly property real iconY: 154
    readonly property real barBase: 194
    readonly property real barMax: 22
    readonly property real ppY: 199
    readonly property real windY: 217

    readonly property var hrs: day ? day.hours : []
    readonly property int n: hrs.length
    readonly property real sp: n > 1 ? (x1 - x0) / (n - 1) : 30
    readonly property var vals: hrs.map(h => h.t)
    readonly property var span: {
        if (n === 0) return [0, 1]
        let lo = Math.min.apply(null, vals), hi = Math.max.apply(null, vals)
        if (hi - lo < 4) { const mid = (hi + lo) / 2; lo = mid - 2; hi = mid + 2 }
        return [lo, hi]
    }
    readonly property var xs: hrs.map((h, i) => n > 1 ? x0 + i * sp : width / 2)
    readonly property var ys: vals.map(v => base - (v - span[0]) / (span[1] - span[0]) * plotH * grow)
    readonly property real maxmm: Math.max(2, Math.max.apply(null, hrs.map(h => h.p).concat([0])))
    readonly property color topCol: Theme.tempCol(n > 0 ? Math.max.apply(null, vals) : 0)
    readonly property int nowIdx: (today && n > 0) ? Math.max(0, Math.min(n - 1, Math.floor(nowH))) : -1

    readonly property int hidx: {
        if (!hovered || n < 1) return -1
        if (hpos.y < 46 || hpos.x < x0 - sp / 2 || hpos.x > x1 + sp / 2) return -1
        let best = 0, bd = 1e9
        for (let i = 0; i < n; i++) {
            const dd = Math.abs(xs[i] - hpos.x)
            if (dd < bd) { bd = dd; best = i }
        }
        return best
    }
    readonly property var hot: hidx >= 0 ? hrs[hidx] : null

    function p2(v) { return (v < 10 ? "0" : "") + v }

    readonly property string title: day
        ? Theme.weekdays[(day.date.getDay() + 6) % 7] + ", " + day.date.getDate() + " " + Theme.months[day.date.getMonth() + 1] + "  ·  по часам"
        : ""

    readonly property string info: {
        if (!day) return ""
        if (hot) {
            let s = p2(hot.h) + ":00  ·  " + Theme.tStr(hot.t) + " (ощущ. " + Theme.tStr(hot.feels) + ")  ·  " + hot.desc
            if (hot.p >= 0.05) s += "  ·  осадки " + hot.p.toFixed(1) + " мм"
            if (hot.pp >= 0) s += "  ·  шанс " + hot.pp + "%"
            return s + "  ·  ветер " + hot.wind + " км/ч  ·  влажн. " + hot.hum + "%"
        }
        return "▲ " + Theme.tStr(day.max) + "   ▼ " + Theme.tStr(day.min) + "  ·  " + day.desc
               + "  ·  " + (day.precip >= 0.05 ? day.precip.toFixed(1) + " мм" : "без осадков")
               + "  ·  восход " + day.sunrise + ", закат " + day.sunset
    }

    // Catmull-Rom → кубическая Безье
    function seg(i) {
        const a = i > 0 ? i - 1 : i
        const b = i + 2 < n ? i + 2 : i + 1
        const px1 = xs[i], py1 = ys[i], px2 = xs[i + 1], py2 = ys[i + 1]
        const c1x = px1 + (px2 - xs[a]) / 6, c1y = py1 + (py2 - ys[a]) / 6
        const c2x = px2 - (xs[b] - px1) / 6, c2y = py2 - (ys[b] - py1) / 6
        return `C ${c1x} ${c1y} ${c2x} ${c2y} ${px2} ${py2} `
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

    onDayChanged: if (day && root.enter > 0.5) replayGrow()   // при первом показе график растит play()

    SequentialAnimation on ringR {
        loops: Animation.Infinite
        running: root.visible && root.today
        NumberAnimation { to: 6.8; duration: 1047; easing.type: Easing.InOutSine }
        NumberAnimation { to: 3.6; duration: 1047; easing.type: Easing.InOutSine }
    }

    // ── шапка ──
    Lbl { px: 14; py: 10; text: root.title; sz: 11.5; bold: true; al: 0.95; spacing: 1.2 }
    Lbl {
        px: 14; py: 28
        text: root.info
        sz: 10
        col: root.hot ? Theme.text : Theme.subtext
        al: root.hot ? 0.95 : 0.80
        maxw: root.width - 14 - 100
    }
    Rectangle {
        x: root.width - 12 - 78; y: 9; width: 78; height: 19; radius: 7
        color: Qt.rgba(1, 1, 1, cph.hovered ? 0.12 : 0.06)
        border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.09)
        Lbl { px: parent.width / 2 - 5; py: 3; align: "c"; text: "свернуть"; sz: 9.5; col: Theme.subtext; al: 0.75 }
        Chevron { x: parent.width - 14; y: 9.5; up: true; s: 0.8; al: 0.6 }
        HoverHandler { id: cph; cursorShape: Qt.PointingHandCursor }
        TapHandler { acceptedButtons: Qt.LeftButton; onTapped: root.closeRequested() }
    }

    // ночные часы чуть темнее
    Repeater {
        model: root.n
        Rectangle {
            required property int index
            visible: root.hrs[index].night
            x: root.xs[index] - root.sp / 2
            y: 46; width: root.sp; height: root.height - 54
            color: Qt.rgba(0, 0, 0, 0.13)
        }
    }

    // направляющая / колонка под курсором
    Rectangle {
        visible: root.hidx >= 0
        x: root.hidx >= 0 ? root.xs[root.hidx] - root.sp / 2 : 0
        y: 46; width: root.sp; height: root.height - 54; radius: 8
        color: Qt.rgba(1, 1, 1, 0.06)
    }

    // подписи строк
    Lbl { px: 14; py: root.barBase - 15; text: "осадки"; sz: 8.5; col: Theme.subtext; al: 0.5 }
    Lbl { px: 14; py: root.ppY; text: "шанс"; sz: 8.5; col: Theme.subtext; al: 0.5 }
    Lbl { px: 14; py: root.windY; text: "ветер"; sz: 8.5; col: Theme.subtext; al: 0.5 }

    // ── заливка под кривой ──
    Vec {
        FillPath {
            fillGradient: LinearGradient {
                x1: 0; y1: root.plotTop; x2: 0; y2: root.base
                GradientStop { position: 0; color: Theme.a(root.topCol, 0.26 * root.grow) }
                GradientStop { position: 1; color: Theme.a(root.topCol, 0) }
            }
            PathSvg { path: root.areaPath() }
        }
    }

    // ── линия: цвет сегмента — по средней температуре ──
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

    // ── по каждому часу ──
    Repeater {
        model: root.n
        Item {
            id: pt
            required property int index
            readonly property real cx: root.xs[index]
            readonly property real cy: root.ys[index]
            readonly property var hr: root.hrs[index]
            readonly property bool hot: index === root.hidx
            readonly property bool isNow: index === root.nowIdx
            readonly property color col: Theme.tempCol(hr.t)
            readonly property real dr: hot ? 3.3 : 2.4
            readonly property color pcol: hr.snowy ? Theme.mix(Theme.lavender, Theme.white, 0.55) : Theme.sky
            readonly property real bh: Math.max(3, hr.p / root.maxmm * root.barMax) * root.grow

            // точка
            Rectangle {
                x: pt.cx - pt.dr; y: pt.cy - pt.dr; width: pt.dr * 2; height: pt.dr * 2; radius: pt.dr
                color: Theme.a(pt.col, 0.95)
            }
            Rectangle {
                x: pt.cx - 1; y: pt.cy - 1; width: 2; height: 2; radius: 1
                color: Qt.rgba(1, 1, 1, 0.9)
            }
            Rectangle {      // «сейчас»
                visible: pt.isNow && root.hidx < 0
                x: pt.cx - root.ringR; y: pt.cy - root.ringR
                width: root.ringR * 2; height: root.ringR * 2; radius: root.ringR
                color: "transparent"
                border.width: 1.2
                border.color: Theme.a(pt.col, 0.60)
            }
            Lbl {
                px: pt.cx; py: pt.cy - 16; align: "c"
                text: Theme.tStr(pt.hr.t); sz: 8
                col: (pt.hot || pt.isNow) ? Theme.text : Theme.subtext
                al: (pt.hot ? 0.98 : 0.80) * root.grow
                bold: pt.hot || pt.isNow
            }

            // час
            Lbl {
                px: pt.cx; py: root.hrY; align: "c"
                text: root.p2(pt.hr.h); sz: 8.5
                col: (pt.hot || pt.isNow) ? Theme.text : Theme.subtext
                al: pt.hot ? 0.98 : (pt.isNow ? 0.95 : 0.55)
                bold: pt.hot || pt.isNow
            }

            // осадки (мм)
            Rectangle {
                x: pt.cx - 4.5; y: root.barBase - 2; width: 9; height: 2; radius: 1
                color: Qt.rgba(1, 1, 1, 0.07)
            }
            Rectangle {
                visible: pt.hr.p > 0.05
                x: pt.cx - 4.5; y: root.barBase - pt.bh; width: 9; height: pt.bh; radius: 3
                color: Theme.a(pt.pcol, pt.hot ? 0.92 : 0.68)
            }

            // шанс осадков, %
            Lbl {
                visible: pt.hr.pp >= 0
                px: pt.cx; py: root.ppY; align: "c"
                text: pt.hr.pp + (pt.hot ? "%" : "")
                sz: 8
                col: pt.hr.pp >= 50 ? pt.pcol : Theme.subtext
                al: (pt.hr.pp >= 50 ? 0.95 : 0.50) * root.grow
                bold: pt.hr.pp >= 50
            }

            // ветер, км/ч
            Lbl {
                px: pt.cx; py: root.windY; align: "c"
                text: String(pt.hr.wind); sz: 8.5
                col: Theme.mix(Theme.subtext, Theme.peach, Math.max(0, Math.min(1, (pt.hr.wind - 15) / 30)))
                al: (pt.hot ? 0.98 : 0.72) * root.grow
                bold: pt.hot || pt.hr.wind >= 30
            }
        }
    }

    // ── иконки погоды по часам ──
    Repeater {
        model: root.n
        WeatherIcon {
            required property int index
            x: root.xs[index]; y: root.iconY
            sz: 0.42
            kind: root.hrs[index].kind
            phase: root.day ? root.day.moon : "Full Moon"
            running: false
            opacity: (index === root.hidx ? 1.0 : 0.88) * root.grow
        }
    }
}
