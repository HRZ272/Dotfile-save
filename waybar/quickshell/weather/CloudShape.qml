import QtQuick
import QtQuick.Shapes

Item {
    id: root
    property real s: 1
    property real ox: 0
    property real oy: 0
    property real alpha: 1
    property color tone: Theme.mix(Theme.text, Theme.lavender, 0.25)

    x: ox; y: oy
    width: 0; height: 0
    scale: s

    Vec {
        FillPath {
            fillGradient: LinearGradient {
                x1: 0; y1: -12; x2: 0; y2: 10
                GradientStop { position: 0; color: Theme.a(Theme.mix(root.tone, Theme.white, 0.45), root.alpha) }
                GradientStop { position: 1; color: Theme.a(Theme.mix(root.tone, Theme.lavender, 0.35), root.alpha) }
            }
            PathSvg {
                path: Theme.circ(-8, 3, 7) + Theme.circ(-0.5, -2.5, 9) + Theme.circ(9, 2, 6.5) + Theme.rr(-9, 3, 18, 7, 3.5)
            }
        }
    }
}
