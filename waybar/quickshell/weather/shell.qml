import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// weather_popup на Quickshell.
//   запуск:  qs -c ~/.config/waybar/quickshell/weather -d
//   toggle:  qs -c ~/.config/waybar/quickshell/weather ipc call weather toggle
//   клавиши: w — неделя, 1–7 — все часы дня, r — обновить, Esc/q — закрыть
ShellRoot {
    id: root

    property bool shown: false      // окно существует
    property bool isOpen: false     // логически открыто (false во время закрытия)

    readonly property real yStart: -(card.height + 30)
    readonly property real yEnd: Theme.topTarget

    function open() {
        if (isOpen) return
        closeAnim.stop()
        if (!shown) {
            card.y = yStart
            card.opacity = 0
            shown = true
        }
        isOpen = true
        const n = new Date()
        card.nowH = n.getHours() + n.getMinutes() / 60
        wx.refreshIfStale(300)
        card.opened = true
        openAnim.restart()
        scene.forceActiveFocus()
    }

    function close() {
        if (!isOpen) return
        isOpen = false
        card.opened = false
        openAnim.stop()
        closeAnim.restart()
    }

    function toggle() { isOpen ? close() : open() }

    IpcHandler {
        target: "weather"
        function toggle(): void { root.toggle() }
        function open(): void { root.open() }
        function close(): void { root.close() }
    }

    WeatherData { id: wx; active: root.shown }

    PanelWindow {
        id: win
        visible: root.shown
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: Theme.ns
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        // без боковых якорей окно центрируется
        anchors {
            top: true
            left: Theme.anchorMode === "left"
            right: Theme.anchorMode === "right"
        }
        margins {
            left: Theme.anchorMode === "left" ? Theme.xOffset - Theme.m : 0
            right: Theme.anchorMode === "right" ? Theme.xOffset - Theme.m : 0
        }

        implicitWidth: Theme.cardW + 2 * Theme.m
        // запас снизу под перелёт OutBack
        implicitHeight: Theme.topTarget + Theme.maxCardH + Theme.m + 40

        // клики — только по самой карточке, а не по прозрачной тени
        mask: Region { x: Theme.m; y: Theme.topTarget; width: Theme.cardW; height: card.height }

        Item {
            id: scene
            anchors.fill: parent
            focus: true

            Keys.onPressed: event => {
                const k = event.text.toLowerCase()
                if (event.key === Qt.Key_Escape || k === "q" || k === "й") {
                    root.close()
                    event.accepted = true
                } else if (k === "r" || k === "к") {
                    wx.refresh()
                    if (card.weekOpen || card.detailDay >= 0) wx.refreshWeek()
                    event.accepted = true
                } else if (k === "w" || k === "ц") {
                    card.toggleWeek()
                    event.accepted = true
                } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_7) {
                    card.selectDay(event.key - Qt.Key_1)     // 1–7: все часы этого дня
                    event.accepted = true
                }
            }

            Card {
                id: card
                x: Theme.m
                y: root.yStart
                opacity: 0
                wd: wx
                onCloseRequested: root.close()
            }
        }
    }

    ParallelAnimation {
        id: openAnim
        NumberAnimation { target: card; property: "y"; to: root.yEnd; duration: Theme.openMs; easing.type: Easing.OutBack; easing.overshoot: 1.5 }
        NumberAnimation { target: card; property: "opacity"; to: 1; duration: 183 }
    }

    ParallelAnimation {
        id: closeAnim
        NumberAnimation { target: card; property: "y"; to: root.yStart; duration: Theme.closeMs; easing.type: Easing.InCubic }
        NumberAnimation { target: card; property: "opacity"; to: 0; duration: Theme.closeMs }
        onFinished: if (!root.isOpen) { root.shown = false; card.resetView() }
    }
}
