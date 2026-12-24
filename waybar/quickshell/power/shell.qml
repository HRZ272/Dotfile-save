import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import QtQuick.Shapes
import QtQuick.Effects

/*
  power — меню питания (порт waybar-power.py на Quickshell)
  Catppuccin Mocha, aurora-фон, градиентная рамка, пружинные кнопки,
  подтверждение прямо в карточке (таймер + защита от случайного двойного клика).

  Запуск (демон):      qs -p ~/.config/waybar/quickshell/power -d
  Открыть / закрыть:   qs -p ~/.config/waybar/quickshell/power ipc call power toggle

  Клавиши: Esc/q закрыть (в подтверждении — отмена) · 1-5 выбрать · стрелки/Tab фокус
           Enter/Space нажать · в подтверждении: Enter/y выполнить, n отмена · ПКМ закрыть
*/

ShellRoot {
    id: root

    // ═════════════ НАСТРОЙКИ ═════════════
    readonly property string anchorSide: "right"   // "left" | "right"
    readonly property int xOffset: 12              // отступ от края (под кнопку питания в waybar)
    readonly property int topTarget: 42            // отступ сверху (под waybar)
    readonly property real cardOpacity: 0.96
    readonly property real confirmTimeout: 6.0     // сек до авто-отмены подтверждения
    readonly property real confirmReady: 0.35      // сек, пока кнопки подтверждения «спят»
    readonly property int idleFps: 20              // перерисовка aurora-фона

    // ═════════════ РАСКЛАДКА ═════════════
    readonly property int cardW: 330
    readonly property int cardR: 24
    readonly property int pad: 16
    readonly property int m: 22
    readonly property int rowH: 52
    readonly property int y1: 66
    readonly property int y2: y1 + rowH + 8
    readonly property int y3: y2 + rowH + 8 + 26
    readonly property int y4: y3 + rowH + 8
    readonly property int cardH: y4 + rowH + pad
    readonly property real fullW: cardW - 2 * pad
    readonly property real halfW: (fullW - 3) / 2
    // панель подтверждения закрывает секцию «опасных» кнопок
    readonly property int px: pad
    readonly property int py: y3 - 26
    readonly property real pw: fullW
    readonly property real ph: (y4 + rowH) - py
    readonly property int cbH: 44
    readonly property real cbW: (pw - 28 - 6) / 2
    readonly property real startY: -(cardH + 26)

    // ═════════════ ДЕЙСТВИЯ (команды меняй здесь) ═════════════
    readonly property var actions: [
        { id: "lock", kind: "full", icon: "lock", acc: Theme.blue, key: "1",
          title: "Заблокировать", tag: "hyprlock", sub: "защитить сеанс паролем",
          x: pad, y: y1, w: fullW, cmd: ["hyprlock"], now: true, flash: "блокирую…", confirm: null },

        { id: "sleep", kind: "full", icon: "moon", acc: Theme.teal, key: "2",
          title: "Сон", tag: "suspend", sub: "быстрое пробуждение",
          x: pad, y: y2, w: fullW, cmd: ["systemctl", "suspend"], now: false, flash: "засыпаю…", confirm: null },

        { id: "logout", kind: "left", icon: "logout", acc: Theme.peach, key: "3",
          title: "Выйти", tag: "", sub: "завершить сеанс",
          x: pad, y: y3, w: halfW, cmd: ["hyprctl", "dispatch", "exit", ""], now: false, flash: "выхожу…",
          confirm: { title: "Выйти из сеанса?", sub: "Все приложения сеанса закроются", yes: "Выйти", busy: "Выходим…" } },

        { id: "reboot", kind: "right", icon: "reboot", acc: Theme.mauve, key: "4",
          title: "Рестарт", tag: "", sub: "перезагрузка",
          x: pad + halfW + 3, y: y3, w: halfW, cmd: ["systemctl", "reboot"], now: false, flash: "перезагружаю…",
          confirm: { title: "Перезагрузить?", sub: "Несохранённые данные пропадут", yes: "Рестарт", busy: "Перезагрузка…" } },

        { id: "poweroff", kind: "full", icon: "power", acc: Theme.red, key: "5",
          title: "Выключить", tag: "poweroff", sub: "завершить работу",
          x: pad, y: y4, w: fullW, cmd: ["systemctl", "poweroff"], now: false, flash: "выключаю…",
          confirm: { title: "Выключить?", sub: "Несохранённые данные пропадут", yes: "Выключить", busy: "Выключаю…" } }
    ]

    // ═════════════ СОСТОЯНИЕ ═════════════
    property bool winVisible: false
    property bool closing: false
    property var targetScreen: Quickshell.screens[0]
    property var reg: ({})                 // id -> элемент кнопки

    property string mode: ""               // id действия в подтверждении
    property var curAct: null
    property bool executing: false
    property bool confReady: false
    property string foc: ""                // клавиатурный фокус
    property string hovId: ""              // наведение мышью
    property var pending: null             // команда после закрытия анимации

    property real t: 0
    readonly property real t0: Date.now()
    property real confRemain: 1
    property string host: "host"
    property string uptime: ""

    property real conf: mode !== "" ? 1 : 0
    Behavior on conf { SpringAnimation { spring: 3.0; damping: 0.50; epsilon: 0.002 } }

    // цвет свечения следует за наведённой кнопкой
    function actionById(id) {
        for (let i = 0; i < actions.length; i++)
            if (actions[i].id === id) return actions[i]
        return null
    }
    function glowAct() {
        if (mode !== "" && curAct) return curAct
        const id = hovId !== "" ? hovId : foc
        return id !== "" ? actionById(id) : null
    }
    property color glowColor: glowAct() ? glowAct().acc : Theme.lavender
    Behavior on glowColor { ColorAnimation { duration: 140 } }
    property real glowK: glowAct() ? 1 : 0
    Behavior on glowK { SpringAnimation { spring: 2.4; damping: 0.40; epsilon: 0.002 } }

    function fmtUptime(s) {
        const d = Math.floor(s / 86400)
        const h = Math.floor((s % 86400) / 3600)
        const mi = Math.floor((s % 3600) / 60)
        if (d) return d + "д " + h + "ч"
        if (h) return h + "ч " + (mi < 10 ? "0" : "") + mi + "м"
        return mi + "м"
    }

    // ═════════════ ЛОГИКА ═════════════
    function pickScreen() {
        const mon = Hyprland.focusedMonitor
        if (mon) {
            for (const s of Quickshell.screens)
                if (s.name === mon.name) return s
        }
        return Quickshell.screens[0]
    }

    function resetState() {
        mode = ""
        curAct = null
        executing = false
        confReady = false
        foc = ""
        hovId = ""
        confRemain = 1
        card.y = startY
        card.opacity = 0
        for (const k in reg)
            if (reg[k].enter !== undefined) reg[k].enter = 0
    }

    function open() {
        if (winVisible) return
        targetScreen = pickScreen()
        pending = null
        resetState()
        winVisible = true
        openStart.restart()
    }

    function closeAnimated() {
        if (!winVisible || closing) return
        closing = true
        confTimer.stop()
        openAnim.stop()
        closeAnim.restart()
    }

    function shutdown() {
        winVisible = false
        closing = false
        if (pending) {
            Quickshell.execDetached(pending)
            pending = null
        }
        resetState()
    }

    function pulse(id) {
        if (reg[id]) reg[id].pulse()
    }

    function openConfirm(a) {
        mode = a.id
        curAct = a
        confReady = false
        readyT.restart()
        confRemain = 1
        confTimer.restart()
        foc = ""
        hovId = ""
    }

    function closeConfirm() {
        mode = ""
        foc = ""
        hovId = ""
        confTimer.stop()
    }

    function execute(a, viaConfirm) {
        if (viaConfirm) {
            executing = true
        } else if (reg[a.id]) {
            reg[a.id].flash(a.flash, Theme.green)
        }
        if (a.now) Quickshell.execDetached(a.cmd)      // блокировка — сразу
        else pending = a.cmd                           // остальное — после закрытия карточки
        execClose.restart()
    }

    function activate(bid) {
        if (executing) return
        if (bid === "cancel") {
            if (mode !== "") {
                pulse("cancel")
                closeConfirm()
            }
            return
        }
        if (bid === "yes") {
            if (mode !== "" && confReady) {
                pulse("yes")
                execute(curAct, true)
            }
            return
        }
        const a = actionById(bid)
        if (!a || mode === bid) return
        pulse(bid)
        if (a.confirm) openConfirm(a)
        else execute(a, false)
    }

    function interactiveIds() {
        let l = ["lock", "sleep"]
        if (executing) return l
        if (mode !== "") {
            if (confReady) l = l.concat(["cancel", "yes"])
        } else {
            l = l.concat(["logout", "reboot", "poweroff"])
        }
        return l
    }

    function focusMove(d) {
        const l = interactiveIds()
        if (!l.length) return
        const i = l.indexOf(foc)
        if (i >= 0) foc = l[(i + d + l.length) % l.length]
        else foc = d > 0 ? l[0] : l[l.length - 1]
    }

    function onKey(e) {
        const k = e.key
        if (k === Qt.Key_Escape || k === Qt.Key_Q) {
            if (mode !== "" && !executing) activate("cancel")
            else closeAnimated()
        } else if (k >= Qt.Key_1 && k <= Qt.Key_5) {
            activate(actions[k - Qt.Key_1].id)
        } else if (k === Qt.Key_Y && mode !== "") {
            activate("yes")
        } else if (k === Qt.Key_N && mode !== "") {
            activate("cancel")
        } else if (k === Qt.Key_Down || k === Qt.Key_Right || k === Qt.Key_Tab) {
            focusMove(1)
        } else if (k === Qt.Key_Up || k === Qt.Key_Left || k === Qt.Key_Backtab) {
            focusMove(-1)
        } else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
            if (foc !== "") activate(foc)
            else if (mode !== "") activate("yes")
        }
    }

    // ═════════════ СЛУЖЕБНОЕ ═════════════
    IpcHandler {
        target: "power"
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

    Timer {                                   // старт открытия, когда окно уже создано
        id: openStart
        interval: 40
        onTriggered: {
            openAnim.restart()
            for (const k in root.reg)
                if (root.reg[k].playEnter) root.reg[k].playEnter()
        }
    }

    Timer { id: execClose; interval: 260; onTriggered: root.closeAnimated() }
    Timer { id: readyT; interval: Math.round(root.confirmReady * 1000); onTriggered: root.confReady = true }

    NumberAnimation {                         // полоска-таймер подтверждения
        id: confTimer
        target: root
        property: "confRemain"
        from: 1; to: 0
        duration: Math.round(root.confirmTimeout * 1000)
        onFinished: if (root.mode !== "" && !root.executing) root.closeConfirm()
    }

    FileView {
        id: upFile
        path: "/proc/uptime"
        onLoaded: root.uptime = root.fmtUptime(parseInt(text().split(" ")[0]))
    }
    Timer {
        interval: 1000
        running: root.winVisible
        repeat: true
        triggeredOnStart: true
        onTriggered: upFile.reload()
    }
    FileView {
        path: "/etc/hostname"
        onLoaded: root.host = text().trim().split(".")[0]
    }

    // ═════════════ ОКНО ═════════════
    PanelWindow {
        id: win

        visible: root.winVisible
        screen: root.targetScreen
        color: "transparent"

        anchors {
            top: true
            right: root.anchorSide === "right"
            left: root.anchorSide === "left"
        }
        margins {
            right: root.anchorSide === "right" ? root.xOffset - root.m : 0
            left: root.anchorSide === "left" ? root.xOffset - root.m : 0
        }
        implicitWidth: root.cardW + 2 * root.m
        implicitHeight: root.topTarget + root.cardH + root.m
        exclusionMode: ExclusionMode.Ignore

        WlrLayershell.namespace: "waybar-power"
        WlrLayershell.layer: WlrLayer.Overlay
        // если клавиши не ловятся сразу после открытия — поставь WlrKeyboardFocus.Exclusive
        WlrLayershell.keyboardFocus: root.winVisible && !root.closing
                                     ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        mask: Region { item: card }           // клики только по карточке, не по тени

        Item {
            anchors.fill: parent
            focus: true
            Keys.onPressed: (e) => { root.onKey(e); e.accepted = true }
        }

        // ── анимации выезда ──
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

        // рамка с диагональным градиентом: кольцо из двух скруглённых прямоугольников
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
                // внешний контур
                startX: rg.rad; startY: 0
                PathLine { x: rg.width - rg.rad; y: 0 }
                PathArc { x: rg.width; y: rg.rad; radiusX: rg.rad; radiusY: rg.rad }
                PathLine { x: rg.width; y: rg.height - rg.rad }
                PathArc { x: rg.width - rg.rad; y: rg.height; radiusX: rg.rad; radiusY: rg.rad }
                PathLine { x: rg.rad; y: rg.height }
                PathArc { x: 0; y: rg.height - rg.rad; radiusX: rg.rad; radiusY: rg.rad }
                PathLine { x: 0; y: rg.rad }
                PathArc { x: rg.rad; y: 0; radiusX: rg.rad; radiusY: rg.rad }
                // внутренний контур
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
            layer.enabled: opacity < 0.999      // группа на время фейда

            // тень
            Repeater {
                model: 9
                Rectangle {
                    required property int index
                    readonly property real e: 15 * (9 - index) / 9
                    x: -e; y: 5 - e
                    width: root.cardW + 2 * e
                    height: root.cardH + 2 * e
                    radius: root.cardR + e
                    color: Qt.rgba(0, 0, 0, 0.50 / 9)
                }
            }
            // свечение цветом наведённой кнопки
            Repeater {
                model: 8
                Rectangle {
                    required property int index
                    readonly property real e: 13 * (8 - index) / 8
                    x: -e; y: -e
                    width: root.cardW + 2 * e
                    height: root.cardH + 2 * e
                    radius: root.cardR + e
                    color: Theme.alpha(root.glowColor,
                                       (0.15 + 0.12 * Math.min(1, root.glowK)) / 8)
                }
            }

            MouseArea {                         // ПКМ — закрыть
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                onClicked: root.closeAnimated()
            }

            // маска скруглённых углов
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
                Rectangle {                     // затемнение вниз
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.10) }
                        GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.40) }
                    }
                }

                // aurora
                Blob {
                    cx: root.cardW * (0.14 + 0.14 * Math.sin(root.t * 0.31))
                    cy: root.cardH * (0.22 + 0.18 * Math.cos(root.t * 0.23))
                    rad: 230; col: Theme.lavender; a: 0.22
                }
                Blob {
                    cx: root.cardW * (0.90 + 0.10 * Math.cos(root.t * 0.27 + 1.0))
                    cy: root.cardH * (0.88 + 0.10 * Math.sin(root.t * 0.19))
                    rad: 250; col: Theme.mauve; a: 0.19
                }
                Blob {
                    cx: root.cardW * (0.60 + 0.20 * Math.sin(root.t * 0.17 + 2.0))
                    cy: root.cardH * (0.50 + 0.30 * Math.cos(root.t * 0.21 + 0.5))
                    rad: 160; col: Theme.mix(Theme.lavender, Theme.white, 0.45); a: 0.06
                }
                Blob {                          // блоб цвета наведённой кнопки
                    cx: root.cardW * (0.50 + 0.30 * Math.sin(root.t * 0.20 + 0.7))
                    cy: root.cardH * (0.72 + 0.10 * Math.cos(root.t * 0.24))
                    rad: 190; col: root.glowColor
                    a: 0.05 + 0.13 * Math.min(1, root.glowK)
                }
                Blob { cx: 70; cy: -20; rad: 300; col: Theme.white; a: 0.085 }   // блик сверху

                // ── шапка ──
                Rectangle {
                    x: root.pad; y: 14
                    width: 34; height: 34
                    radius: 11
                    gradient: Gradient {
                        GradientStop { position: 0; color: Theme.mix(Theme.lavender, Theme.white, 0.25) }
                        GradientStop { position: 1; color: Theme.mauve }
                    }
                    ActionIcon {
                        anchors.centerIn: parent
                        kind: "power"
                        col: Qt.rgba(0.10, 0.10, 0.18, 1)
                        alpha: 0.88
                        hover: 0
                        scale: 0.82
                    }
                }
                Text {
                    x: root.pad + 34 + 11; y: 13
                    text: "Питание"
                    color: Theme.text; opacity: 0.97
                    font.family: Theme.font; font.bold: true; font.pixelSize: 15
                }
                Text {
                    x: root.pad + 34 + 11; y: 33
                    width: 180
                    elide: Text.ElideRight
                    text: (Quickshell.env("USER") || "user") + "@" + root.host
                          + (root.uptime !== "" ? " · up " + root.uptime : "")
                    color: Theme.subtext; opacity: 0.55
                    font.family: Theme.font; font.pixelSize: 10
                }
                Rectangle {                     // подсказка Esc
                    x: root.cardW - root.pad - 36; y: 22
                    width: 36; height: 19
                    radius: 7
                    color: Qt.rgba(1, 1, 1, 0.06)
                    border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.09)
                    Text {
                        anchors.centerIn: parent
                        text: "esc"
                        color: Theme.subtext; opacity: 0.65
                        font.family: Theme.font; font.pixelSize: 10
                    }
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

                // подпись секции
                Item {
                    readonly property real e: (root.reg["logout"] ? 1 - Math.pow(1 - root.reg["logout"].enter, 3) : 0)
                                              * (1 - Math.min(1, root.conf))
                    opacity: e
                    visible: e > 0.01
                    Text {
                        x: root.pad + 4; y: root.y3 - 22
                        text: "ЗАВЕРШЕНИЕ РАБОТЫ"
                        color: Theme.subtext; opacity: 0.50
                        font.family: Theme.font; font.bold: true
                        font.pixelSize: 10; font.letterSpacing: 1.6
                    }
                    Text {
                        x: root.cardW - root.pad - 4 - width; y: root.y3 - 22
                        text: "подтверждение"
                        color: Theme.red; opacity: 0.70
                        font.family: Theme.font; font.bold: true; font.pixelSize: 10
                    }
                }

                // ── кнопки ──
                Repeater {
                    model: root.actions
                    PowerButton {
                        id: btnItem
                        required property var modelData
                        required property int index

                        x: modelData.x; y: modelData.y
                        width: modelData.w; height: root.rowH
                        bid: modelData.id
                        kind: modelData.kind
                        acc: modelData.acc
                        iconKind: modelData.icon
                        title: modelData.title
                        tag: modelData.tag
                        sub: modelData.sub
                        keyLabel: modelData.key
                        order: index
                        t: root.t

                        fade: modelData.confirm ? 1 - Math.min(1, root.conf) : 1
                        interactive: !root.executing && (!modelData.confirm || root.mode === "")
                        kbFocus: root.foc === modelData.id

                        onActivated: root.activate(modelData.id)
                        onMouseEntered: { root.hovId = modelData.id; root.foc = "" }
                        onMouseExited: if (root.hovId === modelData.id) root.hovId = ""
                        Component.onCompleted: root.reg[modelData.id] = btnItem
                    }
                }

                // ── панель подтверждения ──
                Item {
                    id: panel
                    readonly property real c: Math.max(0, Math.min(1, root.conf))
                    readonly property color acc: root.curAct ? root.curAct.acc : Theme.red
                    readonly property var cf: root.curAct ? root.curAct.confirm : null
                    x: root.px; y: root.py
                    width: root.pw; height: root.ph
                    opacity: c
                    visible: c > 0.01 && root.curAct !== null
                    transform: Translate { y: (1 - panel.c) * 12 }

                    MouseArea {                 // не пускаем клики «сквозь» панель
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                    }

                    Repeater {                  // свечение панели
                        model: 6
                        Rectangle {
                            required property int index
                            readonly property real e: 9 * (6 - index) / 6
                            x: -e; y: -e
                            width: panel.width + 2 * e; height: panel.height + 2 * e
                            radius: 18 + e
                            color: Theme.alpha(panel.acc, 0.14 / 6)
                        }
                    }
                    Rectangle { anchors.fill: parent; radius: 18; color: Qt.rgba(0, 0, 0, 0.32) }
                    Rectangle {
                        anchors.fill: parent; radius: 18
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Theme.alpha(panel.acc, 0.20) }
                            GradientStop { position: 0.6; color: Qt.rgba(1, 1, 1, 0.04) }
                            GradientStop { position: 1.0; color: Theme.alpha(panel.acc, 0.07) }
                        }
                    }
                    Rectangle {
                        anchors.fill: parent; radius: 18
                        color: "transparent"
                        border.width: 1.2
                        border.color: Theme.alpha(Theme.mix(panel.acc, Theme.white, 0.25), 0.55)
                    }

                    // плитка с иконкой
                    Rectangle {
                        x: 14; y: 14
                        width: 40; height: 40
                        radius: 13
                        gradient: Gradient {
                            GradientStop { position: 0; color: Theme.alpha(panel.acc, 0.42) }
                            GradientStop { position: 1; color: Theme.alpha(panel.acc, 0.16) }
                        }
                        border.width: 1
                        border.color: Theme.alpha(panel.acc, 0.55)
                        ActionIcon {
                            anchors.centerIn: parent
                            kind: root.curAct ? root.curAct.icon : "power"
                            col: Theme.mix(panel.acc, Theme.white, 0.30)
                            alpha: 0.97
                            hover: 0.55 + 0.45 * Math.sin(root.t * 2.6)
                            tt: root.t
                            scale: 1.15
                        }
                    }

                    Text {
                        x: 66; y: 15
                        text: panel.cf ? (root.executing ? panel.cf.busy : panel.cf.title) : ""
                        color: Theme.text; opacity: 0.98
                        font.family: Theme.font; font.bold: true; font.pixelSize: 15
                    }
                    Text {
                        x: 66; y: 38
                        text: panel.cf ? (root.executing ? "выполняю команду…" : panel.cf.sub) : ""
                        color: Theme.subtext; opacity: 0.70
                        font.family: Theme.font; font.pixelSize: 10
                    }

                    // полоска-таймер (при выполнении — бегущий блик)
                    Rectangle {
                        id: track
                        x: 14; y: 62
                        width: panel.width - 28; height: 3
                        radius: 1.5
                        color: Qt.rgba(1, 1, 1, 0.07)
                        clip: true

                        Rectangle {
                            visible: !root.executing
                            width: Math.max(3, track.width * root.confRemain)
                            height: 3; radius: 1.5
                            color: Theme.alpha(Theme.mix(panel.acc, Theme.white, 0.2), 0.85)
                        }
                        Rectangle {
                            id: shimmer
                            visible: root.executing
                            readonly property real seg: track.width * 0.35
                            width: seg; height: 3
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: Theme.alpha(Theme.mix(panel.acc, Theme.white, 0.2), 0) }
                                GradientStop { position: 0.5; color: Theme.alpha(Theme.mix(panel.acc, Theme.white, 0.2), 0.95) }
                                GradientStop { position: 1.0; color: Theme.alpha(Theme.mix(panel.acc, Theme.white, 0.2), 0) }
                            }
                            NumberAnimation on x {
                                running: root.executing
                                loops: Animation.Infinite
                                from: -shimmer.seg; to: track.width
                                duration: 770
                            }
                        }
                    }

                    ConfirmButton {
                        id: cancelBtn
                        x: 14; y: panel.height - 14 - root.cbH
                        width: root.cbW; height: root.cbH
                        bid: "cancel"; kind: "cl"
                        title: "Отмена"; keyLabel: "esc"
                        acc: Theme.subtext
                        sleepy: root.executing ? 0.35 : (root.confReady ? 1.0 : 0.55)
                        interactive: root.mode !== "" && root.confReady && !root.executing
                        kbFocus: root.foc === "cancel"
                        onActivated: root.activate("cancel")
                        Component.onCompleted: root.reg["cancel"] = cancelBtn
                    }
                    ConfirmButton {
                        id: yesBtn
                        x: 14 + root.cbW + 6; y: panel.height - 14 - root.cbH
                        width: root.cbW; height: root.cbH
                        bid: "yes"; kind: "cr"; yes: true
                        title: panel.cf ? panel.cf.yes : "Выполнить"
                        keyLabel: "enter"
                        acc: panel.acc
                        sleepy: root.executing ? 0.35 : (root.confReady ? 1.0 : 0.55)
                        interactive: root.mode !== "" && root.confReady && !root.executing
                        kbFocus: root.foc === "yes"
                        onActivated: root.activate("yes")
                        Component.onCompleted: root.reg["yes"] = yesBtn
                    }
                }
            }

            // ── рамка ──
            Ring {
                anchors.fill: parent
                rad: root.cardR
                lw: 1.5
                c0: Theme.alpha(Theme.mix(Theme.lavender, Theme.white, 0.35), 0.95)
                c1: Theme.alpha(Theme.mix(Theme.mauve, root.glowColor, Math.min(1, root.glowK)),
                                0.26 + 0.34 * Math.min(1, root.glowK))
                c2: Theme.alpha(Theme.mix(Theme.lavender, root.glowColor, Math.min(1, root.glowK)), 0.72)
            }
            Rectangle {                         // тонкая внутренняя рамка
                x: 2.3; y: 2.3
                width: root.cardW - 4.6; height: root.cardH - 4.6
                radius: root.cardR - 2.3
                color: "transparent"
                border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.05)
            }
        }
    }
}
