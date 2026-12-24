import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import QtQuick.Shapes
import QtQuick.Effects

/*
  calendar — календарь-попап (порт calendaR.py на Quickshell)
  Catppuccin Mocha, aurora-фон, градиентная рамка, пружинные анимации.

  Запуск (демон):      qs -p ~/.config/waybar/quickshell/calendar -d
  Открыть / закрыть:   qs -p ~/.config/waybar/quickshell/calendar ipc call calendar toggle

  ‹ › / колесо — месяц (с Shift — год) · ← → (h l) — месяц · PgUp/PgDn — год
  t / Home / клик по «сегодня» или по названию месяца — текущий месяц
  Esc / q / ПКМ — закрыть
*/

ShellRoot {
    id: root

    // ═════════════ НАСТРОЙКИ ═════════════
    readonly property string anchorSide: "center"   // "center" | "left" | "right"
    readonly property int xOffset: 80                // отступ от края (только left / right)
    readonly property int topTarget: 42              // отступ сверху (под waybar)
    readonly property real cardOpacity: 0.96
    readonly property int firstWeekday: 0            // 0 = понедельник, 6 = воскресенье
    readonly property int idleFps: 20                // перерисовка aurora-фона

    // ═════════════ РАСКЛАДКА ═════════════
    readonly property int cardW: 360
    readonly property int cardR: 24
    readonly property int pad: 16
    readonly property int m: 22
    readonly property int headH: 68
    readonly property int gap: 9
    readonly property int fullW: cardW - 2 * pad
    readonly property int navH: 44
    readonly property int dowY: navH + 2
    readonly property int rowsY: dowY + 22
    readonly property int cellH: 34
    readonly property int wkW: 30
    readonly property int col0: 10 + wkW
    readonly property real cellW: (fullW - 10 - col0) / 7
    readonly property int gridH: rowsY + 6 * cellH + 8
    readonly property int yearH: 54
    readonly property int cardH: headH + gridH + gap + yearH + pad
    readonly property int tpW: 72
    readonly property int slideDist: 34
    readonly property real startY: -(cardH + 26)

    // ═════════════ СОСТОЯНИЕ ═════════════
    property bool winVisible: false
    property bool closing: false
    property var targetScreen: Quickshell.screens[0]
    property real t: 0
    readonly property real t0: Date.now()

    property int todayY: new Date().getFullYear()
    property int todayM: new Date().getMonth() + 1
    property int todayD: new Date().getDate()
    property int vy: todayY
    property int vm: todayM
    property int selKey: -1

    property real slideX: 0
    Behavior on slideX { id: slideBeh; SpringAnimation { spring: 2.8; damping: 0.45; epsilon: 0.01 } }
    property real selPop: 1
    Behavior on selPop { id: selBeh; SpringAnimation { spring: 3.2; damping: 0.26; epsilon: 0.002 } }
    readonly property bool isCurrentView: vy === todayY && vm === todayM
    property real tp: isCurrentView ? 0 : 1
    Behavior on tp { SpringAnimation { spring: 3.0; damping: 0.45; epsilon: 0.002 } }

    // ═════════════ ДАТЫ ═════════════
    function dayKey(y, mo, d) { return y * 10000 + mo * 100 + d }

    function mkDate(y, mo, d) {                 // Date с учётом лет < 100
        const dt = new Date(2000, 0, 1)
        dt.setFullYear(y, mo - 1, d)
        return dt
    }

    function buildCells(vy, vm, fw, ty, tm, td) {
        const first = mkDate(vy, vm, 1)
        const wd = (first.getDay() + 6) % 7
        const off = (wd - fw + 7) % 7
        const out = []
        for (let i = 0; i < 42; i++) {
            const d = mkDate(vy, vm, 1 - off + i)
            const y = d.getFullYear(), mo = d.getMonth() + 1, dd = d.getDate()
            out.push({
                y: y, m: mo, d: dd,
                wd: (d.getDay() + 6) % 7,
                other: (y !== vy || mo !== vm),
                isToday: (y === ty && mo === tm && dd === td),
                key: dayKey(y, mo, dd)
            })
        }
        return out
    }

    function isoWeek(y, mo, d) {                // ISO-неделя
        const dt = new Date(Date.UTC(2000, 0, 1))
        dt.setUTCFullYear(y, mo - 1, d)
        const dn = dt.getUTCDay() || 7
        dt.setUTCDate(dt.getUTCDate() + 4 - dn)
        const ys = new Date(Date.UTC(2000, 0, 1))
        ys.setUTCFullYear(dt.getUTCFullYear(), 0, 1)
        return Math.ceil(((dt - ys) / 86400000 + 1) / 7)
    }

    function dayOfYear(y, mo, d) {
        const a = new Date(Date.UTC(2000, 0, 1)); a.setUTCFullYear(y, mo - 1, d)
        const b = new Date(Date.UTC(2000, 0, 1)); b.setUTCFullYear(y, 0, 1)
        return Math.round((a - b) / 86400000) + 1
    }

    function isLeap(y) { return (y % 4 === 0 && y % 100 !== 0) || y % 400 === 0 }

    readonly property var cells: buildCells(vy, vm, firstWeekday, todayY, todayM, todayD)
    readonly property var weekNums: {
        const out = []
        for (let r = 0; r < 6; r++) {
            let c = cells[r * 7]
            for (let i = 0; i < 7; i++)
                if (cells[r * 7 + i].wd === 3) { c = cells[r * 7 + i]; break }   // неделя считается по четвергу
            out.push(isoWeek(c.y, c.m, c.d))
        }
        return out
    }
    readonly property int todayRow: {
        for (let i = 0; i < 42; i++)
            if (cells[i].isToday) return Math.floor(i / 7)
        return -1
    }
    readonly property int yearDays: isLeap(todayY) ? 366 : 365
    readonly property int yearDoy: dayOfYear(todayY, todayM, todayD)
    readonly property int todayIso: isoWeek(todayY, todayM, todayD)
    readonly property int todayWd: (mkDate(todayY, todayM, todayD).getDay() + 6) % 7

    function refreshToday() {
        const n = new Date()
        const y = n.getFullYear(), mo = n.getMonth() + 1, d = n.getDate()
        if (y !== todayY || mo !== todayM || d !== todayD) {
            todayY = y; todayM = mo; todayD = d
        }
    }

    // ═════════════ ДЕЙСТВИЯ ═════════════
    function moveTo(y, mo, dir) {
        if (y === vy && mo === vm) return
        vy = y
        vm = mo
        slideBeh.enabled = false
        slideX = slideDist * dir
        slideBeh.enabled = true
        slideX = 0
    }

    function shift(delta) {
        const mm = vm - 1 + delta
        moveTo(vy + Math.floor(mm / 12), ((mm % 12) + 12) % 12 + 1, delta > 0 ? 1 : -1)
    }

    function shiftYear(delta) {
        moveTo(Theme.clamp(vy + delta, 1, 9998), vm, delta > 0 ? 1 : -1)
    }

    function popSel() {
        selBeh.enabled = false
        selPop = 0.5
        selBeh.enabled = true
        selPop = 1
    }

    function goToday() {
        const dir = (todayY * 100 + todayM) > (vy * 100 + vm) ? 1 : -1
        moveTo(todayY, todayM, dir)
        selKey = dayKey(todayY, todayM, todayD)
        popSel()
    }

    function clickDay(c) {
        selKey = c.key
        popSel()
        if (c.y !== vy || c.m !== vm)
            moveTo(c.y, c.m, (c.y * 100 + c.m) > (vy * 100 + vm) ? 1 : -1)
    }

    property real wheelAcc: 0

    function onKey(e) {
        const k = e.key
        const tx = (e.text || "").toLowerCase()
        if (k === Qt.Key_Escape || tx === "q" || tx === "й") closeAnimated()
        else if (k === Qt.Key_Left || tx === "h" || tx === "р") shift(-1)
        else if (k === Qt.Key_Right || tx === "l" || tx === "д") shift(1)
        else if (k === Qt.Key_PageUp) shiftYear(-1)
        else if (k === Qt.Key_PageDown) shiftYear(1)
        else if (k === Qt.Key_Home || tx === "t" || tx === "е") goToday()
    }

    // ═════════════ ОТКРЫТЬ / ЗАКРЫТЬ ═════════════
    function pickScreen() {
        const mon = Hyprland.focusedMonitor
        if (mon) {
            for (const s of Quickshell.screens)
                if (s.name === mon.name) return s
        }
        return Quickshell.screens[0]
    }

    function resetState() {
        refreshToday()
        vy = todayY
        vm = todayM
        selKey = -1
        slideBeh.enabled = false
        slideX = 0
        slideBeh.enabled = true
        card.y = startY
        card.opacity = 0
    }

    function open() {
        if (winVisible) return
        targetScreen = pickScreen()
        resetState()
        winVisible = true
        openStart.restart()
    }

    function closeAnimated() {
        if (!winVisible || closing) return
        closing = true
        openAnim.stop()
        closeAnim.restart()
    }

    function shutdown() {
        winVisible = false
        closing = false
    }

    IpcHandler {
        target: "calendar"
        function toggle(): void {
            if (root.winVisible) root.closeAnimated()
            else root.open()
        }
        function open(): void { root.open() }
        function close(): void { root.closeAnimated() }
    }

    Timer {                                   // кадры aurora-фона
        interval: Math.round(1000 / root.idleFps)
        running: root.winVisible
        repeat: true
        onTriggered: root.t = (Date.now() - root.t0) / 1000
    }
    Timer {                                   // смена суток при открытом окне
        interval: 1000
        running: root.winVisible
        repeat: true
        onTriggered: root.refreshToday()
    }
    Timer {
        id: openStart
        interval: 40
        onTriggered: {
            openAnim.restart()
            grid.play()
            year.play()
        }
    }

    // ═════════════ ОКНО ═════════════
    PanelWindow {
        id: win

        visible: root.winVisible
        screen: root.targetScreen
        color: "transparent"

        anchors {
            top: true
            left: root.anchorSide === "left"
            right: root.anchorSide === "right"
        }
        margins {
            left: root.anchorSide === "left" ? root.xOffset - root.m : 0
            right: root.anchorSide === "right" ? root.xOffset - root.m : 0
        }
        implicitWidth: root.cardW + 2 * root.m
        implicitHeight: root.topTarget + root.cardH + root.m
        exclusionMode: ExclusionMode.Ignore

        WlrLayershell.namespace: "calendaR"
        WlrLayershell.layer: WlrLayer.Overlay
        // если клавиши не ловятся сразу после открытия — поставь WlrKeyboardFocus.Exclusive
        WlrLayershell.keyboardFocus: root.winVisible && !root.closing
                                     ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        mask: Region { item: card }

        Item {
            anchors.fill: parent
            focus: true
            Keys.onPressed: (e) => { root.onKey(e); e.accepted = true }
        }

        ParallelAnimation {
            id: openAnim
            NumberAnimation {
                target: card; property: "y"
                from: root.startY; to: root.topTarget
                duration: 550
                easing.type: Easing.OutBack; easing.overshoot: 1.5
            }
            NumberAnimation { target: card; property: "opacity"; from: 0; to: 1; duration: 183 }
        }
        ParallelAnimation {
            id: closeAnim
            NumberAnimation {
                target: card; property: "y"
                to: root.startY
                duration: 260
                easing.type: Easing.InCubic
            }
            NumberAnimation { target: card; property: "opacity"; to: 0; duration: 260 }
            onFinished: root.shutdown()
        }

        // ── вспомогательные компоненты ──
        component Blob: Shape {
            id: bl
            property real cx: 0
            property real cy: 0
            property real rad: 100
            property color col: "white"
            property real a: 0.1
            x: cx - rad; y: cy - rad
            width: rad * 2; height: rad * 2
            ShapePath {
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: bl.rad; centerY: bl.rad; centerRadius: bl.rad
                    focalX: bl.rad; focalY: bl.rad
                    GradientStop { position: 0; color: Theme.alpha(bl.col, bl.a) }
                    GradientStop { position: 1; color: Theme.alpha(bl.col, 0) }
                }
                startX: 0; startY: 0
                PathLine { x: bl.width; y: 0 }
                PathLine { x: bl.width; y: bl.height }
                PathLine { x: 0; y: bl.height }
                PathLine { x: 0; y: 0 }
            }
        }

        component Ring: Shape {
            id: rg
            property real rad: 24
            property real lw: 1.5
            property color c0: "white"
            property color c1: "white"
            property color c2: "white"
            readonly property real ri: Math.max(0, rad - lw)
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillRule: ShapePath.OddEvenFill
                fillGradient: LinearGradient {
                    x1: 0; y1: 0; x2: rg.width; y2: rg.height
                    GradientStop { position: 0.0; color: rg.c0 }
                    GradientStop { position: 0.5; color: rg.c1 }
                    GradientStop { position: 1.0; color: rg.c2 }
                }
                startX: rg.rad; startY: 0
                PathLine { x: rg.width - rg.rad; y: 0 }
                PathArc { x: rg.width; y: rg.rad; radiusX: rg.rad; radiusY: rg.rad }
                PathLine { x: rg.width; y: rg.height - rg.rad }
                PathArc { x: rg.width - rg.rad; y: rg.height; radiusX: rg.rad; radiusY: rg.rad }
                PathLine { x: rg.rad; y: rg.height }
                PathArc { x: 0; y: rg.height - rg.rad; radiusX: rg.rad; radiusY: rg.rad }
                PathLine { x: 0; y: rg.rad }
                PathArc { x: rg.rad; y: 0; radiusX: rg.rad; radiusY: rg.rad }
                PathMove { x: rg.lw + rg.ri; y: rg.lw }
                PathLine { x: rg.width - rg.lw - rg.ri; y: rg.lw }
                PathArc { x: rg.width - rg.lw; y: rg.lw + rg.ri; radiusX: rg.ri; radiusY: rg.ri }
                PathLine { x: rg.width - rg.lw; y: rg.height - rg.lw - rg.ri }
                PathArc { x: rg.width - rg.lw - rg.ri; y: rg.height - rg.lw; radiusX: rg.ri; radiusY: rg.ri }
                PathLine { x: rg.lw + rg.ri; y: rg.height - rg.lw }
                PathArc { x: rg.lw; y: rg.height - rg.lw - rg.ri; radiusX: rg.ri; radiusY: rg.ri }
                PathLine { x: rg.lw; y: rg.lw + rg.ri }
                PathArc { x: rg.lw + rg.ri; y: rg.lw; radiusX: rg.ri; radiusY: rg.ri }
            }
        }

        // ═════════════ КАРТОЧКА ═════════════
        Item {
            id: card
            x: root.m
            y: root.startY
            width: root.cardW
            height: root.cardH
            opacity: 0
            layer.enabled: opacity < 0.999

            Repeater {                          // тень
                model: 9
                Rectangle {
                    required property int index
                    readonly property real e: 15 * (9 - index) / 9
                    x: -e; y: 5 - e
                    width: root.cardW + 2 * e; height: root.cardH + 2 * e
                    radius: root.cardR + e
                    color: Qt.rgba(0, 0, 0, 0.50 / 9)
                }
            }
            Repeater {                          // свечение lavender
                model: 8
                Rectangle {
                    required property int index
                    readonly property real e: 13 * (8 - index) / 8
                    x: -e; y: -e
                    width: root.cardW + 2 * e; height: root.cardH + 2 * e
                    radius: root.cardR + e
                    color: Theme.alpha(Theme.lavender, 0.15 / 8)
                }
            }

            MouseArea {                         // ПКМ — закрыть
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                onClicked: root.closeAnimated()
            }

            WheelHandler {                      // колесо: месяц, с Shift — год
                onWheel: (e) => {
                    const dy = e.angleDelta.y !== 0 ? e.angleDelta.y : e.angleDelta.x
                    root.wheelAcc += dy / 120
                    if (Math.abs(root.wheelAcc) >= 1) {
                        const d = root.wheelAcc > 0 ? -1 : 1
                        root.wheelAcc = 0
                        if (e.modifiers & Qt.ShiftModifier) root.shiftYear(d)
                        else root.shift(d)
                    }
                }
            }

            Rectangle {
                id: maskRect
                anchors.fill: parent
                radius: root.cardR
                visible: false
                layer.enabled: true
            }

            Item {
                id: content
                anchors.fill: parent
                layer.enabled: true
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: maskRect
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1.0
                }

                // ── фон ──
                Shape {
                    anchors.fill: parent
                    ShapePath {
                        strokeColor: "transparent"
                        fillGradient: LinearGradient {
                            x1: 0; y1: 0; x2: root.cardW; y2: root.cardH
                            GradientStop {
                                position: 0
                                color: Theme.alpha(Theme.mix(Qt.rgba(0.105, 0.105, 0.155, 1), Theme.tint, 0.42),
                                                   root.cardOpacity)
                            }
                            GradientStop {
                                position: 1
                                color: Theme.alpha(Theme.mix(Qt.rgba(0.040, 0.040, 0.070, 1), Theme.tint, 0.26),
                                                   root.cardOpacity)
                            }
                        }
                        startX: 0; startY: 0
                        PathLine { x: root.cardW; y: 0 }
                        PathLine { x: root.cardW; y: root.cardH }
                        PathLine { x: 0; y: root.cardH }
                        PathLine { x: 0; y: 0 }
                    }
                }
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.10) }
                        GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.40) }
                    }
                }
                Blob {
                    cx: root.cardW * (0.14 + 0.14 * Math.sin(root.t * 0.31))
                    cy: root.cardH * (0.16 + 0.12 * Math.cos(root.t * 0.23))
                    rad: 250; col: Theme.lavender; a: 0.22
                }
                Blob {
                    cx: root.cardW * (0.90 + 0.10 * Math.cos(root.t * 0.27 + 1.0))
                    cy: root.cardH * (0.90 + 0.07 * Math.sin(root.t * 0.19))
                    rad: 280; col: Theme.mauve; a: 0.19
                }
                Blob {
                    cx: root.cardW * (0.60 + 0.20 * Math.sin(root.t * 0.17 + 2.0))
                    cy: root.cardH * (0.50 + 0.30 * Math.cos(root.t * 0.21 + 0.5))
                    rad: 180; col: Theme.mix(Theme.lavender, Theme.white, 0.45); a: 0.06
                }
                Blob {
                    cx: root.cardW * (0.85 + 0.08 * Math.sin(root.t * 0.22))
                    cy: root.cardH * (0.45 + 0.12 * Math.cos(root.t * 0.26))
                    rad: 150; col: Theme.peach; a: 0.05
                }
                Blob { cx: 70; cy: -20; rad: 300; col: Theme.white; a: 0.085 }

                // ── шапка ──
                Rectangle {                     // «листок календаря»
                    x: root.pad; y: 14
                    width: 34; height: 34
                    radius: 11
                    gradient: Gradient {
                        GradientStop { position: 0; color: Theme.mix(Theme.lavender, Theme.white, 0.25) }
                        GradientStop { position: 1; color: Theme.mauve }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 3
                        text: Theme.monthsAbr[root.todayM - 1].toUpperCase()
                        color: Theme.dark; opacity: 0.65
                        font.family: Theme.font; font.bold: true
                        font.pixelSize: 8; font.letterSpacing: 0.6
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 11
                        text: String(root.todayD)
                        color: Theme.dark; opacity: 0.92
                        font.family: Theme.font; font.bold: true; font.pixelSize: 16
                    }
                }
                Text {
                    x: root.pad + 34 + 11; y: 13
                    text: Theme.dowFull[root.todayWd]
                    color: Theme.text; opacity: 0.97
                    font.family: Theme.font; font.bold: true; font.pixelSize: 15
                }
                Text {
                    x: root.pad + 34 + 11; y: 33
                    text: root.todayD + " " + Theme.monthsGen[root.todayM - 1] + " " + root.todayY
                    color: Theme.subtext; opacity: 0.55
                    font.family: Theme.font; font.pixelSize: 10
                }

                Pill {                          // esc
                    x: root.cardW - root.pad - 36; y: 22
                    width: 36; height: 19
                    label: "esc"
                }
                Pill {                          // «сегодня» — когда открыт другой месяц
                    readonly property real tpA: Math.max(0, Math.min(1, root.tp))
                    x: root.cardW - root.pad - 36 - 6 - root.tpW
                    y: 22 + (1 - tpA) * 4
                    width: root.tpW; height: 19
                    label: Theme.lToday
                    a: tpA
                    active: root.tp > 0.4
                    onClicked: root.goToday()
                }

                Rectangle {                     // разделитель
                    x: root.pad; y: 56
                    width: root.cardW - 2 * root.pad; height: 1
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.0) }
                        GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.12) }
                        GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                    }
                }

                // ══ сетка месяца ══
                CalTile {
                    id: grid
                    order: 0
                    acc: Theme.lavender
                    x: root.pad; y: root.headH
                    width: root.fullW; height: root.gridH

                    readonly property real fade: 1.0 - Math.min(1, Math.abs(root.slideX) / root.slideDist) * 0.85

                    NavButton {
                        x: 10; y: 8; width: 30; height: 28
                        dir: -1
                        onClicked: root.shift(-1)
                    }
                    NavButton {
                        x: grid.width - 40; y: 8; width: 30; height: 28
                        dir: 1
                        onClicked: root.shift(1)
                    }

                    // заголовок месяца (едет вместе с сеткой)
                    Text {
                        id: tName
                        x: grid.width / 2 - (tName.width + 8 + tYear.width) / 2 + root.slideX * 0.5
                        y: 11
                        text: Theme.months[root.vm - 1]
                        color: Theme.text; opacity: 0.97 * grid.fade
                        font.family: Theme.font; font.bold: true; font.pixelSize: 16
                    }
                    Text {
                        id: tYear
                        x: tName.x + tName.width + 8
                        y: 13
                        text: String(root.vy)
                        color: Theme.lavender; opacity: 0.92 * grid.fade
                        font.family: Theme.font; font.bold: true; font.pixelSize: 13
                    }
                    MouseArea {                 // клик по заголовку — вернуться к сегодня
                        x: 50; y: 8; width: grid.width - 100; height: 28
                        acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.goToday()
                    }

                    Rectangle {
                        x: 10; y: root.navH - 1
                        width: grid.width - 20; height: 1
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.0) }
                            GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.10) }
                            GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                        }
                    }

                    // сетка с эффектом «выезда»
                    Item {
                        x: 6; y: root.dowY - 2
                        width: grid.width - 12; height: grid.height - root.dowY
                        clip: true
                        opacity: grid.fade

                        Item {
                            x: root.slideX - 6
                            y: -(root.dowY - 2)
                            width: grid.width; height: grid.height

                            Text {
                                x: 10 + root.wkW / 2 - 2 - width / 2; y: root.dowY + 6
                                text: Theme.lWeek
                                color: Theme.subtext; opacity: 0.35
                                font.family: Theme.font; font.pixelSize: 9
                            }
                            Repeater {
                                model: 7
                                Text {
                                    required property int index
                                    readonly property int wd: (root.firstWeekday + index) % 7
                                    x: root.col0 + index * root.cellW + root.cellW / 2 - width / 2
                                    y: root.dowY + 4
                                    text: Theme.dow[wd]
                                    color: wd >= 5 ? Theme.red : Theme.peach
                                    opacity: 0.85
                                    font.family: Theme.font; font.bold: true; font.pixelSize: 10
                                }
                            }

                            Rectangle {         // подсветка текущей недели
                                visible: root.todayRow >= 0
                                x: 8; y: root.rowsY + Math.max(0, root.todayRow) * root.cellH + 1
                                width: grid.width - 16; height: root.cellH - 2
                                radius: 11
                                color: Qt.rgba(1, 1, 1, 0.045)
                            }
                            Repeater {          // номера недель
                                model: 6
                                Text {
                                    required property int index
                                    x: 10 + root.wkW - 2 - width
                                    y: root.rowsY + index * root.cellH + root.cellH / 2 - 6
                                    text: String(root.weekNums[index])
                                    color: Theme.green
                                    opacity: index === root.todayRow ? 0.80 : 0.45
                                    font.family: Theme.font; font.pixelSize: 10
                                }
                            }

                            Repeater {          // 42 дня
                                model: 42
                                DayCell {
                                    required property int index
                                    readonly property var cd: root.cells[index]
                                    x: root.col0 + (index % 7) * root.cellW + 2
                                    y: root.rowsY + Math.floor(index / 7) * root.cellH + 3
                                    width: root.cellW - 4
                                    height: root.cellH - 6
                                    dayNum: cd.d
                                    other: cd.other
                                    weekend: cd.wd >= 5
                                    isToday: cd.isToday
                                    selected: root.selKey === cd.key
                                    selPop: root.selPop
                                    t: root.t
                                    onClicked: root.clickDay(cd)
                                }
                            }
                        }
                    }
                }

                // ══ «сколько года прошло» ══
                CalTile {
                    id: year
                    order: 1
                    acc: Theme.mauve
                    x: root.pad; y: root.headH + root.gridH + root.gap
                    width: root.fullW; height: root.yearH

                    readonly property real pct: root.yearDoy / root.yearDays * 100.0 * (1 - Math.pow(1 - year.grow, 3))
                    readonly property real bx: 12
                    readonly property real by: 29
                    readonly property real bw: year.width - 24
                    readonly property real bh: 7
                    readonly property real fw: pct > 0.4 ? Math.max(bh, bw * pct / 100.0) : 0

                    Text {
                        id: yT
                        x: 12; y: 10
                        text: String(root.todayY)
                        color: Theme.text; opacity: 0.92
                        font.family: Theme.font; font.bold: true; font.pixelSize: 11
                    }
                    Text {
                        x: 12 + yT.width + 8; y: 10
                        text: Theme.lYearDay + " " + root.yearDoy + " " + Theme.lOf + " " + root.yearDays
                        color: Theme.subtext; opacity: 0.65
                        font.family: Theme.font; font.pixelSize: 10
                    }
                    Text {
                        id: pT
                        x: year.width - 12 - width; y: 10
                        text: year.pct.toFixed(0) + "%"
                        color: Theme.lavender; opacity: 0.95
                        font.family: Theme.font; font.bold: true; font.pixelSize: 11
                    }
                    Text {
                        x: year.width - 12 - pT.width - 8 - width; y: 10
                        text: Theme.lWeekN + " " + root.todayIso
                        color: Theme.subtext; opacity: 0.60
                        font.family: Theme.font; font.pixelSize: 10
                    }

                    Rectangle {                 // трек
                        x: year.bx; y: year.by
                        width: year.bw; height: year.bh; radius: year.bh / 2
                        color: Qt.rgba(1, 1, 1, 0.07)
                    }
                    Repeater {                  // свечение заполненной части
                        model: 5
                        Rectangle {
                            required property int index
                            readonly property real e: 5 * (5 - index) / 5
                            visible: year.fw > 0
                            x: year.bx - e; y: year.by - e
                            width: year.fw + 2 * e; height: year.bh + 2 * e
                            radius: year.bh / 2 + e
                            color: Theme.alpha(Theme.lavender, 0.30 / 5)
                        }
                    }
                    Rectangle {
                        visible: year.fw > 0
                        x: year.bx; y: year.by
                        width: year.fw; height: year.bh; radius: year.bh / 2
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Theme.alpha(Theme.lavender, 0.85) }
                            GradientStop { position: 1; color: Theme.alpha(Theme.mix(Theme.mauve, Theme.white, 0.30), 0.98) }
                        }
                    }
                }
            }

            // ── рамка ──
            Ring {
                anchors.fill: parent
                rad: root.cardR
                lw: 1.5
                c0: Theme.alpha(Theme.mix(Theme.lavender, Theme.white, 0.35), 0.95)
                c1: Theme.alpha(Theme.mauve, 0.26)
                c2: Theme.alpha(Theme.lavender, 0.72)
            }
            Rectangle {
                x: 2.3; y: 2.3
                width: root.cardW - 4.6; height: root.cardH - 4.6
                radius: root.cardR - 2.3
                color: "transparent"
                border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.05)
            }
        }
    }
}
