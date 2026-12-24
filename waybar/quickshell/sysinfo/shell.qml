//  sysinfo — выдвигающийся системный монитор на Quickshell
//
//  Положи папку в  ~/.config/quickshell/sysinfo/  и запусти один раз за сессию:
//      qs -c sysinfo -d
//  Открыть / закрыть (повесь на on-click в waybar или на бинд):
//      qs -c sysinfo ipc call sysinfo toggle
//
//  Пока окно закрыто, sampler.py не запущен и ничего не рисуется — нагрузка ~0.

import Quickshell
import Quickshell.Io
import QtQuick

ShellRoot {
    id: root

    property bool wantOpen: false
    property bool ready: false
    property var d: ({})

    onWantOpenChanged: if (!wantOpen) ready = false

    // сборщик данных: живёт только пока попап открыт
    Process {
        running: root.wantOpen
        command: ["python3", decodeURIComponent(Qt.resolvedUrl("sampler.py").toString().replace(/^file:\/\//, ""))]
        stdout: SplitParser {
            onRead: line => {
                try {
                    root.d = JSON.parse(line)
                    root.ready = true
                } catch (e) {}
            }
        }
        stderr: SplitParser {
            onRead: line => console.warn("sysinfo sampler:", line)
        }
    }

    // окно создаётся после первой порции данных (нужна высота карточки) и уничтожается при закрытии
    LazyLoader {
        id: loader
        active: root.wantOpen && root.ready

        SysinfoWindow {
            d: root.d
            onDismissed: Qt.callLater(() => root.wantOpen = false)
        }
    }

    IpcHandler {
        target: "sysinfo"

        function toggle(): void {
            if (!root.wantOpen) root.wantOpen = true
            else if (loader.item) loader.item.requestClose()
            else root.wantOpen = false
        }
        function open(): void {
            if (!root.wantOpen) root.wantOpen = true
        }
        function close(): void {
            if (loader.item) loader.item.requestClose()
            else root.wantOpen = false
        }
    }
}
