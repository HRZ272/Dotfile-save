// widgetL: меню быстрого запуска (Quickshell)
// Положить в ~/.config/waybar/quickshell/launcher/shell.qml
// Открыть/закрыть: qs -p ~/.config/waybar/quickshell/launcher ipc call launcher toggle
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

ShellRoot {
    id: root

    // ── настройки ──
    readonly property bool anchorRight: false
    readonly property int xOffset: 530
    readonly property int topTarget: 42
    readonly property int cardW: 320
    readonly property int cardH: 352
    readonly property int m: 22
    readonly property string fontName: "JetBrainsMono Nerd Font"
    readonly property bool closeAfterKill: false
    readonly property string wtDir: "/mnt/games/WarThunder"

    // ── палитра (Catppuccin Mocha) ──
    readonly property color lavender: "#b4befe"
    readonly property color mauve: "#cba6f7"
    readonly property color peach: "#fab387"
    readonly property color green: "#a6e3a1"
    readonly property color red: "#f38ba8"
    readonly property color textColor: "#cdd6f4"
    readonly property color subtext: "#a6adc8"

    function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, Math.max(0, Math.min(1, a))) }

    // ── состояние ──
    property bool opened: false
    property real slide: 0
    property real fade: 0
    property real t: 0
    property int focusIdx: -1
    property real cpu: 0
    property real ram: 0
    property var prevCpu: null
    property bool wtAlive: false
    property bool dcAlive: false
    signal cascade()

    function open() {
        const mon = Hyprland.focusedMonitor
        const scr = Quickshell.screens.find(s => mon && s.name === mon.name)
        if (scr) win.screen = scr
        closeAnim.stop()
        closeLater.stop()
        focusIdx = -1
        prevCpu = null
        opened = true
        cascade()
        poll()
        openAnim.restart()
        card.forceActiveFocus()
    }
    function close() {
        if (!opened) return
        opened = false
        openAnim.stop()
        closeAnim.restart()
    }

    IpcHandler {
        target: "launcher"
        function toggle(): void { root.opened ? root.close() : root.open() }
        function open(): void { root.open() }
        function close(): void { root.close() }
    }

    ParallelAnimation {
        id: openAnim
        NumberAnimation { target: root; property: "slide"; to: 1; duration: 550; easing.type: Easing.OutBack; easing.overshoot: 1.5 }
        NumberAnimation { target: root; property: "fade"; to: 1; duration: 180 }
    }
    ParallelAnimation {
        id: closeAnim
        NumberAnimation { target: root; property: "slide"; to: 0; duration: 260; easing.type: Easing.InCubic }
        NumberAnimation { target: root; property: "fade"; to: 0; duration: 260 }
    }
    Timer { id: closeLater; interval: 260; onTriggered: root.close() }

    // ── данные: всё работает только пока меню открыто ──
    function poll() {
        statFile.reload()
        memFile.reload()
        if (!pgrep.running) pgrep.running = true
    }
    Timer { interval: 1000; repeat: true; running: root.opened; onTriggered: root.poll() }
    Timer { interval: 400; running: root.opened; onTriggered: root.poll() }
    Timer { interval: 50; repeat: true; running: root.opened; onTriggered: root.t += 0.05 }

    FileView {
        id: statFile
        path: "/proc/stat"
        onLoaded: {
            const v = text().split("\n")[0].trim().split(/\s+/).slice(1, 9).map(Number)
            const idle = v[3] + v[4]
            const total = v.reduce((a, b) => a + b, 0)
            const p = root.prevCpu
            if (p && total > p.total)
                root.cpu = 100 * Math.max(0, Math.min(1, 1 - (idle - p.idle) / (total - p.total)))
            root.prevCpu = { idle: idle, total: total }
        }
    }
    FileView {
        id: memFile
        path: "/proc/meminfo"
        onLoaded: {
            const s = text()
            const total = Number(/MemTotal:\s+(\d+)/.exec(s)[1])
            const avail = Number(/MemAvailable:\s+(\d+)/.exec(s)[1])
            root.ram = 100 * (1 - avail / total)
        }
    }
    Process {
        id: pgrep
        command: ["sh", "-c", "pgrep -x aces >/dev/null && echo wt; pgrep -x Discord >/dev/null && echo dc; true"]
        stdout: StdioCollector {
            onStreamFinished: {
                const found = text.split("\n")
                root.wtAlive = found.includes("wt")
                root.dcAlive = found.includes("dc")
            }
        }
    }

    // ── действия ──
    function afterKill(btn, code) {
        if (code === 0) {
            btn.flash("завершён ✓", green)
            if (closeAfterKill) closeLater.restart()
        } else if (code === 1) btn.flash("не запущен", subtext)
        else btn.flash("ошибка pkill", red)
        poll()
    }
    Process {
        id: killWt
        command: ["pkill", "-9", "-x", "aces"]
        onExited: (code, status) => root.afterKill(b3, code)
    }
    Process {
        id: killDc
        command: ["pkill", "-9", "-x", "Discord"]
        onExited: (code, status) => root.afterKill(b4, code)
    }

    // Workday запускаем через bash, а не напрямую как исполняемый файл:
    // это не зависит от executable-бита и даёт отдельный лог для диагностики.
    Process {
        id: workday
        command: ["/usr/bin/bash", "-c",
            'mkdir -p "$HOME/.cache"; exec /usr/bin/bash "$HOME/.config/bin/workday.sh" >> "$HOME/.cache/workday-quickshell.log" 2>&1'
        ]
        onExited: (code, status) => {
            if (code === 0)
                b5.flash("готово ✓", root.green)
            else
                b5.flash("ошибка " + code + " · см. лог", root.red)
        }
    }

    function activate(i) {
        if (!opened) return
        const b = [b1, b2, b3, b4, b5][i]
        b.pulse()
        if (i === 0) {
            Quickshell.execDetached(["sh", "-c",
                'cd "$1" && [ -x ./launcher ] && exec ./launcher; notify-send widgetL "Не удалось запустить War Thunder"',
                "sh", wtDir])
            b.flash("запускаю…", green)
            closeLater.restart()
        } else if (i === 1) {
            Quickshell.execDetached(["kitty", "btop", "-u", "1000"])
            b.flash("открываю…", green)
            closeLater.restart()
        } else if (i === 2) killWt.running = true
        else if (i === 3) killDc.running = true
        else {
            if (workday.running) {
                b.flash("уже выполняется", peach)
                return
            }
            b.flash("раскладываю…", green)
            workday.running = true
            closeLater.restart()
        }
    }

    // ── подложка кнопки: у двойной внутренние углы меньше ──
    component Corners: Rectangle {
        property string kind: "full"
        topLeftRadius: kind === "right" ? 6 : 16
        bottomLeftRadius: kind === "right" ? 6 : 16
        topRightRadius: kind === "left" ? 6 : 16
        bottomRightRadius: kind === "left" ? 6 : 16
    }

    // ── кнопка ──
    component LaunchButton: Item {
        id: btn
        property int index
        property string kind: "full"      // full | left | right
        property string iconName
        property color acc
        property string title
        property string tag: ""
        property string sub
        property color subColor: root.subtext
        property real subAlpha: 0.7
        property bool live: false
        property bool dimmed: false
        readonly property bool full: kind === "full"
        readonly property bool focused: root.focusIdx === index

        property real hov: area.containsMouse || focused ? 1 : 0
        Behavior on hov { SpringAnimation { spring: 4.5; damping: 0.4; epsilon: 0.005 } }
        property real pr: area.pressed ? 1 : 0
        Behavior on pr { SpringAnimation { spring: 6; damping: 0.5; epsilon: 0.005 } }
        property real dim: dimmed ? 0.5 : 1
        Behavior on dim { NumberAnimation { duration: 250 } }
        property real enter: 0
        property real click: 0
        property string flashText: ""
        property color flashColor

        function flash(text, color) { flashText = text; flashColor = color; flashTimer.restart() }
        function pulse() { clickAnim.restart() }

        height: 54
        opacity: enter
        scale: 1 + 0.010 * hov - 0.030 * Math.max(pr, click)
        transform: Translate { y: (1 - btn.enter) * 14 }

        Timer { id: flashTimer; interval: 1400; onTriggered: btn.flashText = "" }
        NumberAnimation { id: clickAnim; target: btn; property: "click"; from: 0.9; to: 0; duration: 220; easing.type: Easing.OutCubic }
        SequentialAnimation {
            id: enterAnim
            PropertyAction { target: btn; property: "enter"; value: 0 }
            PauseAnimation { duration: 100 + btn.index * 55 }
            NumberAnimation { target: btn; property: "enter"; to: 1; duration: 380; easing.type: Easing.OutCubic }
        }
        Connections { target: root; function onCascade() { btn.flashText = ""; enterAnim.restart() } }

        RectangularShadow {
            anchors.fill: parent
            radius: 16
            blur: 18
            color: root.alpha(btn.acc, 0.30 * btn.hov * btn.dim)
        }
        Corners { kind: btn.kind; anchors.fill: parent; color: "#cc161624" }
        Corners {
            kind: btn.kind
            anchors.fill: parent
            border.width: btn.focused ? 2 : 1
            border.color: root.alpha(Qt.tint(btn.acc, "#40ffffff"),
                (0.10 + 0.55 * btn.hov + (btn.focused ? 0.3 : 0)) * (0.5 + 0.5 * btn.dim))
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: root.alpha(btn.acc, (0.10 + 0.16 * btn.hov) * btn.dim) }
                GradientStop { position: 0.6; color: Qt.rgba(1, 1, 1, 0.04 + 0.03 * btn.hov) }
                GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.03 + 0.025 * btn.hov) }
            }
        }

        // плитка с иконкой
        Rectangle {
            id: tile
            x: btn.full ? 10 : 9
            width: btn.full ? 34 : 30
            height: width
            anchors.verticalCenter: parent.verticalCenter
            radius: btn.full ? 11 : 10
            border.color: root.alpha(btn.acc, (0.30 + 0.35 * btn.hov) * btn.dim)
            gradient: Gradient {
                GradientStop { position: 0; color: root.alpha(btn.acc, (0.34 + 0.18 * btn.hov) * btn.dim) }
                GradientStop { position: 1; color: root.alpha(btn.acc, (0.12 + 0.10 * btn.hov) * btn.dim) }
            }

            Item {
                id: icon
                anchors.centerIn: parent
                width: 24; height: 24
                scale: btn.full ? 1 : 0.88
                opacity: 0.95 * btn.dim
                readonly property color ink: Qt.tint(btn.acc, "#4dffffff")

                // прицел
                Item {
                    anchors.fill: parent
                    visible: btn.iconName === "target"
                    rotation: btn.hov * 45
                    Rectangle { anchors.centerIn: parent; width: 14; height: 14; radius: 7; color: "transparent"; border.width: 2; border.color: icon.ink }
                    Rectangle { anchors.centerIn: parent; width: 4; height: 4; radius: 2; color: icon.ink }
                    Repeater {
                        model: 4
                        Item {
                            required property int index
                            anchors.fill: parent
                            rotation: index * 90
                            Rectangle { x: 11; y: 0; width: 2; height: 5; radius: 1; color: icon.ink }
                        }
                    }
                }
                // столбики
                Repeater {
                    model: btn.iconName === "chart" ? [8, 15, 11] : []
                    Rectangle {
                        required property int index
                        required property int modelData
                        x: 2.5 + index * 6.5
                        width: 4.2; radius: 1.7
                        height: modelData * (1 - (0.10 + 0.25 * btn.hov) * (0.5 + 0.5 * Math.sin(root.t * 3.2 + index * 1.9)))
                        y: 19.5 - height
                        color: icon.ink
                    }
                }
                // раскладка окон
                Item {
                    anchors.fill: parent
                    visible: btn.iconName === "layout"
                    scale: 1 + 0.10 * btn.hov
                    Rectangle { x: 3; y: 4; width: 11; height: 16; radius: 2.5; color: icon.ink }
                    Rectangle { x: 16; y: 4; width: 5; height: 7; radius: 2; color: icon.ink }
                    Rectangle { x: 16; y: 13; width: 5; height: 7; radius: 2; color: icon.ink }
                }
                // крестик
                Item {
                    anchors.fill: parent
                    visible: btn.iconName === "x"
                    scale: 1 + 0.14 * btn.hov
                    Repeater {
                        model: [45, -45]
                        Rectangle {
                            required property int modelData
                            anchors.centerIn: parent
                            width: 16; height: 2.3; radius: 1.2
                            rotation: modelData
                            color: icon.ink
                        }
                    }
                }
            }
        }

        Column {
            anchors.left: tile.right
            anchors.leftMargin: btn.full ? 12 : 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Row {
                spacing: 8
                Text {
                    id: titleText
                    text: btn.title
                    color: root.alpha(root.textColor, 0.55 + 0.45 * btn.dim)
                    font { family: root.fontName; pixelSize: btn.full ? 14 : 13; bold: true }
                }
                Text {
                    visible: btn.tag !== ""
                    text: btn.tag
                    anchors.baseline: titleText.baseline
                    color: root.alpha(root.subtext, 0.45)
                    font { family: root.fontName; pixelSize: 10 }
                }
            }
            Text {
                text: btn.flashText !== "" ? btn.flashText : btn.sub
                color: btn.flashText !== "" ? btn.flashColor : btn.subColor
                opacity: btn.flashText !== "" ? 1
                       : btn.live ? 0.75 + 0.25 * Math.sin(root.t * 3) : btn.subAlpha
                font { family: root.fontName; pixelSize: btn.full ? 11 : 10 }
            }
        }

        // подсказка с клавишей
        Rectangle {
            visible: btn.full
            x: btn.width - 30
            anchors.verticalCenter: parent.verticalCenter
            width: 20; height: 20; radius: 7
            color: Qt.rgba(1, 1, 1, 0.05 + 0.06 * btn.hov)
            border.color: Qt.rgba(1, 1, 1, 0.08)
            Text {
                anchors.centerIn: parent
                text: btn.index + 1
                color: root.alpha(root.subtext, 0.55 + 0.3 * btn.hov)
                font { family: root.fontName; pixelSize: 11 }
            }
        }
        Text {
            visible: !btn.full
            anchors { right: parent.right; rightMargin: 11; top: parent.top; topMargin: 7 }
            text: btn.index + 1
            color: root.alpha(root.subtext, 0.3 + 0.3 * btn.hov)
            font { family: root.fontName; pixelSize: 10 }
        }

        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.focusIdx = -1
            onClicked: root.activate(btn.index)
        }
    }

    // ── пятно aurora-фона ──
    component Blob: Shape {
        id: blob
        property real cx
        property real cy
        property real r
        property color tone
        property real strength
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: blob.cx; centerY: blob.cy
                focalX: blob.cx; focalY: blob.cy
                centerRadius: blob.r
                GradientStop { position: 0; color: root.alpha(blob.tone, blob.strength) }
                GradientStop { position: 1; color: root.alpha(blob.tone, 0) }
            }
            PathRectangle { width: blob.width; height: blob.height; radius: 24 }
        }
    }

    PanelWindow {
        id: win
        visible: root.opened || root.fade > 0
        color: "transparent"
        anchors { top: true; left: !root.anchorRight; right: root.anchorRight }
        margins {
            left: root.anchorRight ? 0 : root.xOffset - root.m
            right: root.anchorRight ? root.xOffset - root.m : 0
        }
        implicitWidth: root.cardW + 2 * root.m
        implicitHeight: root.topTarget + root.cardH + root.m
        exclusiveZone: 0
        WlrLayershell.namespace: "widgetL"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        mask: Region { item: card }

        Item {
            id: card
            x: root.m
            y: -(root.cardH + 26) + root.slide * (root.topTarget + root.cardH + 26)
            width: root.cardW
            height: root.cardH
            opacity: root.fade
            focus: true

            Keys.onPressed: event => {
                const k = event.key
                if (k === Qt.Key_Escape || k === Qt.Key_Q) root.close()
                else if (k >= Qt.Key_1 && k <= Qt.Key_5) root.activate(k - Qt.Key_1)
                else if (k === Qt.Key_Down || k === Qt.Key_Right || k === Qt.Key_Tab)
                    root.focusIdx = (root.focusIdx + 1) % 5
                else if (k === Qt.Key_Up || k === Qt.Key_Left || k === Qt.Key_Backtab)
                    root.focusIdx = root.focusIdx < 0 ? 4 : (root.focusIdx + 4) % 5
                else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
                    if (root.focusIdx >= 0) root.activate(root.focusIdx)
                } else return
                event.accepted = true
            }

            RectangularShadow { anchors.fill: parent; radius: 24; blur: 24; offset.y: 5; color: "#80000000" }
            RectangularShadow { anchors.fill: parent; radius: 24; blur: 22; color: root.alpha(root.lavender, 0.18) }

            // фон
            Rectangle { anchors.fill: parent; radius: 24; color: "#f5141422" }
            Blob {
                cx: width * (0.14 + 0.14 * Math.sin(root.t * 0.31)); cy: height * (0.22 + 0.18 * Math.cos(root.t * 0.23))
                r: 230; tone: root.lavender; strength: 0.20
            }
            Blob {
                cx: width * (0.90 + 0.10 * Math.cos(root.t * 0.27 + 1)); cy: height * (0.88 + 0.10 * Math.sin(root.t * 0.19))
                r: 250; tone: root.mauve; strength: 0.18
            }
            Blob { cx: 70; cy: -20; r: 300; tone: "#ffffff"; strength: 0.085 }

            // ПКМ по карточке закрывает
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.RightButton; onClicked: root.close() }

            // шапка
            Rectangle {
                x: 16; y: 14; width: 34; height: 34; radius: 11
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.tint(root.lavender, "#40ffffff") }
                    GradientStop { position: 1; color: root.mauve }
                }
                Grid {
                    anchors.centerIn: parent
                    columns: 2
                    spacing: 2.5
                    Repeater {
                        model: 4
                        Rectangle { width: 8; height: 8; radius: 2.6; color: "#e01a1a2e" }
                    }
                }
            }
            Text { x: 61; y: 13; text: "Быстрый запуск"; color: root.textColor; font { family: root.fontName; pixelSize: 15; bold: true } }
            Text { x: 61; y: 33; text: "waybar · launcher"; color: root.alpha(root.subtext, 0.55); font { family: root.fontName; pixelSize: 10 } }
            Rectangle {
                x: root.cardW - 52; y: 22; width: 36; height: 19; radius: 7
                color: "#0fffffff"; border.color: "#17ffffff"
                Text { anchors.centerIn: parent; text: "esc"; color: root.alpha(root.subtext, 0.65); font { family: root.fontName; pixelSize: 10 } }
            }
            Rectangle {
                x: 16; y: 56; width: root.cardW - 32; height: 1
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "#00ffffff" }
                    GradientStop { position: 0.5; color: "#1fffffff" }
                    GradientStop { position: 1; color: "#00ffffff" }
                }
            }

            LaunchButton {
                id: b1
                index: 0; x: 16; y: 66; width: 288
                iconName: "target"; acc: root.peach; title: "War Thunder"
                sub: root.wtAlive ? "● запущено" : "запустить лаунчер"
                subColor: root.wtAlive ? root.green : root.subtext
                subAlpha: 0.62; live: root.wtAlive
            }
            LaunchButton {
                id: b2
                index: 1; x: 16; y: 129; width: 288
                iconName: "chart"; acc: root.green; title: "btop"; tag: "-u 1000"
                sub: "CPU " + String(Math.round(root.cpu)).padStart(3) + "%  RAM " + String(Math.round(root.ram)).padStart(3) + "%"
            }

            Text {
                x: 20; y: 198; text: "ЗАВЕРШИТЬ ПРОЦЕСС"; opacity: b3.enter
                color: root.alpha(root.subtext, 0.5)
                font { family: root.fontName; pixelSize: 10; bold: true; letterSpacing: 1.6 }
            }
            Text {
                anchors { right: parent.right; rightMargin: 20 }
                y: 198; text: "kill -9"; opacity: b3.enter
                color: root.alpha(root.red, 0.7)
                font { family: root.fontName; pixelSize: 10; bold: true }
            }

            LaunchButton {
                id: b3
                index: 2; kind: "left"; x: 16; y: 220; width: 142.5
                iconName: "x"; acc: root.red; title: "aces"
                sub: root.wtAlive ? "● работает" : "не запущен"
                subColor: root.wtAlive ? root.green : root.subtext
                subAlpha: 0.5; live: root.wtAlive; dimmed: !root.wtAlive
            }
            LaunchButton {
                id: b4
                index: 3; kind: "right"; x: 161.5; y: 220; width: 142.5
                iconName: "x"; acc: root.red; title: "Discord"
                sub: root.dcAlive ? "● работает" : "не запущен"
                subColor: root.dcAlive ? root.green : root.subtext
                subAlpha: 0.5; live: root.dcAlive; dimmed: !root.dcAlive
            }

            LaunchButton {
                id: b5
                index: 4; x: 16; y: 284; width: 288
                iconName: "layout"; acc: root.lavender; title: "Launch Default"
                sub: "DS·TG → 6  WEB → 7  ST → 2"
            }

            // градиентная рамка: кольцо между двумя скруглёнными прямоугольниками
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeWidth: -1
                    fillRule: ShapePath.OddEvenFill
                    fillGradient: LinearGradient {
                        x1: 0; y1: 0; x2: root.cardW; y2: root.cardH
                        GradientStop { position: 0; color: root.alpha(Qt.tint(root.lavender, "#59ffffff"), 0.95) }
                        GradientStop { position: 0.5; color: root.alpha(root.mauve, 0.26) }
                        GradientStop { position: 1; color: root.alpha(root.lavender, 0.72) }
                    }
                    PathRectangle { width: root.cardW; height: root.cardH; radius: 24 }
                    PathRectangle { x: 1.5; y: 1.5; width: root.cardW - 3; height: root.cardH - 3; radius: 22.5 }
                }
            }
        }
    }
}
