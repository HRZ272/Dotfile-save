import QtQuick
import QtQuick.Shapes

Item {
    id: root
    property real r: 17
    property real lw: 3
    property color col: Theme.lavender
    property real al: 1
    property bool running: visible

    // центр спиннера — в (0, 0) этого элемента
    width: 0
    height: 0

    Vec {
        LinePath {
            strokeColor: Qt.rgba(1, 1, 1, 0.08 * root.al)
            strokeWidth: root.lw
            PathSvg { path: Theme.circ(0, 0, root.r) }
        }
    }
    Item {
        width: 0
        height: 0
        RotationAnimator on rotation { from: 0; to: 360; duration: 1400; loops: Animation.Infinite; running: root.running && root.visible }
        Vec {
            LinePath {
                strokeColor: Theme.a(root.col, 0.95 * root.al)
                strokeWidth: root.lw
                PathAngleArc { centerX: 0; centerY: 0; radiusX: root.r; radiusY: root.r; startAngle: 0; sweepAngle: 109 }
            }
        }
    }
}
