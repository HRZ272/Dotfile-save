//  music — выдвигающийся музыкальный попап на Quickshell (замена widgetM.py)
//
//  Папку положить в  ~/.config/waybar/quickshell/music/   (или ~/.config/quickshell/music/)
//  Запуск (один раз за сессию):   qs -c <путь>/music -d
//  Открыть / закрыть:             qs -c <путь>/music ipc call music toggle
//
//  Пока окно закрыто: helper.py не запущен, рисования нет — нагрузка ~0.

import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import QtQuick

ShellRoot {
    id: root

    // '' = любой плеер; или часть имени, напр. "yandex"
    readonly property string playerFilter: ""

    property bool wantOpen: false
    property bool helperReady: false
    property var bars: []
    property var artInfo: ({})
    property string paState: "nopactl"
    property real paVol: -1
    property int paSeq: 0

    function pickPlayer() {
        var ps = Mpris.players.values
        if (!ps || ps.length === 0) return null
        var cands = []
        var want = playerFilter.toLowerCase()
        for (var i = 0; i < ps.length; i++) {
            var hay = ((ps[i].identity || "") + " " + (ps[i].dbusName || "")).toLowerCase()
            if (want === "" || hay.indexOf(want) >= 0) cands.push(ps[i])
        }
        if (cands.length === 0) return null
        for (var j = 0; j < cands.length; j++)
            if (cands[j].isPlaying) return cands[j]
        return cands[0]
    }
    readonly property var player: pickPlayer()

    onWantOpenChanged: if (!wantOpen) { bars = []; artInfo = ({}); paSeq = 0 }

    // helper: спектр (cava), палитра обложки, громкость (pactl). Живёт, пока открыт попап.
    Process {
        id: helperProc
        running: root.wantOpen
        stdinEnabled: true
        command: ["python3", decodeURIComponent(Qt.resolvedUrl("helper.py").toString().replace(/^file:\/\//, ""))]
        onStarted: root.helperReady = true
        onRunningChanged: if (!running) root.helperReady = false
        stdout: SplitParser {
            onRead: line => {
                var m
                try { m = JSON.parse(line) } catch (e) { return }
                if (m.t === "bars") root.bars = m.v
                else if (m.t === "art") root.artInfo = m
                else if (m.t === "vol") {
                    root.paState = m.state
                    root.paVol = (m.v === null || m.v === undefined) ? -1 : m.v
                    root.paSeq++
                }
            }
        }
        stderr: SplitParser {
            onRead: line => console.warn("music helper:", line)
        }
    }

    LazyLoader {
        id: loader
        active: root.wantOpen

        MusicWindow {
            player: root.player
            helper: helperProc
            helperReady: root.helperReady
            bars: root.bars
            artInfo: root.artInfo
            paState: root.paState
            paVol: root.paVol
            paSeq: root.paSeq
            onDismissed: Qt.callLater(() => root.wantOpen = false)
        }
    }

    function openIfPossible() {
        if (root.player === null) {
            Quickshell.execDetached(["notify-send", "Яндекс Музыка", "Плеер не запущен",
                                     "-i", "dialog-information"])
            return
        }
        root.wantOpen = true
    }

    IpcHandler {
        target: "music"

        function toggle(): void {
            if (!root.wantOpen) root.openIfPossible()
            else if (loader.item) loader.item.requestClose()
            else root.wantOpen = false
        }
        function open(): void {
            if (!root.wantOpen) root.openIfPossible()
        }
        function close(): void {
            if (loader.item) loader.item.requestClose()
            else root.wantOpen = false
        }
    }
}
