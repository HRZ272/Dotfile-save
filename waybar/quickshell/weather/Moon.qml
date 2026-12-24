import QtQuick
import QtQuick.Shapes

// Луна по фазе. Центр — в (0, 0) элемента.
Item {
    id: root
    property string phase: "Full Moon"
    property real r: 11
    property bool glow: true

    readonly property var phases: ({
        "New Moon": [0.0, true], "Waxing Crescent": [0.25, true],
        "First Quarter": [0.5, true], "Waxing Gibbous": [0.75, true],
        "Full Moon": [1.0, true], "Waning Gibbous": [0.75, false],
        "Last Quarter": [0.5, false], "Waning Crescent": [0.25, false]
    })
    readonly property var info: phases[phase] || [1.0, true]
    readonly property real f: info[0]
    readonly property real k: 1 - 2 * f
    readonly property real rr: r - 0.5
    readonly property string litPath: {
        if (f <= 0.02) return ""
        let d = `M 0 ${-rr} A ${rr} ${rr} 0 0 1 0 ${rr} `
        if (Math.abs(k) < 0.03) return d + "Z"
        return d + `A ${rr * Math.abs(k)} ${rr} 0 0 ${k > 0 ? 0 : 1} 0 ${-rr} Z`
    }

    width: 0
    height: 0

    Vec {
        visible: root.glow
        FillPath {
            fillGradient: RadialGradient {
                centerX: 0; centerY: 0; centerRadius: root.r * 2.3
                focalX: 0; focalY: 0
                GradientStop { position: 0; color: Theme.a(Theme.lavender, 0.24) }
                GradientStop { position: 1; color: Theme.a(Theme.lavender, 0) }
            }
            PathSvg { path: Theme.circ(0, 0, root.r * 2.3) }
        }
    }

    Rectangle {
        x: -root.r; y: -root.r
        width: root.r * 2; height: root.r * 2; radius: root.r
        color: Qt.rgba(0.20, 0.21, 0.32, 0.95)
        border.width: 1
        border.color: Theme.a(Theme.subtext, 0.45)
    }

    Vec {
        visible: root.litPath !== ""
        transform: Scale { xScale: root.info[1] ? 1 : -1 }
        FillPath {
            fillColor: Theme.a(Theme.mix(Theme.text, Theme.yellow, 0.18), 0.97)
            PathSvg { path: root.litPath }
        }
    }
}
