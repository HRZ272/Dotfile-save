import QtQuick
import QtQuick.Shapes

// Маленькая иконка восхода / заката для футера. Центр — в (0, 0).
Item {
    id: root
    property bool rising: true
    property color col: Theme.yellow
    width: 0; height: 0

    Vec {
        LinePath {
            strokeColor: Theme.a(root.col, 0.95)
            strokeWidth: 1.5
            PathSvg {
                path: root.rising
                    ? "M -6 3.2 L 6 3.2 M 0 -7 L 0 -3 M -2 -5 L 0 -7.2 L 2 -5"
                    : "M -6 3.2 L 6 3.2 M 0 -7 L 0 -3 M -2 -5.2 L 0 -3 L 2 -5.2"
            }
        }
        FillPath {
            fillColor: Theme.a(root.col, 0.95)
            PathSvg { path: "M -3.6 3.2 A 3.6 3.6 0 0 1 3.6 3.2 Z" }
        }
    }
}
