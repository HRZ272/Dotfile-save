import QtQuick
import QtQuick.Shapes

Item {
    id: root
    property real s: 1
    property real ox: 0
    property real oy: 0
    property bool running: true

    x: ox; y: oy
    width: 0; height: 0
    scale: s

    Vec {
        FillPath {
            fillGradient: RadialGradient {
                centerX: 0; centerY: 0; centerRadius: 24
                focalX: 0; focalY: 0
                GradientStop { position: 0; color: Theme.a(Theme.yellow, 0.34) }
                GradientStop { position: 1; color: Theme.a(Theme.yellow, 0) }
            }
            PathSvg { path: Theme.circ(0, 0, 24) }
        }
    }

    // 8 лучей симметричны → вращаем на 45° и зацикливаем без шва
    Item {
        width: 0; height: 0
        RotationAnimator on rotation { from: 0; to: 45; duration: 2250; loops: Animation.Infinite; running: root.running && root.visible }
        Repeater {
            model: 8
            Item {
                required property int index
                width: 0; height: 0
                rotation: index * 45
                Rectangle { x: 9.5; y: -1; width: 5.5; height: 2; radius: 1; color: Theme.a(Theme.yellow, 0.92) }
            }
        }
    }

    Rectangle {
        x: -7; y: -7; width: 14; height: 14; radius: 7
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.mix(Theme.yellow, Theme.white, 0.3) }
            GradientStop { position: 1; color: Theme.peach }
        }
    }
}
