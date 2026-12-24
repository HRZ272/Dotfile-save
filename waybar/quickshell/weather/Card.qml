import QtQuick
import QtQuick.Shapes

Item {
    id: root
    property var wd: null            // WeatherData
    property bool opened: false
    property real nowH: 12
    signal closeRequested()

    // ── раскрытие: неделя (кнопка) и «все часы» выбранного дня ──
    property bool weekOpen: false
    property int detailDay: -1                     // индекс дня 0..6 или -1
    readonly property real targetH: Theme.cardH
        + (weekOpen ? Theme.gap + Theme.weekH : 0)
        + (detailDay >= 0 ? Theme.gap + Theme.detailH : 0)

    width: Theme.cardW
    height: targetH
    Behavior on height { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }

    property real weekP: weekOpen ? 1 : 0
    Behavior on weekP { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
    property real detailP: detailDay >= 0 ? 1 : 0
    Behavior on detailP { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }

    readonly property real barY: Theme.headH + Theme.curH + Theme.gap + Theme.dayH + Theme.gap
    readonly property real weekY: barY + Theme.btnH + Theme.gap
    readonly property real detailY: weekY + weekP * (Theme.weekH + Theme.gap)

    // последний показанный день — чтобы панель не пустела во время сворачивания
    property var shownDay: null
    property int shownIdx: 0
    readonly property var wantedDay: (wd && wd.week && detailDay >= 0 && detailDay < wd.week.days.length)
                                     ? wd.week.days[detailDay] : null
    onWantedDayChanged: if (wantedDay) { shownDay = wantedDay; shownIdx = detailDay }

    readonly property bool weekFailed: wd !== null && wd.weekErr !== "" && !wd.weekLoading

    function toggleWeek() {
        weekOpen = !weekOpen
        if (weekOpen && wd) wd.refreshWeekIfStale(900)
    }
    function selectDay(i) {
        if (detailDay === i) { detailDay = -1; return }
        detailDay = i
        if (wd) wd.refreshWeekIfStale(900)
    }
    function closeDetail() { detailDay = -1 }
    function resetView() { weekOpen = false; detailDay = -1 }

    onWeekOpenChanged: if (weekOpen && tiles.item) tiles.item.playWeek()
    onDetailDayChanged: if (detailDay >= 0 && detailP < 0.5 && tiles.item) tiles.item.playDetail()   // только при раскрытии из закрытого

    Binding { target: root.wd; property: "weekWanted"; value: root.weekOpen || root.detailDay >= 0; when: root.wd !== null }

    component Placeholder: Item {
        id: ph
        property bool failed: false
        property string msg: ""
        Item {
            x: ph.width / 2; y: ph.height / 2; width: 0; height: 0
            Spinner { visible: !ph.failed; r: 12; lw: 2.4 }
            Lbl { visible: !ph.failed; px: 0; py: 20; align: "c"; text: "Загрузка прогноза…"; sz: 10; col: Theme.subtext; al: 0.7 }
            Lbl { visible: ph.failed; px: 0; py: -22; align: "c"; text: "Нет данных на неделю"; sz: 12; bold: true; al: 0.95 }
            Lbl { visible: ph.failed; px: 0; py: -2; align: "c"; text: ph.msg; sz: 9; col: Theme.red; al: 0.75; maxw: 520; lines: 2 }
            Lbl { visible: ph.failed; px: 0; py: 30; align: "c"; text: "r — повторить"; sz: 9; col: Theme.subtext; al: 0.55 }
        }
    }

    readonly property real cw: width
    readonly property real ch: height
    readonly property string cardPath: Theme.rr(0, 0, cw, ch, Theme.cardRadius)

    // ── время для aurora (30 fps) ──
    readonly property real t0: Date.now()
    property real t: 0
    Timer {
        interval: 33; repeat: true; running: root.visible
        onTriggered: root.t = (Date.now() - root.t0) / 1000
    }

    // подкраска под погоду
    readonly property color tintT: (wd && wd.fc) ? Theme.condColor(wd.fc.cur.kind) : Theme.mix(Theme.lavender, Theme.white, 0.2)
    property color tint: tintT
    Behavior on tint { ColorAnimation { duration: 900 } }

    onOpenedChanged: if (opened) replay()
    function replay() {
        if (tiles.item) tiles.item.replay()
    }

    // ── тени ──
    SoftShadow { anchors.fill: parent; rgb: "black"; alpha: 0.50; spread: 15; steps: 9; r: Theme.cardRadius; yOff: 5 }
    SoftShadow { anchors.fill: parent; rgb: Theme.mix(Theme.lavender, root.tint, 0.5); alpha: 0.15; spread: 13; steps: 8; r: Theme.cardRadius }

    // ── фон ──
    Vec {
        anchors.fill: parent
        FillPath {
            fillGradient: LinearGradient {
                x1: 0; y1: 0; x2: root.cw; y2: root.ch
                GradientStop { position: 0; color: Theme.a(Theme.mix(Qt.rgba(0.105, 0.105, 0.155, 1), Qt.rgba(0.13, 0.13, 0.25, 1), 0.42), Theme.cardOpacity) }
                GradientStop { position: 1; color: Theme.a(Theme.mix(Qt.rgba(0.040, 0.040, 0.070, 1), Qt.rgba(0.13, 0.13, 0.25, 1), 0.26), Theme.cardOpacity) }
            }
            PathSvg { path: root.cardPath }
        }
        FillPath {
            fillGradient: LinearGradient {
                x1: 0; y1: 0; x2: 0; y2: root.ch
                GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.10) }
                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.40) }
            }
            PathSvg { path: root.cardPath }
        }
        Blob { path: root.cardPath; col: Theme.lavender; al: 0.21; rad: 300
               cx: root.cw * (0.14 + 0.14 * Math.sin(root.t * 0.31)); cy: root.ch * (0.20 + 0.14 * Math.cos(root.t * 0.23)) }
        Blob { path: root.cardPath; col: Theme.mauve; al: 0.18; rad: 330
               cx: root.cw * (0.90 + 0.10 * Math.cos(root.t * 0.27 + 1.0)); cy: root.ch * (0.92 + 0.06 * Math.sin(root.t * 0.19)) }
        Blob { path: root.cardPath; col: root.tint; al: 0.10; rad: 230
               cx: root.cw * (0.60 + 0.20 * Math.sin(root.t * 0.17 + 2.0)); cy: root.ch * (0.45 + 0.25 * Math.cos(root.t * 0.21 + 0.5)) }
        Blob { path: root.cardPath; col: root.tint; al: 0.07; rad: 200
               cx: root.cw * (0.22 + 0.10 * Math.sin(root.t * 0.22)); cy: root.ch * (0.78 + 0.08 * Math.cos(root.t * 0.26)) }
        Blob { path: root.cardPath; col: "white"; al: 0.085; rad: 320; cx: 70; cy: -20 }
    }

    // ── шапка ──
    Vec {
        FillPath {
            fillGradient: LinearGradient {
                x1: Theme.pad; y1: 14; x2: Theme.pad + 34; y2: 48
                GradientStop { position: 0; color: Theme.mix(Theme.lavender, Theme.white, 0.25) }
                GradientStop { position: 1; color: Theme.mauve }
            }
            PathSvg { path: Theme.rr(Theme.pad, 14, 34, 34, 11) }
        }
    }
    Item {
        x: Theme.pad + 17; y: 14 + 17 + 1.5
        width: 0; height: 0
        Rectangle { x: 5.5 - 3.2; y: -7.5 - 3.2; width: 6.4; height: 6.4; radius: 3.2; color: Qt.rgba(0.10, 0.10, 0.18, 0.88) }
        CloudShape { s: 0.78; ox: -0.5; oy: 0.5; alpha: 0.9; tone: Qt.rgba(0.10, 0.10, 0.18, 1) }
    }
    Lbl { px: 61; py: 13; text: "Погода"; sz: 15; al: 0.97; bold: true }

    readonly property string stamp: (wd && wd.updated) ? Qt.formatTime(new Date(wd.updated), "HH:mm") : ""
    readonly property bool hasFc: wd !== null && wd.fc !== null
    readonly property bool hasErr: wd !== null && wd.err !== ""
    Lbl {
        id: sub
        px: 61; py: 33; sz: 10
        text: !wd ? "" : wd.loading ? "обновляю…"
              : (hasErr && hasFc) ? "нет связи · данные от " + root.stamp
              : hasFc ? "wttr.in · обновлено " + root.stamp : "wttr.in"
        col: (wd && !wd.loading && hasErr && hasFc) ? Theme.red : Theme.subtext
        al: (wd && !wd.loading && hasErr && hasFc) ? 0.85 : 0.55
    }
    Spinner {
        visible: wd !== null && wd.loading && hasFc
        x: sub.x + sub.width + 12; y: 39.5
        r: 4.2; lw: 1.6; al: 0.9
    }

    // подсказки клавиш
    Repeater {
        model: [{ l: "esc", x: Theme.cardW - Theme.pad - 36, w: 36 }, { l: "r", x: Theme.cardW - Theme.pad - 36 - 6 - 24, w: 24 },
                { l: "w", x: Theme.cardW - Theme.pad - 36 - 6 - 24 - 6 - 24, w: 24 }]
        Rectangle {
            required property var modelData
            x: modelData.x; y: 22; width: modelData.w; height: 19; radius: 7
            color: Qt.rgba(1, 1, 1, 0.06)
            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.09)
            Lbl { px: parent.width / 2; py: 3; align: "c"; text: parent.modelData.l; sz: 10; col: Theme.subtext; al: 0.65 }
        }
    }
    Rectangle {
        x: Theme.pad; y: 56; width: Theme.cardW - 2 * Theme.pad; height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0) }
            GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.12) }
            GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0) }
        }
    }

    // ── плитки ──
    Loader {
        id: tiles
        anchors.fill: parent
        active: root.hasFc
        sourceComponent: Item {
            function replay() {
                curTile.play()
                for (let i = 0; i < days.count; i++) days.itemAt(i).play()
                bar.play()
            }
            function playWeek() {
                for (let i = 0; i < chips.count; i++) chips.itemAt(i).play()
            }
            function playDetail() { detail.play() }
            CurrentTile {
                id: curTile
                order: 0
                x: Theme.pad; y: Theme.headH; width: Theme.fullW; height: Theme.curH
                cur: root.wd.fc.cur
                moon: root.wd.fc.days[0].moon
            }
            Repeater {
                id: days
                model: Math.min(3, root.wd.fc.days.length)
                DayTile {
                    required property int index
                    order: index + 1
                    idx: index
                    x: Theme.pad + index * (Theme.dayW + Theme.gap)
                    y: Theme.headH + Theme.curH + Theme.gap
                    width: Theme.dayW; height: Theme.dayH
                    day: root.wd.fc.days[index]
                    nowH: root.nowH
                    selected: root.detailDay === index
                    onClicked: root.selectDay(index)
                }
            }

            // кнопка «Показать неделю»
            ToggleBar {
                id: bar
                order: 4
                x: Theme.pad; y: root.barY; width: Theme.fullW; height: Theme.btnH
                open: root.weekOpen
                busy: root.wd !== null && root.wd.weekLoading && root.wd.weekWanted
                onClicked: root.toggleWeek()
            }

            // ещё 4 дня
            Item {
                id: weekBox
                x: Theme.pad; y: root.weekY; width: Theme.fullW; height: Theme.weekH
                opacity: root.weekP
                visible: root.weekP > 0.01
                transform: Translate { y: (root.weekP - 1) * 10 }

                Repeater {
                    id: chips
                    model: root.wd && root.wd.week ? Math.max(0, root.wd.week.days.length - 3) : 0
                    DayChip {
                        required property int index
                        order: index
                        idx: index + 3
                        x: index * (Theme.chipW + Theme.gap)
                        width: Theme.chipW; height: Theme.weekH
                        day: root.wd.week.days[index + 3]
                        selected: root.detailDay === index + 3
                        onClicked: root.selectDay(index + 3)
                        Component.onCompleted: play()
                    }
                }
                Placeholder {
                    anchors.fill: parent
                    visible: !(root.wd && root.wd.week)
                    failed: root.weekFailed
                    msg: root.wd ? root.wd.weekErr : ""
                }
            }

            // все часы выбранного дня
            Item {
                id: detailBox
                x: Theme.pad; y: root.detailY; width: Theme.fullW; height: Theme.detailH
                opacity: root.detailP
                visible: root.detailP > 0.01
                transform: Translate { y: (root.detailP - 1) * 10 }

                HourDetail {
                    id: detail
                    order: 0
                    anchors.fill: parent
                    day: root.shownDay
                    today: root.shownIdx === 0
                    nowH: root.nowH
                    onCloseRequested: root.closeDetail()
                }
                Placeholder {
                    anchors.fill: parent
                    visible: !root.shownDay
                    failed: root.weekFailed
                    msg: root.wd ? root.wd.weekErr : ""
                }
            }
        }
        onLoaded: if (root.opened) item.replay()
    }

    // ── загрузка / ошибка, пока нет данных ──
    Item {
        visible: !root.hasFc
        x: Theme.cardW / 2; y: (Theme.headH + Theme.cardH) / 2 - 8
        width: 0; height: 0
        readonly property bool failed: root.hasErr && !(root.wd && root.wd.loading)

        Spinner { visible: !parent.failed; y: -6; r: 17; lw: 3 }
        Lbl { visible: !parent.failed; px: 0; py: 26; align: "c"; text: "Загрузка прогноза…"; sz: 12; col: Theme.subtext; al: 0.7 }

        Item {
            visible: parent.failed
            Vec {
                y: -10
                LinePath { strokeColor: Theme.a(Theme.red, 0.22); strokeWidth: 3; PathSvg { path: Theme.circ(0, 0, 22) } }
                LinePath { strokeColor: Theme.a(Theme.red, 0.95); strokeWidth: 3; PathSvg { path: "M -7 -7 L 7 7 M 7 -7 L -7 7" } }
            }
            Lbl { px: 0; py: 26; align: "c"; text: "Не удалось получить прогноз"; sz: 14; al: 0.95; bold: true }
            Lbl { px: 0; py: 50; align: "c"; text: root.wd ? root.wd.err : ""; sz: 10; col: Theme.red; al: 0.75; maxw: 520; lines: 2 }
            Lbl { px: 0; py: 92; align: "c"; text: "r — повторить"; sz: 10; col: Theme.subtext; al: 0.55 }
        }
    }

    // ── рамка (кольцо с градиентом) ──
    Vec {
        FillPath {
            fillGradient: LinearGradient {
                x1: 0; y1: 0; x2: root.cw; y2: root.ch
                GradientStop { position: 0.0; color: Theme.a(Theme.mix(Theme.lavender, Theme.white, 0.35), 0.95) }
                GradientStop { position: 0.5; color: Theme.a(Theme.mauve, 0.26) }
                GradientStop { position: 1.0; color: Theme.a(Theme.lavender, 0.72) }
            }
            PathSvg { path: Theme.rr(0, 0, root.cw, root.ch, Theme.cardRadius) + Theme.rrCCW(1.5, 1.5, root.cw - 3, root.ch - 3, Theme.cardRadius - 1.5) }
        }
        FillPath {
            fillColor: Qt.rgba(1, 1, 1, 0.05)
            PathSvg { path: Theme.rr(1.8, 1.8, root.cw - 3.6, root.ch - 3.6, Theme.cardRadius - 1.8) + Theme.rrCCW(2.8, 2.8, root.cw - 5.6, root.ch - 5.6, Theme.cardRadius - 2.8) }
        }
    }

    // ПКМ — закрыть
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: root.closeRequested() }
}
