import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import QtQuick.Effects
import "Util.js" as U

PanelWindow {
    id: win

    required property var d          // последняя порция данных от sampler.py
    signal dismissed()

    // ═════════ НАСТРОЙКИ ═════════
    readonly property string anchorSide: "right"   // "left" | "right"
    readonly property int xOffset: 80              // отступ от края (подгони под иконку в waybar)
    readonly property int topTarget: 42            // отступ сверху (под waybar)
    readonly property real cardOpacity: 0.96       // < 1 → сквозь карточку виден blur композитора
    readonly property int bgFps: 15                // частота обновления «aurora»-фона
    readonly property string layerNamespace: "waybar-sysinfo"   // для layerrule в Hyprland

    // ═════════ РАЗМЕРЫ ═════════
    readonly property int cardW: 400
    readonly property int pad: 16
    readonly property int m: 22                    // запас под тень
    readonly property int headH: 68
    readonly property int gap: 9
    readonly property int fullW: cardW - 2 * pad

    // ═════════ ОКНО ═════════
    anchors {
        top: true
        right: anchorSide === "right"
        left: anchorSide === "left"
    }
    margins {
        right: xOffset - m
        left: xOffset - m
    }
    implicitWidth: cardW + 2 * m
    implicitHeight: topTarget + card.height + m
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: layerNamespace
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

    // клики — только по самой карточке, а не по прозрачной тени
    mask: Region { item: card }

    // ═════════ АНИМАЦИЯ ПОЯВЛЕНИЯ / ЗАКРЫТИЯ ═════════
    property real cardY: -1000
    readonly property real hiddenY: -(card.height + 26)
    property bool closing: false
    property real ph: 0                            // «время» для aurora

    function requestClose() {
        if (closing) return
        closing = true
        openAnim.stop()
        closeAnim.start()
    }

    NumberAnimation {
        id: openAnim
        target: win; property: "cardY"
        from: win.hiddenY; to: win.topTarget
        duration: 550
        easing.type: Easing.OutBack; easing.overshoot: 1.5
    }
    NumberAnimation {
        id: closeAnim
        target: win; property: "cardY"
        to: win.hiddenY
        duration: 260
        easing.type: Easing.InCubic
        onFinished: win.dismissed()
    }
    Component.onCompleted: {
        cardY = hiddenY
        openAnim.start()
    }

    Timer {
        interval: Math.round(1000 / win.bgFps)
        running: true; repeat: true
        onTriggered: win.ph += 1 / win.bgFps
    }

    // ═════════ КОНТЕНТ ═════════
    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape || event.key === Qt.Key_Q) {
                win.requestClose()
                event.accepted = true
            }
        }

        Item {
            id: card
            x: win.m
            y: win.cardY
            width: win.cardW
            height: win.headH + col.implicitHeight + win.pad
            opacity: Math.max(0, Math.min(1, (win.cardY - win.hiddenY) / (win.topTarget - win.hiddenY) * 3))

            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: win.requestClose()
            }

            // тени
            RectangularShadow {
                anchors.fill: parent
                radius: 24; blur: 20
                offset: Qt.vector2d(0, 5)
                color: Qt.rgba(0, 0, 0, 0.5)
            }
            RectangularShadow {
                anchors.fill: parent
                radius: 24; blur: 18
                color: U.rgba(U.LAVENDER, 0.15)
            }

            // градиентная рамка (подложка под внутренней карточкой)
            Rectangle {
                anchors.fill: parent
                radius: 24
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: U.rgba(U.mix(U.LAVENDER, U.WHITE, 0.35), 0.95) }
                    GradientStop { position: 0.5; color: U.rgba(U.MAUVE, 0.26) }
                    GradientStop { position: 1.0; color: U.rgba(U.LAVENDER, 0.72) }
                }
            }

            // фон карточки + aurora, обрезанные по скруглению
            ClippingRectangle {
                id: bg
                anchors.fill: parent
                anchors.margins: 1.5
                radius: 22.5
                color: "transparent"

                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(0.104, 0.104, 0.175, win.cardOpacity) }
                        GradientStop { position: 1.0; color: Qt.rgba(0.038, 0.038, 0.070, win.cardOpacity) }
                    }
                }

                Blob {
                    col: Qt.rgba(U.LAVENDER[0], U.LAVENDER[1], U.LAVENDER[2], 1); a: 0.22; r: 250
                    x: bg.width * (0.14 + 0.14 * Math.sin(win.ph * 0.31)) - r
                    y: bg.height * (0.16 + 0.12 * Math.cos(win.ph * 0.23)) - r
                }
                Blob {
                    col: Qt.rgba(U.MAUVE[0], U.MAUVE[1], U.MAUVE[2], 1); a: 0.19; r: 280
                    x: bg.width * (0.90 + 0.10 * Math.cos(win.ph * 0.27 + 1.0)) - r
                    y: bg.height * (0.90 + 0.07 * Math.sin(win.ph * 0.19)) - r
                }
                Blob {
                    col: U.rgba(U.mix(U.LAVENDER, U.WHITE, 0.45)); a: 0.06; r: 180
                    x: bg.width * (0.60 + 0.20 * Math.sin(win.ph * 0.17 + 2.0)) - r
                    y: bg.height * (0.50 + 0.30 * Math.cos(win.ph * 0.21 + 0.5)) - r
                }
                Blob {
                    col: U.rgba(U.PEACH); a: 0.05; r: 150
                    x: bg.width * (0.85 + 0.08 * Math.sin(win.ph * 0.22)) - r
                    y: bg.height * (0.45 + 0.12 * Math.cos(win.ph * 0.26)) - r
                }
                // блик сверху-слева
                Blob { col: "white"; a: 0.085; r: 300; x: 70 - r; y: -20 - r }
            }

            // ── шапка ──
            Rectangle {
                id: logo
                x: win.pad; y: 14; width: 34; height: 34; radius: 11
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: U.rgba(U.mix(U.LAVENDER, U.WHITE, 0.25)) }
                    GradientStop { position: 1.0; color: U.rgba(U.MAUVE) }
                }
                readonly property color dark: Qt.rgba(0.10, 0.10, 0.18, 0.88)
                Rectangle { x: 17 - 6.5; y: 17 - 6.5; width: 13; height: 13; radius: 3.2; color: logo.dark }
                Rectangle {
                    x: 17 - 2.7; y: 17 - 2.7; width: 5.4; height: 5.4; radius: 1.3
                    color: U.rgba(U.mix(U.LAVENDER, U.WHITE, 0.2), 0.95)
                }
                Repeater {   // ножки чипа
                    model: 8
                    delegate: Rectangle {
                        readonly property bool vert: index < 4
                        readonly property real dd: (index % 2) ? 3.5 : -3.5
                        readonly property int sg: ((index >> 1) & 1) ? 1 : -1
                        width: vert ? 1.8 : 2.4
                        height: vert ? 2.4 : 1.8
                        radius: 0.9
                        x: vert ? 17 + dd - 0.9 : (sg > 0 ? 17 + 8.2 : 17 - 10.6)
                        y: vert ? (sg > 0 ? 17 + 8.2 : 17 - 10.6) : 17 + dd - 0.9
                        color: logo.dark
                    }
                }
            }
            Text {
                x: win.pad + 34 + 11; y: 13
                text: "Система"
                color: U.rgba(U.TEXT, 0.97)
                font.family: U.FONT; font.pixelSize: 15; font.bold: true
            }
            Text {
                x: win.pad + 34 + 11; y: 33
                text: "quickshell · аптайм " + U.fmtUptime(win.d.uptime)
                color: U.rgba(U.SUBTEXT, 0.55)
                font.family: U.FONT; font.pixelSize: 10
            }
            Rectangle {   // подсказка Esc
                x: win.cardW - win.pad - 36; y: 22; width: 36; height: 19; radius: 7
                color: Qt.rgba(1, 1, 1, 0.06)
                border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.09)
                Text {
                    anchors.centerIn: parent
                    text: "esc"
                    color: U.rgba(U.SUBTEXT, 0.65)
                    font.family: U.FONT; font.pixelSize: 10
                }
            }
            Rectangle {   // разделитель
                x: win.pad; y: 56; width: win.fullW; height: 1
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.0) }
                    GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.12) }
                    GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                }
            }

            // ── блоки ──
            Column {
                id: col
                x: win.pad; y: win.headH
                width: win.fullW
                spacing: win.gap

                Row {
                    spacing: win.gap

                    Tile {
                        idx: 0
                        width: (win.fullW - win.gap) / 2; height: 154
                        accent: U.LAVENDER; glyph: "\uf2db"; title: "CPU"
                        rightText: win.d.cpu_temp > 0 ? Math.round(win.d.cpu_temp) + "°C" : ""
                        rightColor: U.tempRgb(win.d.cpu_temp)
                        Ring {
                            anchors.fill: parent
                            pct: win.d.cpu
                            sub: win.d.freq > 0 ? (win.d.freq / 1000).toFixed(2) + " GHz" : ""
                        }
                    }
                    Tile {
                        idx: 1
                        width: (win.fullW - win.gap) / 2; height: 154
                        accent: U.MAUVE; glyph: "\uf0e4"; title: "GPU"
                        rightText: win.d.gpu_temp >= 0 ? Math.round(win.d.gpu_temp) + "°C" : ""
                        rightColor: U.tempRgb(win.d.gpu_temp)
                        Ring {
                            anchors.fill: parent
                            ok: win.d.gpu_pct >= 0
                            pct: Math.max(win.d.gpu_pct, 0)
                            sub: (win.d.gpu_pct >= 0 && win.d.gpu_mem_total > 0)
                                 ? (win.d.gpu_mem_used / 1073741824).toFixed(1) + "/"
                                   + (win.d.gpu_mem_total / 1073741824).toFixed(0) + " GB"
                                 : ""
                        }
                    }
                }

                Tile {
                    idx: 2
                    width: win.fullW
                    height: 36 + (win.d.swap_total > 0 ? 2 : 1) * 36 + 2
                    accent: U.TEAL; glyph: "\uf538"; title: "ПАМЯТЬ"
                    BarRow {
                        y: 36
                        name: "RAM"; mid: U.fmtBytes(win.d.ram_used); info: U.fmtBytes(win.d.ram_total)
                        value: win.d.ram_pct
                    }
                    BarRow {
                        y: 72
                        visible: win.d.swap_total > 0
                        name: "SWAP"; mid: U.fmtBytes(win.d.swap_used); info: U.fmtBytes(win.d.swap_total)
                        value: win.d.swap_pct
                        fixedColor: U.TEAL
                    }
                }

                Tile {
                    idx: 3
                    visible: win.d.cores.length > 0
                    width: win.fullW; height: 36 + 44 + 22
                    accent: U.BLUE; glyph: "\uf00a"; title: "ЯДРА"
                    rightText: U.pluralThreads(win.d.cores.length)
                    rightColor: U.SUBTEXT
                    Repeater {
                        model: win.d.cores.length
                        delegate: Item {
                            id: core
                            readonly property int n: win.d.cores.length
                            readonly property real gp: n <= 24 ? 3 : 2
                            readonly property real bw: (win.fullW - 24 - gp * (n - 1)) / n
                            property real v: win.d.cores[index] || 0
                            Behavior on v { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }

                            x: 12 + index * (bw + gp); y: 36
                            width: bw; height: 44

                            Rectangle {
                                anchors.fill: parent
                                radius: Math.min(core.bw / 2, 3.5)
                                color: Qt.rgba(1, 1, 1, 0.07)
                                Rectangle {
                                    visible: core.v * 0.44 > 0.5
                                    anchors.bottom: parent.bottom
                                    width: parent.width
                                    height: Math.max(3, 44 * U.clamp(core.v / 100))
                                    radius: parent.radius
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: U.rgba(U.mix(U.loadRgb(core.v), U.WHITE, 0.30), 0.98) }
                                        GradientStop { position: 1.0; color: U.rgba(U.loadRgb(core.v), 0.85) }
                                    }
                                }
                            }
                            Text {
                                visible: core.bw >= 11
                                x: core.bw / 2 - width / 2; y: 48
                                text: index
                                color: U.rgba(U.SUBTEXT, 0.55)
                                font.family: U.FONT; font.pixelSize: 8
                            }
                        }
                    }
                }

                Tile {
                    idx: 4
                    visible: win.d.disks.length > 0
                    width: win.fullW
                    height: 36 + win.d.disks.length * 36 + 2
                    accent: U.PEACH; glyph: "\uf0a0"; title: "ДИСКИ"
                    Repeater {
                        model: win.d.disks.length
                        delegate: BarRow {
                            readonly property var dk: win.d.disks[index] || ({ mount: "", used: 0, total: 0, pct: 0 })
                            y: 36 + index * 36
                            name: U.shortMount(dk.mount)
                            info: U.fmtBytes(dk.used) + " / " + U.fmtBytes(dk.total)
                            value: dk.pct
                        }
                    }
                }

                Tile {
                    idx: 5
                    width: win.fullW; height: 36 + 24 + 34 + 10
                    accent: U.SKY; glyph: "\uf0ec"; title: "СЕТЬ"
                    rightText: "сек"
                    rightColor: U.SUBTEXT
                    NetGraph {
                        anchors.fill: parent
                        hist: win.d.net_hist
                        up: win.d.net_up
                        dn: win.d.net_dn
                    }
                }
            }
        }
    }
}
