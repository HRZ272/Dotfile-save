import QtQuick

// Капли / снежинки под облаком. mode: rain | snow | sleet
Item {
    id: root
    property string mode: "rain"
    property bool running: true
    width: 0; height: 0

    Repeater {
        model: 3
        Item {
            id: d
            required property int index
            property real ph: 0
            readonly property bool snow: root.mode === "snow" || (root.mode === "sleet" && index % 2 === 1)
            width: 0; height: 0
            x: -6 + index * 6 - ph * 2.4
            y: 9 + ph * 9
            opacity: Math.sin(Math.PI * ph)

            SequentialAnimation {
                running: root.running && root.visible
                PauseAnimation { duration: d.index * 267 }
                SequentialAnimation {
                    loops: Animation.Infinite
                    NumberAnimation { target: d; property: "ph"; from: 0; to: 1; duration: 800 }
                }
            }

            Rectangle {
                visible: !d.snow
                x: -1.75; y: -0.15; width: 1.9; height: 4.5; radius: 1
                rotation: 21
                color: Theme.a(Theme.sky, 0.95)
            }
            Rectangle {
                visible: d.snow
                x: -1.5; y: -1.5; width: 3; height: 3; radius: 1.5
                color: Theme.a(Theme.white, 0.92)
            }
        }
    }
}
