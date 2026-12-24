import QtQuick

// Шеврон ▾ / ▴ (поворачивается). Центр — в (0, 0).
Item {
    id: root
    property bool up: false
    property color col: Theme.subtext
    property real al: 0.7
    property real s: 1

    width: 0; height: 0
    scale: s
    rotation: up ? 180 : 0
    Behavior on rotation { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

    Vec {
        LinePath {
            strokeColor: Theme.a(root.col, root.al)
            strokeWidth: 1.6
            PathSvg { path: "M -4 -1.8 L 0 2.2 L 4 -1.8" }
        }
    }
}
