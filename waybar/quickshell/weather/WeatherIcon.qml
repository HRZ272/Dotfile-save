import QtQuick
import QtQuick.Shapes

// Анимированная иконка погоды. Центр — в (0, 0), sz = 1 ≈ 40 px.
Item {
    id: root
    property string kind: "cloud"
    property string phase: "Full Moon"
    property real sz: 1
    property bool running: true

    width: 0; height: 0
    scale: sz

    readonly property bool precip: kind === "rain" || kind === "snow" || kind === "sleet"
    readonly property bool known: ["clear", "clear_night", "partly", "partly_night", "cloud", "fog", "rain", "snow", "sleet", "thunder"].indexOf(kind) >= 0

    // ясно
    SunShape { visible: root.kind === "clear"; running: root.running }
    Moon { visible: root.kind === "clear_night"; phase: root.phase; r: 11.5 }

    // переменная облачность
    SunShape { visible: root.kind === "partly"; s: 0.78; ox: -6; oy: -6; running: root.running }
    Moon { visible: root.kind === "partly_night"; phase: root.phase; r: 8.5; x: -6; y: -6 }
    CloudShape { visible: root.kind === "partly" || root.kind === "partly_night"; ox: 3; oy: 4 }

    // облачно (и неизвестные коды)
    CloudShape {
        visible: root.kind === "cloud"
        s: 0.9; ox: 6; oy: -6; alpha: 0.55
        tone: Theme.mix(Theme.subtext, Theme.lavender, 0.3)
    }
    CloudShape { visible: root.kind === "cloud"; s: 1.15; ox: -1; oy: 3 }
    CloudShape { visible: !root.known; s: 1.15 }

    // туман
    CloudShape { visible: root.kind === "fog"; s: 0.95; oy: -7; alpha: 0.9 }
    Repeater {
        model: root.kind === "fog" ? 3 : 0
        Rectangle {
            id: ln
            required property int index
            property real off: 0
            x: -12 + off; y: 8 + index * 4.6 - 1.1
            width: 24; height: 2.2; radius: 1.1
            color: Theme.a(Theme.mix(Theme.subtext, Theme.text, 0.35), 0.62)
            SequentialAnimation on off {
                loops: Animation.Infinite
                running: root.running && root.visible
                NumberAnimation { to: 3; duration: 3927 + ln.index * 300; easing.type: Easing.InOutSine }
                NumberAnimation { to: -3; duration: 3927 + ln.index * 300; easing.type: Easing.InOutSine }
            }
        }
    }

    // дождь / снег / дождь со снегом
    CloudShape {
        visible: root.precip
        s: 1.1; oy: -4
        tone: root.kind === "rain" ? Theme.mix(Theme.subtext, Theme.lavender, 0.35) : Theme.mix(Theme.text, Theme.lavender, 0.25)
    }
    Loader {
        active: root.precip
        sourceComponent: Drops { mode: root.kind; running: root.running }
    }

    // гроза
    CloudShape { visible: root.kind === "thunder"; s: 1.1; oy: -5; tone: Theme.mix(Theme.subtext, Theme.mauve, 0.45) }
    Vec {
        id: bolt
        visible: root.kind === "thunder"
        FillPath {
            fillColor: Theme.yellow
            PathSvg { path: "M 2.5 4 L -3.5 13 L 0.2 13 L -2.5 21 L 5 10.5 L 1.4 10.5 Z" }
        }
        SequentialAnimation on opacity {
            loops: Animation.Infinite
            running: root.running && bolt.visible
            NumberAnimation { to: 1.0; duration: 1 }
            PauseAnimation { duration: 180 }
            NumberAnimation { to: 0.8; duration: 1 }
            PauseAnimation { duration: 2020 }
        }
    }
}
